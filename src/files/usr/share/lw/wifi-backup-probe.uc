// R122a/R124a: both sockets must match the trial's source-only routing rules.
import * as socket from 'socket';
import { open } from 'fs';

const names = ['cp.cloudflare.com', 'connectivitycheck.gstatic.com'];
const timeout = { sec: 2, usec: 0 };

function ipv4(text) {
    const addr = type(text) == 'string' ? socket.sockaddr(text) : null;
    return addr?.family == socket.AF_INET ? addr.address : null;
}

function connect(kind, source, address, port) {
    const sock = socket.create(socket.AF_INET, kind);
    // SO_SNDTIMEO bounds blocking connect() as well as writes. The shell also caps the whole probe.
    if (sock?.setopt(socket.SOL_SOCKET, socket.SO_SNDTIMEO, timeout) &&
        sock.setopt(socket.SOL_SOCKET, socket.SO_RCVTIMEO, timeout) &&
        sock.bind(source, 0) && sock.connect(address, port))
        return sock;
    sock?.close();
}

function word(bytes, offset) {
    return ord(bytes, offset) * 256 + ord(bytes, offset + 1);
}

function read_name(packet, start) {
    const labels = [];
    let offset = start, end;
    // A backward pointer can lead to another pointer. Bound walks even on malformed packets.
    for (let steps = 0; steps < 128 && offset < length(packet); steps++) {
        const size = ord(packet, offset);
        if (size == 0)
            return [lc(join('.', labels)), end ?? offset + 1];
        if ((size & 192) == 192 && offset + 1 < length(packet)) {
            const target = word(packet, offset) & 16383;
            if (target >= offset)
                return;
            end ??= offset + 2;
            offset = target;
            continue;
        }
        if (size > 63 || offset + 1 + size >= length(packet))
            return;
        push(labels, substr(packet, offset + 1, size));
        offset += 1 + size;
    }
}

function answer(packet, id, question, host) {
    if (length(packet) < 12 + length(question) || substr(packet, 0, 2) != id)
        return;
    // Require a complete, successful response to our one question.
    if ((word(packet, 2) & 0xfa0f) != 0x8000 || word(packet, 4) != 1 ||
        substr(packet, 12, length(question)) != question)
        return;
    const addresses = {}, aliases = {};
    let offset = 12 + length(question);
    for (let i = 0; i < word(packet, 6); i++) {
        const label = read_name(packet, offset);
        if (!label || label[1] + 10 > length(packet))
            return;
        const name = label[0], rr = label[1];
        const kind = word(packet, rr), size = word(packet, rr + 8), data = rr + 10;
        offset = data + size;
        if (offset > length(packet))
            return;
        if (word(packet, rr + 2) != 1)
            continue;
        if (kind == 1 && size == 4)
            addresses[name] ??= sprintf('%d.%d.%d.%d', ord(packet, data),
                ord(packet, data + 1), ord(packet, data + 2), ord(packet, data + 3));
        if (kind == 5) {
            const cname = read_name(packet, data);
            if (!cname || cname[1] != offset)
                return;
            aliases[name] = cname[0];
        }
    }
    for (let i = 0; host && i <= length(aliases); i++, host = aliases[host])
        if (addresses[host])
            return addresses[host];
}

function dns(source, resolver, host, port) {
    const query = join('', map(split(host, '.'), label => chr(length(label)) + label)) +
        hexdec('0000010001'); // Root label, A, IN.
    const random = open('/dev/urandom', 'r');
    const id = random?.read(2);
    random?.close();
    if (length(id) != 2)
        return 1;
    const request = id + hexdec('01000001000000000000') + query;
    const sock = connect(socket.SOCK_DGRAM, source, resolver, port);
    if (!sock)
        return 1;
    const reply = sock.send(request) == length(request) ? sock.recv(4096) : null;
    sock.close();
    const address = reply && answer(reply, id, query, host);
    if (!address)
        return 1;
    printf('Name: %s\nAddress: %s\n', host, address);
    return 0;
}

function response(sock) {
    let data = '', status;
    while (length(data) <= 8192) {
        const chunk = sock.recv(1024);
        if (!chunk)
            return status ? 2 : 1;
        data += chunk;
        status ??= match(data, /^HTTP\/1\.[01] ([1-5][0-9]{2})( |\r\n)/)?.[1];
        if (status && status != '204')
            return 2;
        const end = index(data, "\r\n\r\n");
        if (end < 0)
            continue;
        if (!status)
            return 1;
        if (length(data) != end + 4)
            return 2;
        for (let line in split(lc(substr(data, 0, end)), "\r\n"))
            if (match(line, /^transfer-encoding:/) ||
                (match(line, /^content-length:/) && !match(line, /^content-length:\s*0+\s*$/)))
                return 2;
        // Require EOF. A timeout or a delayed body does not establish an empty response.
        const body = sock.recv(1);
        return body === '' ? 0 : body ? 2 : 1;
    }
    return status ? 2 : 1;
}

function http(source, address, host, port) {
    const sock = connect(socket.SOCK_STREAM, source, address, port);
    if (!sock)
        return 1;
    const request = 'GET /generate_204 HTTP/1.1\r\nHost: ' + host +
        '\r\nConnection: close\r\n\r\n';
    const result = sock.send(request) == length(request) ? response(sock) : 1;
    sock.close();
    return result;
}

const action = ARGV[0], src = ARGV[1], dest = ARGV[2], host = ARGV[3], service = ARGV[4];
const source = ipv4(src), target = ipv4(dest);
if (!source || !target || !(host in names))
    exit(1);
const port = service == null ? (action == 'dns' ? 53 : 80) : int(service);
if (!(port >= 1 && port <= 65535))
    exit(1);
exit(action == 'dns' ? dns(source, target, host, port) :
    action == 'http' ? http(source, target, host, port) : 1);

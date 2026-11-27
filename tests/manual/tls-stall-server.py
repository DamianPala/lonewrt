"""A slow HTTPS server on 127.0.0.1 for tests/manual/tls-upload.sh (R51a, D312).

It plays the part of Telegram over a link that is slower than the router's TLS writer: the listening
socket has a small receive buffer and the body of a POST is read in small steps with a pause, so the
sender's socket buffer fills during a 150 KB upload, as it does over LTE (RTT about 40 ms). A client
whose TLS layer does not resume a write after the send buffer fills (ustream-ssl with mbedtls on the
router) stalls then; a client with a send buffer big enough for the whole body does not.

Usage: tls-stall-server.py PORT_FILE CERT KEY PICTURE RESULT_FILE
  serves HTTPS on 127.0.0.1 (a free port, written to PORT_FILE once it listens; exit 3 when it cannot
  bind) for one connection, or stops after 40 s without one. PICTURE is the file the client uploads.
  RESULT_FILE (written when the server stops) holds one line:
    "complete BYTES payload ok"   the body had all of its announced length (or its last chunk), is a
                                  multipart body that ends with its closing boundary, and holds the
                                  bytes of PICTURE
    "complete BYTES payload bad"  the body is whole but is not that payload
    "incomplete BYTES of WANT"    the client went away first (WANT is the announced length, or
                                  "chunked")
    "error NAME"                  no usable request: no TLS session, no length for the body, ...
"""

import socket
import ssl
import sys
import time
from pathlib import Path

RCVBUF = 4096  # the kernel doubles it and keeps at least 2304: a window of a few KB
STEP = 2048  # bytes read per step
PAUSE = 0.004  # seconds between steps: about 500 KB/s, a 150 KB body takes about 0.3 s


def rx(tls, size):
    """A read that ends the body, not the server, when the client has gone or the wait ran out."""
    try:
        return tls.recv(size)
    except (ssl.SSLError, OSError):
        return b""


def read_head(tls):
    head = b""
    while b"\r\n\r\n" not in head:
        chunk = rx(tls, 1)
        if not chunk:
            return None
        head += chunk
    return head


def read_chunked(tls):
    """The data of a chunked body as (bytes, complete)."""
    body = b""
    buf = b""
    while True:
        while b"\r\n" not in buf:
            data = rx(tls, STEP)
            if not data:
                return body, False
            buf += data
        line, buf = buf.split(b"\r\n", 1)
        try:
            size = int(line.split(b";")[0].strip() or b"0", 16)
        except ValueError:
            return body, False
        if size == 0:
            return body, True
        while len(buf) < size + 2:
            time.sleep(PAUSE)
            data = rx(tls, STEP)
            if not data:
                return body + buf, False
            buf += data
        body += buf[:size]
        buf = buf[size + 2 :]


def read_length(tls, want):
    body = b""
    while len(body) < want:
        time.sleep(PAUSE)
        data = rx(tls, min(STEP, want - len(body)))
        if not data:
            return body, False
        body += data
    return body, True


def judge(head, tls, picture):
    """The result line for the request whose header block is HEAD."""
    hdr = {}
    for line in head.decode("latin-1").split("\r\n")[1:]:
        if ":" in line:
            k, v = line.split(":", 1)
            hdr[k.strip().lower()] = v.strip()
    if hdr.get("transfer-encoding", "").lower() == "chunked":
        want = "chunked"
        body, complete = read_chunked(tls)
    elif hdr.get("content-length", "").isdigit():
        want = hdr["content-length"]
        body, complete = read_length(tls, int(want))
    else:
        # a missing length is not an empty body
        return "error no-length", False
    if not complete:
        return "incomplete %d of %s" % (len(body), want), False
    boundary = hdr.get("content-type", "").partition("boundary=")[2].encode()
    ok = (
        bool(boundary)
        and body.startswith(b"--" + boundary + b"\r\n")
        and body.endswith(b"\r\n--" + boundary + b"--\r\n")
        and picture in body
    )
    return "complete %d payload %s" % (len(body), "ok" if ok else "bad"), True


def main():
    port_file, cert, key, picture_file, result_file = sys.argv[1:6]
    picture = Path(picture_file).read_bytes()
    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
    ctx.load_cert_chain(cert, key)
    lsock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    lsock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    lsock.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, RCVBUF)
    try:
        lsock.bind(("127.0.0.1", 0))
    except OSError as exc:
        print("cannot bind 127.0.0.1: %s" % exc, file=sys.stderr)
        sys.exit(3)
    lsock.listen(4)
    lsock.settimeout(40)
    Path(port_file).write_text(str(lsock.getsockname()[1]))
    result = "error no-connection"
    try:
        conn, _ = lsock.accept()
    except socket.timeout:
        conn = None
    if conn is not None:
        conn.settimeout(15)
        try:
            tls = ctx.wrap_socket(conn, server_side=True)
            head = read_head(tls)
            if head is None:
                result = "error no-request"
            else:
                result, complete = judge(head, tls, picture)
                if complete and result.endswith("ok"):
                    reply = b'{"ok":true,"result":{"message_id":7}}'
                    tls.sendall(
                        b"HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nConnection: close\r\n"
                        b"Content-Length: %d\r\n\r\n" % len(reply)
                        + reply
                    )
        except (ssl.SSLError, OSError) as exc:
            # a handshake the client refused (a CA it does not trust) is a setup fault, not a stall
            result = "error %s" % type(exc).__name__
        finally:
            conn.close()
    Path(result_file).write_text(result + "\n")


main()

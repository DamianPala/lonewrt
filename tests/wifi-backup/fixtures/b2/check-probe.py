"""Run the production probe with OpenWrt's x86 ucode and socket module in an isolated netns."""
from pathlib import Path
import socket
import struct
import subprocess
import sys

ROOT = Path(sys.argv[1]).resolve()
PROBE = Path(__file__).resolve().parents[4] / "src/files/usr/share/lw/wifi-backup-probe.uc"
SOURCE = "127.0.0.2"
DEST = "127.0.0.1"
HOST = "cp.cloudflare.com"
UCODE = [
    str(ROOT / "lib/ld-musl-x86_64.so.1"), "--library-path", f"{ROOT}/lib:{ROOT}/usr/lib",
    str(ROOT / "usr/bin/ucode"), "-L", str(ROOT / "usr/lib/ucode"), str(PROBE),
]


def start(server, action, source=SOURCE):
    server.bind((DEST, 0))
    server.settimeout(3)
    if action == "http":
        server.listen()
    port = str(server.getsockname()[1])
    return subprocess.Popen(UCODE + [action, source, DEST, HOST, port], stdout=subprocess.PIPE)


def dns_answer(query, mode):
    assert query[2:12] == bytes.fromhex("01000001000000000000")
    assert query[12:] == b"\x02cp\x0acloudflare\x03com\0\0\x01\0\x01"
    address = struct.pack("!HHIH", 1, 1, 60, 4) + socket.inet_aton("192.0.2.200")
    if mode == "alias":
        alias = b"\x05alias\xc0\x0f"
        alias_offset = len(query) + 12
        cname = b"\xc0\x0c" + struct.pack("!HHIH", 5, 1, 60, len(alias)) + alias
        records = cname + b"\xc0" + bytes([alias_offset]) + address
        count = 2
    else:
        records = b"\xc0\x0c" + address
        count = 1
    txid = struct.unpack("!H", query[:2])[0]
    # A mismatched transaction and a truncated record cannot produce an address.
    if mode == "wrong-id":
        txid ^= 1
    if mode == "short":
        records = records[:-1]
    flags = 0x8380 if mode == "truncated" else 0x8180
    return struct.pack("!HHHHHH", txid, flags, 1, count, 0, 0) + query[12:] + records


def check_dns(mode, expected):
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as server:
        with start(server, "dns") as probe:
            query, peer = server.recvfrom(512)
            assert peer[0] == SOURCE, peer
            server.sendto(dns_answer(query, mode), peer)
            stdout, _ = probe.communicate(timeout=3)
        assert probe.returncode == expected, (mode, probe.returncode, stdout)
        if expected == 0:
            assert stdout == b"Name: cp.cloudflare.com\nAddress: 192.0.2.200\n", stdout
        else:
            assert stdout == b"", stdout
        server.settimeout(0.05)
        try:
            duplicate = server.recvfrom(512)
        except TimeoutError:
            pass
        else:
            raise AssertionError(duplicate)


def check_http(chunks, expected, wait_for_close=False):
    with socket.socket() as server, start(server, "http") as probe:
        conn, peer = server.accept()
        assert peer[0] == SOURCE, peer
        with conn:
            assert conn.recv(512).startswith(b"GET /generate_204 HTTP/1.1\r\n")
            for chunk in chunks:
                conn.sendall(chunk)
            if wait_for_close:
                assert probe.wait(timeout=3) == expected
        stdout, _ = probe.communicate(timeout=3)
        assert (probe.returncode, stdout) == (expected, b""), (chunks, probe.returncode, stdout)


for case in ("direct", "alias", "wrong-id", "short", "truncated"):
    check_dns(case, 0 if case in ("direct", "alias") else 1)
check_http([b"HTTP/1.1 204", b" No Content\r\n\r\n"], 0)
check_http([b"HTTP/1.1 200 OK\r\nContent-Length: 0\r\n\r\n"], 2)
check_http([b"HTTP/1.1 302 Found\r\nLocation: /login\r\n\r\n"], 2)
check_http([b"HTTP/1.1 204 No Content\r\n\r\nbody"], 2)
check_http([b"HTTP/1.1 204 No Content\r\nContent-Length: 1\r\n\r\n"], 2)
check_http([b"HTTP/1.1 204 No Content\r\nTransfer-Encoding: chunked\r\n\r\n"], 2)
check_http([b"HTTP/1.1 204 No Content\r\n\r\n"], 1, wait_for_close=True)
print("PASS real rootfs ucode: source-bound DNS and HTTP")

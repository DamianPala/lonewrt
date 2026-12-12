#!/usr/bin/env python3
"""Host tests of the kept sms_tool source (SPEC R138d, R138e, R138f).

usage: smstool_test.py BINARY hostile|json|epoch

BINARY is third_party/sms_tool built with AddressSanitizer and UBSan (tests/smstool/lib.bash). A pty
plays the modem: it answers the AT commands of `sms_tool -s ME -j recv` and gives the list of PDUs the
test hands it. Every PDU here is made up. Exit status 1 when a check failed, one FAIL line each.
"""
import calendar
import json
import os
import pty
import random
import select
import subprocess
import sys
import time
import tty

SMSC = bytes.fromhex("0791840601000000")  # made-up service centre number
SCTS = bytes.fromhex("62212170000040")  # 2026-12-12 07:00:00, zone octet last (+04)
NUMBER = "48123456789"  # made-up sender
fails = []
seen = {"decoded": 0, "error": 0}  # entries of the lists check_list read, by kind


def fail(msg):
    fails.append(msg)
    print("FAIL " + msg)


def run(binary, pdus, args=("-j",), raw_lines=None, timeout=30):
    """Run `sms_tool -s ME <args> recv` against a pty that plays the modem; (rc, stdout, stderr)."""
    master, slave = pty.openpty()
    tty.setraw(slave)
    env = dict(os.environ, ASAN_OPTIONS="detect_leaks=0", UBSAN_OPTIONS="print_stacktrace=1")
    p = subprocess.Popen([binary, "-d", os.ttyname(slave), "-s", "ME", *args, "recv"],
                         stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    lines = raw_lines if raw_lines is not None else [h.encode() for h in pdus]
    buf = b""
    t0 = time.time()
    while p.poll() is None and time.time() - t0 < timeout:
        if not select.select([master], [], [], 0.05)[0]:
            continue
        try:
            buf += os.read(master, 4096)
        except OSError:
            break
        while b"\n" in buf:
            line, buf = buf.split(b"\n", 1)
            line = line.strip()
            if line.startswith(b"AT+CMGL"):
                out = b"".join(b"+CMGL: %d,1,,%d\r\n%s\r\n" % (i, len(x) // 2, x) for i, x in enumerate(lines))
                os.write(master, out + b"\r\nOK\r\n")
            elif line.startswith(b"AT"):
                os.write(master, b"\r\nOK\r\n")
    try:
        o, e = p.communicate(timeout=5)
    except subprocess.TimeoutExpired:
        p.kill()
        o, e = p.communicate()
    os.close(master)
    os.close(slave)
    return p.returncode, o, e


def entries_of(binary, pdus, args=("-j",), raw_lines=None):
    """The entries of the list. Raises when the tool exits non-zero, a sanitizer speaks or the list is
    not JSON for a strict reader (UTF-8 bytes, no raw control characters)."""
    rc, o, e = run(binary, pdus, args, raw_lines)
    err = e.decode("latin-1")
    report = [x for x in err.splitlines() if "Sanitizer" in x or "runtime error" in x or "#1 " in x or "#2 " in x]
    if rc != 0 or report:
        raise RuntimeError("exit %s: %s" % (rc, " | ".join(report[:6]) or err[-300:]))
    return json.loads(o.decode("utf-8"))["msg"]


def check_list(binary, pdus, label):
    """None when the list is fine: one entry per PDU; else the reason."""
    try:
        got = entries_of(binary, pdus)
    except Exception as ex:  # noqa: BLE001 - reported with its input by the caller
        return "%s: %s" % (label, str(ex)[:700])
    if len(got) != len(pdus):
        return "%s: %d entries for %d PDUs" % (label, len(got), len(pdus))
    for e in got:
        seen["error" if "error" in e else "decoded"] += 1
    return None


def check_batches(binary, pdus, label, per=100):
    """PDUs in batches; a failing batch is run again one PDU at a time to name the PDU."""
    for k in range(0, len(pdus), per):
        batch = pdus[k:k + per]
        if check_list(binary, batch, label) is None:
            continue
        for h in batch:
            err = check_list(binary, [h], label)
            if err:
                fail("%s: PDU %s: %s" % (label, h, err))
                break
        else:
            fail("%s: batch %d fails, no single PDU does" % (label, k))


def septets(values):
    """Pack 7-bit values into octets."""
    acc = bits = 0
    out = bytearray()
    for v in values:
        acc |= (v & 0x7F) << bits
        bits += 7
        while bits >= 8:
            out.append(acc & 0xFF)
            acc >>= 8
            bits -= 8
    if bits:
        out.append(acc & 0xFF)
    return bytes(out)


def deliver(oa_len, toa, oa, dcs, udl, ud, udhi=False, scts=SCTS, smsc=SMSC):
    fo = 0x04 | (0x40 if udhi else 0)
    b = smsc + bytes([fo, oa_len & 0xFF, toa]) + oa + bytes([0, dcs]) + scts + bytes([udl & 0xFF]) + ud
    return b.hex().upper()


def digits_oa(number):
    d = number + ("F" if len(number) % 2 else "")
    return bytes.fromhex("".join(d[i + 1] + d[i] for i in range(0, len(d), 2)))


# the characters outside GSM-7's ASCII part, by their code (3GPP TS 23.038): the escape takes two
GSM7 = {"£": [0x01], "Δ": [0x10], "Φ": [0x12], "Ω": [0x15], "Σ": [0x18],
        "\\": [0x1B, 0x2F], "[": [0x1B, 0x3C], "]": [0x1B, 0x3E]}


def g7(text):
    vals = []
    for ch in text:
        vals += GSM7.get(ch, [ord(ch)])
    return vals


def gsm7(text, scts=SCTS):
    vals = g7(text)
    return deliver(len(NUMBER), 0x91, digits_oa(NUMBER), 0x00, len(vals), septets(vals), scts=scts)


def ucs2(text):
    ud = text.encode("utf-16-be")
    return deliver(len(NUMBER), 0x91, digits_oa(NUMBER), 0x08, len(ud), ud)


def multipart(text, ref, part, total):
    """GSM-7 with the concatenation header: 6 octets of header, one fill bit, then the septets."""
    udh = bytes([5, 0, 3, ref, total, part])
    vals = g7(text)
    packed = int.from_bytes(septets(vals), "little") << 49 | int.from_bytes(udh, "little")
    n = (49 + 7 * len(vals) + 7) // 8
    return deliver(len(NUMBER), 0x91, digits_oa(NUMBER), 0x00, 7 + len(vals), packed.to_bytes(n, "little"), udhi=True)


def alnum(name, text="OK"):
    """A message from an alphanumeric sender (length in semi-octets, the septets packed)."""
    vals = g7(name)
    return deliver((len(vals) * 7 + 3) // 4, 0xD0, septets(vals), 0x00, len(text), septets(g7(text)))


def random_pdu(r):
    """A made-up SMS-DELIVER with lengths and flags chosen to be wrong as often as right."""
    if r.random() < 0.35:
        n = r.choice([0, 0, 1, 2, 7, 11, 12, 14, 20, 21, 22, 30, 38, 39, r.randrange(0, 40)])
        toa = 0xD0
        oa = septets([r.randrange(128) for _ in range(r.randrange(0, 13))])
        if r.random() < 0.5:
            oa = oa[: (n + 1) // 2].ljust((n + 1) // 2, b"\x00")
    else:
        n = r.choice([0, 3, 5, 11, 12, 15, 20, r.randrange(0, 40)])
        toa = r.choice([0x91, 0x81, 0xA1, 0xC8, r.randrange(256)])
        oa = bytes(r.randrange(256) for _ in range((n + 1) // 2))
    dcs = r.choice([0x00, 0x00, 0x08, 0x08, 0x04, 0x11, 0xF5, 0x18, r.randrange(256)])
    udhi = r.random() < 0.4
    nud = r.choice([0, 1, 2, 6, 7, 70, 133, 139, 140, r.randrange(0, 141)])
    ud = bytes(r.randrange(256) for _ in range(nud))
    if udhi and nud and r.random() < 0.7:
        ud = bytes([r.choice([5, 6, 0, 1, 255, 139, nud - 1, r.randrange(256)]) & 0xFF]) + ud[1:]
    if r.random() < 0.3:
        # a long GSM-7 text of the characters that expand: Greek capitals, the escape, quote, slash
        ud = septets([r.choice([0x10, 0x12, 0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19, 0x1A, 0x1B, 0x0A, 0x22, 0x2F])
                      for _ in range(160)])
        udl = 160
    else:
        udl = r.choice([nud, nud * 8 // 7, 160, 255, 0, 1, 140, 161, r.randrange(256)])
    scts = bytes(r.randrange(256) for _ in range(7)) if r.random() < 0.3 else SCTS
    smsc = r.choice([SMSC, b"\x00", b"\x03\x91\x84\x06", b"\xff"])
    h = deliver(n, toa, oa, dcs, udl, ud, udhi, scts=scts, smsc=smsc)
    if r.random() < 0.05:
        h = h[: r.randrange(0, len(h))]
    return h


def mutate(r, h):
    """A good PDU with a few octets replaced."""
    b = bytearray(bytes.fromhex(h))
    for _ in range(r.randrange(1, 4)):
        b[r.randrange(len(b))] = r.randrange(256)
    return b.hex().upper()


def test_hostile(binary):
    good = [gsm7("Hello world"), ucs2("Zażółć gęślą jaźń"), multipart("part one of two", 7, 1, 2)]
    empty_sender = "07918406010000F00400D000006221217000000006737A985E9F03"
    oa = digits_oa(NUMBER)
    fixed = {
        "empty alphanumeric sender": [empty_sender],
        "header flag, short body": [deliver(11, 0x91, oa, 0x00, 3, b"\x05\x00", udhi=True),
                                    deliver(11, 0x91, oa, 0x00, 9, b"\xff\x00\x03\x01", udhi=True),
                                    deliver(11, 0x91, oa, 0x00, 0, b"", udhi=True)],
        "oversized UCS2 length": [deliver(11, 0x91, oa, 0x08, 200, b"\x00A\x00B"),
                                  deliver(11, 0x91, oa, 0x08, 255, b"")],
        "oversized 7-bit length": [deliver(11, 0x91, oa, 0x00, 160, b"\x41\x42")],
        "sender longer than the PDU": [deliver(39, 0x91, digits_oa("48123"), 0x00, 1, b"A"),
                                       deliver(39, 0xD0, b"\x41", 0x00, 1, b"A")],
        "SMSC longer than the PDU": ["FF", "FF" + "00" * 10, "00", "01"],
        "not a PDU line": ["", "ZZ", "0791", "0791840601000000040B91" + "G" * 20, empty_sender + " " * 4, "AB" * 300],
    }
    for label, pdus in fixed.items():
        err = check_list(binary, pdus, label)
        if err:
            fail(err)
        else:
            print("ok: " + label)
    # the empty alphanumeric sender is not an error: an entry with an empty sender
    try:
        e = entries_of(binary, [empty_sender])[0]
        if e.get("sender") != "" or "error" in e:
            fail("empty alphanumeric sender: expected a decoded entry with sender '', got %r" % (e,))
    except RuntimeError as ex:
        fail("empty alphanumeric sender: %s" % str(ex)[:300])
    # every truncation of the good PDUs, in hex characters (odd lengths too)
    for k, h in enumerate(good):
        cuts = [h[:i] for i in range(1, len(h) + 1)]
        n0 = len(fails)
        check_batches(binary, cuts, "truncation of PDU %d" % k)
        if len(fails) == n0:
            print("ok: every truncation of good PDU %d (%d lengths)" % (k, len(cuts)))
    # 5000 and more from a fixed seed, a third of them good PDUs with octets replaced
    r = random.Random(20261212)
    pdus = [mutate(r, r.choice(good)) if r.random() < 0.33 else random_pdu(r) for _ in range(5200)]
    n0 = len(fails)
    seen.update(decoded=0, error=0)
    check_batches(binary, pdus, "generated PDUs")
    if len(fails) == n0:
        print("ok: %d generated PDUs (%d decoded, %d error entries), no sanitizer report, every list read by json.load"
              % (len(pdus), seen["decoded"], seen["error"]))


def test_epoch(binary):
    base = calendar.timegm((2026, 12, 12, 7, 0, 0))  # the digits of SCTS, as if they were UTC
    cases = [  # zone octet, quarter hours of local time east of UTC, what it is
        (0x40, 4, "+04, UTC+1"),
        (0x80, 8, "+08, UTC+2"),
        (0x0A, -20, "negative, UTC-5"),
        (0x2B, -32, "negative, tens 3 units 2"),
        (0x00, 0, "zone 0"),
        (0x87, 78, "+78, the largest, UTC+19:30"),
        (0xF0, 0, "units F is not BCD: zone 0"),
        (0xA0, 0, "units A is not BCD: zone 0"),
    ]
    pdus = [gsm7("Hello", scts=SCTS[:6] + bytes([o])) for o, _, _ in cases]
    n0 = len(fails)
    for (octet, quarters, what), e in zip(cases, entries_of(binary, pdus)):
        if e.get("epoch") != base - quarters * 900:
            fail("epoch for zone octet %02X (%s): expected %d, got %r" % (octet, what, base - quarters * 900, e.get("epoch")))
        if e.get("timestamp") != "12/12/26 07:00:00":
            fail("timestamp must stay the digits as sent (zone octet %02X): %r" % (octet, e.get("timestamp")))
        if list(e)[:4] != ["index", "sender", "timestamp", "epoch"]:
            fail("epoch must follow timestamp: %s" % list(e))
    if len(fails) == n0:
        print("ok: epoch for %d zone octets, timestamp unchanged" % len(cases))
    # the plain output stays as it was: no epoch, the digits as sent
    rc, o, _ = run(binary, [gsm7("Hello", scts=SCTS[:6] + b"\x40")], args=())
    if rc != 0 or o != b"MSG: 0\nFrom: 48123456789\nDate/Time: 12/12/26 07:00:00\nHello\n\n":
        fail("plain output changed: rc=%s %r" % (rc, o))
    else:
        print("ok: the plain output has no epoch and no zone")


def test_json(binary):
    texts = ["Hello, [world] 100% OK £ ΔΩ \\", "Zażółć gęślą jaźń \"q\" \\ /", "part one of two"]
    got = entries_of(binary, [gsm7(texts[0]), ucs2(texts[1]), multipart(texts[2], 7, 1, 2)])
    for i, (e, text) in enumerate(zip(got, texts)):
        if e.get("sender") != NUMBER or e.get("timestamp") != "12/12/26 07:00:00" or e.get("content") != text:
            fail("a good entry changed: %r" % (e,))
        if (e.get("reference"), e.get("part"), e.get("total")) != ((7, 1, 2) if i == 2 else (None,) * 3):
            fail("multipart fields changed: %r" % (e,))
    if not fails:
        print("ok: GSM-7, UCS2 and multipart entries as before")
    # R138d: a bound off by one would refuse these; each must still decode (pdu, sender, content)
    oa, udh = digits_oa(NUMBER), bytes([5, 0, 3, 9, 2, 1])
    edge = {
        "GSM-7, 160 characters": (gsm7("A" * 159 + "z"), NUMBER, "A" * 159 + "z"),
        "UCS2, 70 characters": (ucs2("ż" * 70), NUMBER, "ż" * 70),
        "multipart GSM-7, 153 characters": (multipart("B" * 153, 9, 1, 2), NUMBER, "B" * 153),
        "multipart UCS2, 67 characters": (deliver(11, 0x91, oa, 0x08, 140, udh + ("ą" * 67).encode("utf-16-be"), udhi=True),
                                          NUMBER, "ą" * 67),
        "SMSC length 0": (deliver(11, 0x91, oa, 0x00, 5, septets(g7("Hello")), smsc=b"\x00"), NUMBER, "Hello"),
        "8-bit data, 140 octets": (deliver(11, 0x91, oa, 0x04, 140, bytes(range(140))), NUMBER, ""),
        "alphanumeric sender of 11": (alnum("ABCDEFGHIJK"), "ABCDEFGHIJK", "OK"),
    }
    n0 = len(fails)
    for (what, (_, sender, text)), e in zip(edge.items(), entries_of(binary, [v[0] for v in edge.values()])):
        if "error" in e or e.get("sender") != sender or e.get("content") != text or "epoch" not in e:
            fail("%s: %r" % (what, e))
    if len(fails) == n0:
        print("ok: the longest GSM-7, UCS2 and multipart texts, SMSC length 0, 8-bit data, an 11-character sender")
    # senders: the characters that broke the list, and the ones that must come out as they went in
    names = ['A"B\\C', "Bank/Info", "a\nb\rc", "Cost: 5£", '"', "\\", "x", ""]
    n0 = len(fails)
    for name, e in zip(names, entries_of(binary, [alnum(n) for n in names])):
        if e.get("sender") != name or e.get("content") != "OK":
            fail("sender %r came out as %r" % (name, e))
    if len(fails) == n0:
        print("ok: senders with a quote, a backslash, line breaks, a slash and a pound")
    # a Greek capital in a sender: upstream cuts it short (the sender is clamped to its septets), so
    # only the list is checked: valid JSON, one decoded entry
    for e in entries_of(binary, [alnum("ΔΦΣ"), alnum("Δ")]):
        if "error" in e or not isinstance(e.get("sender"), str):
            fail("Greek sender: %r" % (e,))
    # raw mode: each entry is closed, the line's CR and LF are not in the string, the list is valid
    lines = [b"0791840601000000040B91", b"AB\"\\\x01\x7f/", b"", b"\xc3\xa9\xff"]
    got = entries_of(binary, [], args=("-r", "-j"), raw_lines=lines)
    if [g.get("content") for g in got] != [x.decode("latin-1") for x in lines]:
        fail("raw mode: %r" % (got,))
    else:
        print("ok: raw mode closes each entry and keeps CR and LF out of the string")
    # a bad PDU is still the same entry
    got = entries_of(binary, ["0791840601000000040B91"])
    if got != [{"index": 0, "error": "error decoding pdu", "sender": "", "timestamp": "", "content": ""}]:
        fail("error entry changed: %r" % (got,))
    else:
        print("ok: a bad PDU is the same error entry as before")


if __name__ == "__main__":
    tests = {"hostile": test_hostile, "json": test_json, "epoch": test_epoch}
    try:
        tests[sys.argv[2]](sys.argv[1])
    except Exception as ex:  # noqa: BLE001 - a list that is not JSON, a tool that died
        fail("%s: %s" % (sys.argv[2], str(ex)[:500]))
    if fails:
        sys.exit(1)
    print("%s: all checks passed" % sys.argv[2])

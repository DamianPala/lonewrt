#!/usr/bin/env python3
"""Draw the photos of a scenario transcript on the laptop (R51, R86).

The scenario runs in the router's rootfs, which has no image tools, so a photo message reaches the
transcript in one of two forms:

- "photo_qr", the text of the QR code of /wifi (the stand-ins of the QR tools draw no real code).
  It becomes a PNG made with the laptop's `qrencode` (margin of 4 modules).
- "photo_ppm", the month photo of /presence: the plain PPM (P3) that the real pic.awk made and the
  cjpeg stand-in kept, as gzip in hex. It becomes a PNG of the same pixels.

Either way the PNG is written next to the transcript and "photo" is set to its name; render.py then
embeds it. The pictures differ from the router's JPEGs in the format only.

Usage: photos.py TRANSCRIPT.json   (rewrites the file; nothing to do without a photo field)
"""

import gzip
import json
import struct
import subprocess
import sys
import zlib
from pathlib import Path


def draw(text, out):
    """Write the QR code of text as a PNG to out; text goes in on stdin, not on a command line."""
    try:
        subprocess.run(
            ["qrencode", "-t", "PNG", "-m", "4", "-s", "8", "-o", str(out)],
            input=text.encode("utf-8"),
            check=True,
            capture_output=True,
        )
    except FileNotFoundError:
        sys.exit("photos.py: qrencode is not installed on this machine (apt install qrencode)")
    except subprocess.CalledProcessError as err:
        detail = err.stderr.decode("utf-8", "replace").strip()
        sys.exit(f"photos.py: qrencode failed: {detail}")


def chunk(kind, body):
    """One PNG chunk: length, type, data, CRC."""
    return struct.pack(">I", len(body)) + kind + body + struct.pack(">I", zlib.crc32(kind + body))


def ppm_to_png(packed, out):
    """Write the PPM (P3, 8 bits) that photo_ppm carries as a PNG to out."""
    try:
        tokens = gzip.decompress(bytes.fromhex(packed)).split()
    except (ValueError, OSError) as err:
        sys.exit(f"photos.py: photo_ppm is not gzip in hex: {err}")
    if len(tokens) < 4 or tokens[0] != b"P3" or tokens[3] != b"255":
        sys.exit("photos.py: photo_ppm is not a plain PPM with maxval 255")
    width, height = int(tokens[1]), int(tokens[2])
    values = tokens[4:]
    if len(values) != 3 * width * height:
        sys.exit(f"photos.py: photo_ppm has {len(values)} values for {width} x {height} pixels")
    raw = bytes(int(v) for v in values)
    stride = 3 * width
    rows = b"".join(b"\x00" + raw[y * stride : (y + 1) * stride] for y in range(height))
    png = (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(rows, 9))
        + chunk(b"IEND", b"")
    )
    out.write_bytes(png)


def convert(path):
    """Replace "photo_qr" and "photo_ppm" by "photo" in every message; return how many were made."""
    data = json.loads(path.read_text(encoding="utf-8"))
    drawn = 0
    for msg in data.get("messages", []):
        text = msg.pop("photo_qr", None)
        packed = msg.pop("photo_ppm", None)
        if text is not None:
            name = f"qr-{msg['id']}.png"
            draw(text, path.parent / name)
        elif packed is not None:
            name = f"pic-{msg['id']}.png"
            ppm_to_png(packed, path.parent / name)
        else:
            continue
        msg["photo"] = name
        drawn += 1
    if drawn:
        path.write_text(json.dumps(data, ensure_ascii=False, indent=1) + "\n", encoding="utf-8")
    return drawn


def main(argv):
    if len(argv) != 2:
        sys.exit("usage: photos.py TRANSCRIPT.json")
    path = Path(argv[1])
    if not path.is_file():
        sys.exit(f"photos.py: no such transcript: {path}")
    convert(path)


if __name__ == "__main__":
    main(sys.argv)

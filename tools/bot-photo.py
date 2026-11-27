"""Makes the photo the bot sets for itself and for its group (SPEC R37i, D318).

Run by hand, never by build.sh; the output is committed:

    uv run --with pillow python tools/bot-photo.py ICON.png

ICON.png is a square picture (the owner's pick of the icon options, 512 x 512). The output,
src/files/usr/share/lw/bot-photo.jpg, is one baseline JPEG that serves both the bot's profile photo
and the group's photo. The Bot API states no size limit for either (InputProfilePhotoStatic: "a
static profile photo in the .JPG format"; setChatPhoto: a new photo uploaded with multipart/form-data),
so the default is the smallest size that still shows the picture's edges sharply in the round crop
of the apps, 320 x 320, at quality 85 with 4:2:0 chroma. The image has few bytes to spare (R88): the
script prints the size and exits 1 above --max-bytes (default 10240).
"""

import argparse
import io
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "src/files/usr/share/lw/bot-photo.jpg"


def main() -> int:
    ap = argparse.ArgumentParser(description="Make bot-photo.jpg from a square icon.")
    ap.add_argument("icon", type=Path, help="square source picture (PNG)")
    ap.add_argument("-o", "--output", type=Path, default=OUT)
    ap.add_argument("--size", type=int, default=320, help="edge in pixels (default 320)")
    ap.add_argument("--quality", type=int, default=85, help="JPEG quality (default 85)")
    ap.add_argument("--max-bytes", type=int, default=10240)
    args = ap.parse_args()

    img = Image.open(args.icon).convert("RGB")
    if img.width != img.height:
        print(f"bot-photo: {args.icon} is {img.width} x {img.height}, not square", file=sys.stderr)
        return 2
    img = img.resize((args.size, args.size), Image.Resampling.LANCZOS)
    buf = io.BytesIO()
    # optimize: smaller Huffman tables; no EXIF, no comment, so a rerun gives the same bytes
    img.save(buf, "JPEG", quality=args.quality, subsampling=2, optimize=True)
    data = buf.getvalue()
    args.output.write_bytes(data)
    print(f"bot-photo: {args.output} {args.size} x {args.size}, {len(data)} bytes")
    if len(data) > args.max_bytes:
        print(f"bot-photo: over {args.max_bytes} bytes", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

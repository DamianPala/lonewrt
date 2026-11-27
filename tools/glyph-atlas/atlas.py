"""Renders the glyph atlas of the bot's presence pictures (SPEC R86f, D252, D316).

Run by hand, never by build.sh (see README.md):

    uv run --with pillow --with fonttools python tools/glyph-atlas/atlas.py

The output, src/files/usr/share/lw/presence/glyphs.txt, is committed: building the image needs neither
Pillow, fontTools nor the fonts. pic.awk reads it and paints the labels of the pictures with grey-level
anti-aliasing. The glyphs come from the letters of the shipped dictionaries, so a new language with a
new letter is one new dictionary file and a new run of this script.
"""

import argparse
import sys
from pathlib import Path

from fontTools.ttLib import TTFont
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[2]
LANG_DIR = ROOT / "src/files/usr/share/lw/lang"
OUT = ROOT / "src/files/usr/share/lw/presence/glyphs.txt"
FONT_DIR = Path("/usr/share/fonts/truetype/dejavu")
REGULAR = FONT_DIR / "DejaVuSans.ttf"
BOLD = FONT_DIR / "DejaVuSans-Bold.ttf"

# Three faces, see pic.awk: the day numbers, the titles, everything else.
FACES = {"B21": (BOLD, 21), "B17": (BOLD, 17), "R16": (REGULAR, 16)}
LEVELS = 16  # 4-bit grey levels, 0 = background, 15 = full foreground
DIGITS = "0123456789"
PUNCT = " –:,.=()/"  # space, en dash and the marks the labels may use
# the texts of the dictionaries that pictures draw; pic.awk reads them from the same keys
KEYS_ABBR = ("time.months", "time.wdays")
KEY_MONTHFULL = "time.monthfull"
LABEL_PREFIX = "pres.lg."


def read_dictionaries():
    """{code: {key: text}} of every dictionary of the image."""
    langs = {}
    for path in sorted(LANG_DIR.glob("*.txt")):
        entries = {}
        for line in path.read_text(encoding="utf-8").splitlines():
            if not line or line.startswith("#"):
                continue
            key, _, text = line.partition("\t")
            entries[key] = text
        langs[path.stem] = entries
    return langs


def letters(texts):
    return {ch for text in texts for ch in text if not ch.isspace()}


def glyph_sets(langs):
    """The characters each face holds, derived from the dictionaries."""
    abbr, full, labels = set(), set(), set()
    for entries in langs.values():
        for key in KEYS_ABBR:
            abbr |= letters(entries[key].split())
        words = entries[KEY_MONTHFULL].split()
        full |= letters(words)
        # pic.awk writes a month's name with its first letter in capitals
        full |= {word[0].upper() for word in words}
        for key, text in entries.items():
            if key.startswith(LABEL_PREFIX):
                labels |= letters([text])
    base = set(DIGITS + PUNCT)
    return {
        "B21": set(DIGITS),
        "B17": base | abbr | full,
        "R16": base | abbr | labels,
    }


def render(font, ch):
    """(advance, x0, y0, rows) of one glyph: rows of grey levels from the top of the line box."""
    ascent, descent = font.getmetrics()
    height = ascent + descent
    adv = round(font.getlength(ch))
    pad = 6
    canvas = Image.new("L", (adv + 2 * pad + 8, height), 0)
    ImageDraw.Draw(canvas).text((pad, ascent), ch, font=font, fill=255, anchor="ls")
    table = [(v * (LEVELS - 1) + 127) // 255 for v in range(256)]
    levels = canvas.point(table)
    box = levels.getbbox()
    if box is None:
        return adv, 0, 0, []
    x0, y0, x1, y1 = box
    x0 -= pad
    x1 -= pad
    # ink outside the advance box would overlap its neighbour: widen the glyph instead of clipping it
    lo, hi = min(0, x0), max(adv, x1)
    shift = -lo
    adv = hi - lo
    px = levels.load()
    if px is None:
        raise RuntimeError(f"atlas: no pixel access for {ch!r}")
    rows = []
    for y in range(y0, y1):
        rows.append(
            "".join(
                "%x" % px[x + pad - shift, y] for x in range(x0 + shift, x1 + shift)
            )
        )
    return adv, x0 + shift, y0, rows


def require_glyphs(path, face, chars):
    """Stop, naming the font and the code points, when the font has no glyph for a character.

    Pillow draws the missing-character box for such a character and the atlas would hold that box as
    the letter, so the check reads the font's Unicode map.
    """
    cmap = TTFont(str(path)).getBestCmap()
    if cmap is None:
        sys.exit(f"atlas: {path} has no Unicode character map")
    missing = [ch for ch in sorted(chars) if ord(ch) not in cmap]
    if missing:
        names = ", ".join(f"U+{ord(ch):04X} {ch!r}" for ch in missing)
        sys.exit(
            f"atlas: {path} (face {face}) has no glyph for {names}: "
            "change the text of the dictionary or the font"
        )


def build(langs):
    out = [
        "# Glyph atlas of the presence pictures, made by tools/glyph-atlas/atlas.py from DejaVu Sans and",
        "# DejaVu Sans Bold (licence: glyphs.LICENSE). Do not edit: run the script again (SPEC R86f, D316).",
        '# "@<TAB>face<TAB>line height<TAB>baseline row<TAB>capital height", then one glyph per line:',
        '# "face<TAB>character<TAB>advance<TAB>x0<TAB>y0<TAB>rows"; rows are joined by "/", one hex digit',
        '# (0 background to f foreground) a pixel, from row y0 of the line box; "-" holds no ink.',
    ]
    sets = glyph_sets(langs)
    stats = {}
    for face, (path, size) in FACES.items():
        require_glyphs(path, face, sets[face])
        font = ImageFont.truetype(str(path), size)
        ascent, descent = font.getmetrics()
        cap = -font.getbbox("H", anchor="ls")[1]
        out.append("@\t%s\t%d\t%d\t%d" % (face, ascent + descent, ascent, cap))
        pixels = 0
        for ch in sorted(sets[face]):
            adv, x0, y0, rows = render(font, ch)
            pixels += sum(len(r) for r in rows)
            out.append(
                "%s\t%s\t%d\t%d\t%d\t%s"
                % (face, ch, adv, x0, y0, "/".join(rows) or "-")
            )
        stats[face] = (len(sets[face]), pixels, ascent + descent, cap)
    return "\n".join(out) + "\n", stats


def main():
    ap = argparse.ArgumentParser(
        description="Renders the glyph atlas of the presence pictures."
    )
    ap.add_argument("-o", "--output", type=Path, default=OUT)
    args = ap.parse_args()
    for path in (REGULAR, BOLD):
        if not path.is_file():
            sys.exit(f"atlas: no font {path}: install fonts-dejavu-core")
    text, stats = build(read_dictionaries())
    args.output.write_text(text, encoding="utf-8")
    for face, (n, px, lh, cap) in stats.items():
        print(f"{face}: {n} glyphs, {px} pixels, line {lh}, capitals {cap}")
    print(f"{args.output}: {len(text.encode('utf-8'))} bytes")


if __name__ == "__main__":
    main()

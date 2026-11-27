# Glyph atlas of the presence pictures

The bot's pictures (`/presence`, Hours, one day; SPEC R86f, D316) draw their texts in DejaVu Sans with grey-level anti-aliasing. The router has no font engine, so `atlas.py` renders the glyphs once, on a computer, into `src/files/usr/share/lw/presence/glyphs.txt`, and `pic.awk` paints them from that file.
The generated file is committed: building the image needs neither Pillow nor the fonts, and `build.sh` does not run this script.

## Run it

```sh
uv run --with pillow --with fonttools python tools/glyph-atlas/atlas.py
```

Needs `fonts-dejavu-core` (`/usr/share/fonts/truetype/dejavu/`). The output path is `-o FILE`.
Run it by hand after a change to a dictionary (`src/files/usr/share/lw/lang/*.txt`) that brings a letter into one of these texts: `time.months`, `time.wdays`, `time.monthfull` and every `pres.lg.*`. The script reads the dictionaries and renders exactly the letters they need, so a new language is its dictionary file and one run.
`tests/notify/pic-atlas.sh` fails, naming the dictionary and the group of texts, when a shipped dictionary has a letter the atlas lacks.

## What it holds

| Face | Font | Used for | Capitals |
|------|------|----------|----------|
| `B21` | DejaVu Sans Bold 21 | the day numbers of the calendar | 15 px |
| `B17` | DejaVu Sans Bold 17 | the title of a picture | 12 px |
| `R16` | DejaVu Sans 16 | weekdays, hours, row labels, legend | 12 px |

Every face has the digits, the space, the en dash and `:,.=()/`; `B17` and `R16` also the letters of the dictionaries (`B17` those of the months, weekdays and month names with their first letter in capitals, `R16` those of the months, weekdays and legend texts).
Glyphs are drawn one by one at their rounded advance, no kerning. A glyph whose ink would leave its advance box is made wider, not clipped.

## Format

Tab separated, `#` lines are comments. `@<TAB>face<TAB>line height<TAB>baseline row<TAB>capital height` starts a face; each glyph is `face<TAB>character<TAB>advance<TAB>x0<TAB>y0<TAB>rows`, the rows joined by `/`, one hex digit a pixel (`0` background to `f` full colour), from row `y0` of the line box; `-` holds no ink (the space).

## Licence

The bitmaps come from DejaVu Sans, whose licence (Bitstream Vera, DejaVu changes in the public domain) allows use, copying and distribution when its notice goes with the copies. The notice is `src/files/usr/share/lw/presence/glyphs.LICENSE`, shipped in the image next to the atlas; copy it again from `/usr/share/doc/fonts-dejavu-core/copyright` (its first `Files: *` block) when the font package changes.

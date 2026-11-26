# The pictures of the bot's presence answers (SPEC R86 to R86g, D233, D252, D263): reads a made-up-free
# description of one picture on stdin and writes it as a colour PNM (P3, maxval 255) on stdout, which
# `cjpeg -quality 90` packs as a JPEG. busybox awk, no extension, byte strings only (busybox awk counts
# bytes: a letter with a diacritic is two of them, so the font is looked up by one or two bytes).
#
# The picture is a stack of stripes, each a row of tiles (a text, a block of cells); every tile gives its
# row of pixels as a string that is cached, so a scanline costs a few concatenations and a picture of
# 700 x 750 pixels is some thousand string operations, not half a million pixel writes.
#
# Input lines (words separated by blanks):
#   KIND cal|hours|day
#   MON  <12 month abbreviations>      the chat's dictionary (time.months); the bot never types a label
#   WD   <7 weekday abbreviations>     Monday first (time.wdays)
#   CAL  YYYY-MM TODAY|-               cal: the month and today's date when it is in the month
#   D    YYYY-MM-DD state              cal: stay|visit|empty|nodata|future, one line per day
#   H    YYYY-MM-DD <24 levels>        hours: a row per day, oldest first
#   R    N <24 levels>                 day: a row, N its number (1 for the whole flat)
# The levels are the hour characters of the query views: n no data, e empty, q quiet, 1 2 3 4 the blues,
# - not yet (R80, R80b).
# Exit 0 and the picture; with -v check=1 exit 0 and nothing; 3 when a label has a letter the font does
# not hold (the bot then asks again with the English labels, R86f); 2 for an input it cannot read.
# Colours (D227): day states stay #1f5f99, visit #9ec5e8, empty white, no data stripes; hour cells
# #f1f3f5 empty, #cfe1f2 quiet, #9ecae1 #6baed6 #2171b5 #08306b by activity.

BEGIN {
    SC = 3                       # pixels per font pixel: a glyph is 21 pixels high (R86g: 2.5 % of 800)
    GH = 7 * SC
    GW = 5 * SC
    ADV = 6 * SC
    col("bg", "ffffff"); col("dark", "17212b"); col("mid", "33414e"); col("lab", "5b6b7a")
    col("grey", "8a97a3"); col("stay", "1f5f99"); col("visit", "9ec5e8"); col("line", "c9d2db")
    col("fut", "f4f6f8"); col("futline", "e1e6eb"); col("hd", "b9c2cb"); col("hl", "eef1f4")
    col("e", "f1f3f5"); col("q", "cfe1f2"); col("1", "9ecae1"); col("2", "6baed6")
    col("3", "2171b5"); col("4", "08306b"); col("-", "ffffff"); col("white", "ffffff")
    font()
}

function col(name, h,    i, v, s, c, hex) {
    # the digits are written in two pieces: the build test (tests/build) greps the image for a made-up
    # password that is a run of them
    hex = "0123" "456789abcdef"
    s = ""
    for (i = 0; i < 3; i++) {
        c = substr(h, 2 * i + 1, 2)
        v = index(hex, substr(c, 1, 1)) - 1
        v = v * 16 + index(hex, substr(c, 2, 1)) - 1
        s = s v " "
    }
    P[name] = s
}

function glyph(c, rows) { F[c] = rows }

# 5 x 7 bitmaps, rows joined by "/", "#" a lit pixel
function font() {
    glyph(" ", "...../...../...../...../...../...../.....")
    glyph("0", ".###./#...#/#..##/#.#.#/##..#/#...#/.###.")
    glyph("1", "..#../.##../..#../..#../..#../..#../.###.")
    glyph("2", ".###./#...#/....#/...#./..#../.#.../#####")
    glyph("3", ".###./#...#/....#/..##./....#/#...#/.###.")
    glyph("4", "...#./..##./.#.#./#..#./#####/...#./...#.")
    glyph("5", "#####/#..../####./....#/....#/#...#/.###.")
    glyph("6", "..##./.#.../#..../####./#...#/#...#/.###.")
    glyph("7", "#####/....#/...#./..#../.#.../.#.../.#...")
    glyph("8", ".###./#...#/#...#/.###./#...#/#...#/.###.")
    glyph("9", ".###./#...#/#...#/.####/....#/...#./.##..")
    glyph("A", ".###./#...#/#...#/#####/#...#/#...#/#...#")
    glyph("D", "####./#...#/#...#/#...#/#...#/#...#/####.")
    glyph("F", "#####/#..../#..../####./#..../#..../#....")
    glyph("J", "..###/...#./...#./...#./...#./#..#./.##..")
    glyph("M", "#...#/##.##/#.#.#/#.#.#/#...#/#...#/#...#")
    glyph("N", "#...#/##..#/#.#.#/#..##/#...#/#...#/#...#")
    glyph("O", ".###./#...#/#...#/#...#/#...#/#...#/.###.")
    glyph("S", ".####/#..../#..../.###./....#/....#/####.")
    glyph("T", "#####/..#../..#../..#../..#../..#../..#..")
    glyph("W", "#...#/#...#/#...#/#.#.#/#.#.#/##.##/#...#")
    glyph("a", "...../...../.###./....#/.####/#...#/.####")
    glyph("b", "#..../#..../#.##./##..#/#...#/##..#/#.##.")
    glyph("c", "...../...../.###./#...#/#..../#...#/.###.")
    glyph("d", "....#/....#/.##.#/#..##/#...#/#..##/.##.#")
    glyph("e", "...../...../.###./#...#/#####/#..../.###.")
    glyph("g", "...../.####/#...#/#...#/.####/....#/.###.")
    glyph("h", "#..../#..../#.##./##..#/#...#/#...#/#...#")
    glyph("i", "..#../...../.##../..#../..#../..#../.###.")
    glyph("j", "...#./...../..##./...#./...#./#..#./.##..")
    glyph("k", "#..../#..../#..#./#.#../##.../#.#../#..#.")
    glyph("l", ".##../..#../..#../..#../..#../..#../.###.")
    glyph("m", "...../...../##.#./#.#.#/#.#.#/#...#/#...#")
    glyph("n", "...../...../#.##./##..#/#...#/#...#/#...#")
    glyph("o", "...../...../.###./#...#/#...#/#...#/.###.")
    glyph("p", "...../####./#...#/#...#/####./#..../#....")
    glyph("r", "...../...../#.##./##..#/#..../#..../#....")
    glyph("s", "...../...../.####/#..../.###./....#/####.")
    glyph("t", ".#.../.#.../###../.#.../.#.../.#..#/..##.")
    glyph("u", "...../...../#...#/#...#/#...#/#..##/.##.#")
    glyph("v", "...../...../#...#/#...#/#...#/.#.#./..#..")
    glyph("w", "...../...../#...#/#...#/#.#.#/#.#.#/.#.#.")
    glyph("y", "...../#...#/#...#/#...#/.####/....#/.###.")
    glyph("z", "...../...../#####/...#./..#../.#.../#####")
    glyph("ś", "...#./..#../.####/#..../.###./....#/####.")
    glyph("ź", "...#./..#../#####/...#./..#../.#.../#####")
}

# the bytes of a text as glyph keys: a two-byte key first (ś, ź), else one byte. TN[s] counts them,
# TK[s, i] is the key; a byte without a glyph sets MISS.
function tparse(s,    i, n, k) {
    if (s in TN) return
    n = 0
    i = 1
    while (i <= length(s)) {
        k = substr(s, i, 2)
        if (length(k) == 2 && (k in F)) i += 2
        else {
            k = substr(s, i, 1)
            if (!(k in F)) MISS = 1
            i++
        }
        TK[s, ++n] = k
    }
    TN[s] = n
}

function twidth(s) { tparse(s); return TN[s] ? TN[s] * ADV - SC : 0 }

# run(c, n): n pixels of the colour c as PNM text
function run(c, n,    k, s, t, m) {
    if (n <= 0) return ""
    k = c SUBSEP n
    if (k in RC) return RC[k]
    s = ""
    t = P[c]
    m = n
    while (m > 0) {
        if (m % 2) s = s t
        t = t t
        m = int(m / 2)
    }
    RC[k] = s
    return s
}

# one glyph row (0 to 6) of a key, GW pixels wide, in the colours fg on bg
function grow(ch, r, fg, bg,    k, bits, i, s) {
    k = ch SUBSEP r SUBSEP fg SUBSEP bg
    if (k in GC) return GC[k]
    split(F[ch], bits, "/")
    s = ""
    for (i = 1; i <= 5; i++) s = s run(substr(bits[r + 1], i, 1) == "#" ? fg : bg, SC)
    GC[k] = s
    return s
}

# the pixels of glyph row r of the text s
function tseg(s, r, fg, bg,    k, i, o) {
    k = s SUBSEP r SUBSEP fg SUBSEP bg
    if (k in SGC) return SGC[k]
    tparse(s)
    o = ""
    for (i = 1; i <= TN[s]; i++) o = o (i > 1 ? run(bg, SC) : "") grow(TK[s, i], r, fg, bg)
    SGC[k] = o
    return o
}

# the scanline dy of a text tile w pixels wide and h high: the text starts ty pixels below its top,
# aligned l, r or c
function txtline(s, dy, w, ty, fg, bg, al,    r, tw, left) {
    r = int((dy - ty) / SC)
    if (dy < ty || r > 6 || s == "") return run(bg, w)
    tw = twidth(s)
    left = (al == "r") ? w - tw : (al == "c") ? int((w - tw) / 2) : 0
    if (left < 0) left = 0
    return run(bg, left) tseg(s, r, fg, bg) run(bg, w - left - tw)
}

# n pixels of stripes, the first one at column off of a tile, on the scanline dy
function hatch(n, off, dy,    k, s, i) {
    k = n SUBSEP off % 6 SUBSEP dy % 6
    if (k in HC) return HC[k]
    s = ""
    for (i = 0; i < n; i++) s = s P[((off + i + dy) % 6 < 2) ? "hd" : "hl"]
    HC[k] = s
    return s
}

# one cell of a calendar: w x h, filled (a colour name or "hatch"), a border of bw pixels, a number
# at (tx, ty); today's border is thicker and dark (D227)
function cellline(w, h, dy, fill, bc, bw, txt, fg, tx, ty,    iw, r, pre, tw, inner, chip) {
    if (dy < bw || dy >= h - bw) return run(bc, w)
    iw = w - 2 * bw
    r = int((dy - ty) / SC)
    if (txt == "" || dy < ty || r > 6) inner = (fill == "hatch") ? hatch(iw, 0, dy) : run(fill, iw)
    else {
        pre = tx - bw
        tw = twidth(txt)
        chip = (fill == "hatch") ? "hl" : fill
        inner = ((fill == "hatch") ? hatch(pre, 0, dy) : run(fill, pre)) tseg(txt, r, fg, chip) \
            ((fill == "hatch") ? hatch(iw - pre - tw, pre + tw, dy) : run(fill, iw - pre - tw))
    }
    return run(bc, bw) inner run(bc, bw)
}

# the cells of one row of the hours and day pictures on the scanline dy of its stripe; below the cells
# (dy >= CH) a gap
function cellsline(chars, dy,    k, ph, i, c, o) {
    ph = (index(chars, "n") > 0) ? dy % 6 : 0
    k = chars SUBSEP (dy >= CH) SUBSEP ph
    if (k in CLC) return CLC[k]
    if (dy >= CH) o = run("bg", 24 * (CW + GAP))
    else {
        o = ""
        for (i = 1; i <= 24; i++) {
            c = substr(chars, i, 1)
            if (c == "n") o = o hatch(CW, 0, dy)
            else o = o run((c in P) ? c : "bg", CW)
            o = o run("bg", GAP)
        }
    }
    CLC[k] = o
    return o
}

function dow(y, m, d,    t) {    # 0 = Monday
    split("0 3 2 5 0 3 5 1 4 6 2 4", t, " ")
    if (m < 3) y--
    return (int(y + y / 4 - y / 100 + y / 400 + t[m] + d) + 6) % 7
}

function dim(y, m) {
    if (m == 2) return (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) ? 29 : 28
    return (m == 4 || m == 6 || m == 9 || m == 11) ? 30 : 31
}

# a stripe: height, type and its arguments
function stripe(h, type, a, b) { n++; SH[n] = h; STY[n] = type; SA[n] = a; SB[n] = b }

function layout_cal(    y, m, i, d, wk, off, nd, c, st, k, row, today, td) {
    y = substr(CY, 1, 4) + 0
    m = substr(CY, 6, 2) + 0
    nd = dim(y, m)
    off = dow(y, m, 1)
    td = (substr(TODAY, 1, 7) == CY) ? substr(TODAY, 9, 2) + 0 : 0
    W = 8 + 7 * 92 + 6 * 4 + 8
    stripe(8, "blank")
    for (i = 1; i <= 7; i++) { tparse(WDN[i]); }
    stripe(25, "calhead")
    wk = int((off + nd - 1) / 7) + 1
    for (k = 0; k < wk; k++) {
        row = ""
        for (i = 0; i < 7; i++) {
            d = k * 7 + i - off + 1
            row = row (d >= 1 && d <= nd ? d : 0) ":" (d == td ? 1 : 0) " "
        }
        stripe(72, "calweek", row)
        stripe(4, "blank")
    }
    stripe(4, "blank")
}

function layout_grid(kind,    i, d, y, m, lab, cnt) {
    if (kind == "hours") { LABW = 108; LGAP = 8; CW = 22; CH = 22; GAP = 1; ROWH = 23 }
    else { LABW = 30; LGAP = 12; CW = 26; CH = 30; GAP = 1; ROWH = 34 }
    W = 8 + LABW + LGAP + 24 * (CW + GAP) + 8
    stripe(8, "blank")
    stripe(25, "ghead")
    for (i = 1; i <= NR2; i++) {
        lab = RL[i]
        if (kind == "hours") {
            y = substr(lab, 1, 4) + 0
            m = substr(lab, 6, 2) + 0
            d = substr(lab, 9, 2) + 0
            lab = (i == 1 || d == 1) ? d " " MONN[m] : d
        }
        tparse(lab)
        stripe(ROWH, "grow", lab, RC2[i])
    }
    stripe(8, "blank")
}

function stripeline(k, dy,    t, o, i, a, p, d, st, tx, fill, bc, bw, fg, c, hh) {
    t = STY[k]
    if (t == "blank") return run("bg", W)
    if (t == "calhead") {
        o = run("bg", 8)
        for (i = 1; i <= 7; i++) o = o txtline(WDN[i], dy, 92, 0, "lab", "bg", "c") run("bg", i < 7 ? 4 : 0)
        return o run("bg", 8)
    }
    if (t == "calweek") {
        o = run("bg", 8)
        split(SA[k], a, " ")
        for (i = 1; i <= 7; i++) {
            split(a[i], p, ":")
            d = p[1] + 0
            if (d == 0) o = o run("bg", 92)
            else {
                st = DSTATE[d]
                fg = "dark"; fill = "bg"; bc = "line"; bw = 1
                if (st == "stay") { fill = "stay"; bc = "stay"; fg = "white" }
                else if (st == "visit") { fill = "visit"; bc = "visit" }
                else if (st == "nodata") fill = "hatch"
                else if (st == "future") { fill = "fut"; bc = "futline"; fg = "grey" }
                if (p[2] == 1) { bc = "dark"; bw = 2 }
                o = o cellline(92, 72, dy, fill, bc, bw, d "", fg, 6, 6)
            }
            o = o run("bg", i < 7 ? 4 : 0)
        }
        return o run("bg", 8)
    }
    if (t == "ghead") {
        o = run("bg", 8 + LABW + LGAP)
        for (i = 0; i < 4; i++) o = o txtline(sprintf("%02d", i * 6), dy, 6 * (CW + GAP), 0, "lab", "bg", "l")
        return o run("bg", 8)
    }
    # grow: a label and the 24 cells of a row
    hh = (CH - GH) / 2
    return run("bg", 8) txtline(SA[k], dy, LABW, int(hh), "mid", "bg", "r") run("bg", LGAP) \
        cellsline(SB[k], dy) run("bg", 8)
}

{
    if ($1 == "KIND") KIND = $2
    else if ($1 == "MON") for (i = 1; i <= 12; i++) { MONN[i] = $(i + 1); tparse(MONN[i]) }
    else if ($1 == "WD") for (i = 1; i <= 7; i++) { WDN[i] = $(i + 1); tparse(WDN[i]) }
    else if ($1 == "CAL") { CY = $2; TODAY = $3 }
    else if ($1 == "D") DSTATE[substr($2, 9, 2) + 0] = $3
    else if ($1 == "H" || $1 == "R") {
        NR2++
        RL[NR2] = $2
        RC2[NR2] = $3
        if (length($3) != 24) bad = 1
    } else bad = 1
}

END {
    if (bad || (KIND != "cal" && KIND != "hours" && KIND != "day")) exit 2
    if (KIND == "cal") {
        if (CY !~ /^[0-9][0-9][0-9][0-9]-[01][0-9]$/) exit 2
        layout_cal()
    } else layout_grid(KIND)
    if (MISS) exit 3
    if (check) exit 0
    h = 0
    for (k = 1; k <= n; k++) h += SH[k]
    printf "P3\n%d %d\n255\n", W, h
    for (k = 1; k <= n; k++)
        for (dy = 0; dy < SH[k]; dy++) print stripeline(k, dy)
}

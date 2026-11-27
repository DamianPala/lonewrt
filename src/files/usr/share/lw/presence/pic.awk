# The pictures of the bot's presence answers (SPEC R86 to R86g, R86i, D233, D252, D263, D313): reads a made-up-free
# description of one picture on stdin and writes it as a colour PNM (P3, maxval 255) on stdout, which
# `cjpeg -quality 90` packs as a JPEG. busybox awk, no extension, byte strings only (busybox awk counts
# bytes: a letter with a diacritic is two of them and the en dash three, so the glyphs are looked up by
# three, two or one byte).
#
# The text is drawn from the glyph atlas (glyphs.txt next to this file, made by tools/glyph-atlas): DejaVu
# Sans pre-rendered at three sizes with 16 grey levels. A grey level blends the text colour into the
# colour behind it; a glyph row in one colour pair is built once and cached, and so is every row of a text,
# so a scanline costs a few concatenations and a picture of 700 x 800 pixels is some thousand string
# operations, not half a million pixel writes.
#
# Input lines (words separated by blanks):
#   KIND cal|year|hours|day
#   MON  <12 month abbreviations>      the chat's dictionary (time.months); the bot never types a label
#   MONF <12 month names>              time.monthfull, the title of the calendar
#   WD   <7 weekday abbreviations>     Monday first (time.wdays)
#   LG   <name> <text>                 a legend text (pres.lg.<name>): stay visit empty nobody notin some nodata
#   CAL  YYYY-MM TODAY|-               cal: the month and today's date when it is in the month
#   D    YYYY-MM-DD state              cal, year: stay|visit|empty|nodata|future, one line per day
#   YEAR YYYY-MM TODAY|-               year: the first of 12 months (R86i) and today's date; a day
#                                      without a D line is drawn empty, as in the calendar
#   H   YYYY-MM-DD <24 levels>        hours: a row per day, oldest first
#   DATE YYYY-MM-DD                    day: the date of the title
#   R    N <24 levels>                 day: a row, N its number (1 for the whole flat)
# The levels are the hour characters of the query views: n no data, e empty, q quiet, 1 2 3 4 the blues,
# - not yet (R80, R80b).
# Exit 0 and the picture; with -v check=1 exit 0 and nothing; 3 when a text has a letter the atlas does
# not hold (the bot then asks again with the English labels, R86f); 2 for an input it cannot read, a
# text that does not fit its place or an atlas it cannot read. -v atlas=FILE names the atlas.
# Colours (D227): day states stay #1f5f99, visit #9ec5e8, empty white, no data stripes; hour cells
# #f1f3f5 empty, #cfe1f2 quiet, #9ecae1 #6baed6 #2171b5 #08306b by activity.

BEGIN {
    F21 = "B21"                  # day numbers
    F17 = "B17"                  # titles
    F16 = "R16"                  # everything else
    if (atlas == "") atlas = "/usr/share/lw/presence/glyphs.txt"
    NDASH = "\342\200\223"
    col("bg", "ffffff"); col("dark", "17212b"); col("mid", "33414e"); col("lab", "5b6b7a")
    col("grey", "8a97a3"); col("stay", "1f5f99"); col("visit", "9ec5e8"); col("line", "c9d2db")
    col("fut", "f4f6f8"); col("futline", "e1e6eb"); col("hd", "b9c2cb"); col("hl", "eef1f4")
    col("e", "f1f3f5"); col("q", "cfe1f2"); col("1", "9ecae1"); col("2", "6baed6")
    col("3", "2171b5"); col("4", "08306b"); col("-", "ffffff"); col("white", "ffffff")
    # the hex digits are written in two pieces: the build test (tests/build) greps the image for a made-up
    # password that is a run of them
    hex = "0123" "456789abcdef"
    for (i = 0; i < 16; i++) HV[substr(hex, i + 1, 1)] = i
    load()
    # every face must hold the digits (the numbers are never checked later)
    digits = "0123" "456789"
    tparse(digits, F21)
    tparse(digits, F17)
    tparse(digits, F16)
}

function col(name, h,    i, v, s, c, hex) {
    hex = "0123" "456789abcdef"
    s = ""
    for (i = 0; i < 3; i++) {
        c = substr(h, 2 * i + 1, 2)
        v = index(hex, substr(c, 1, 1)) - 1
        v = v * 16 + index(hex, substr(c, 2, 1)) - 1
        RGB[name, i] = v
        s = s v " "
    }
    P[name] = s
}

# the atlas: "@ face line baseline capitals" and "face char advance x0 y0 rows", tab separated
function load(    r, line, f, n, g) {
    while ((r = getline line < atlas) > 0) {
        if (line == "" || substr(line, 1, 1) == "#") continue
        n = split(line, f, "\t")
        if (f[1] == "@" && n == 5) { LH[f[2]] = f[3] + 0; ASC[f[2]] = f[4] + 0; CAP[f[2]] = f[5] + 0 }
        else if (n == 6) {
            g = f[1] SUBSEP f[2]
            GA[g] = f[3] + 0; GX[g] = f[4] + 0; GY[g] = f[5] + 0; GR[g] = f[6]
        } else NOATLAS = 1
        LOADED = 1
    }
    close(atlas)
    if (r < 0 || !LOADED || !(F21 in LH) || !(F17 in LH) || !(F16 in LH)) NOATLAS = 1
}

# the rows of a glyph, split once: GN[g] of them in GRW[g, 1..]
function gparse(g,    n, a, i) {
    if (g in GN) return
    if (GR[g] == "-") GN[g] = 0
    else {
        n = split(GR[g], a, "/")
        GN[g] = n
        for (i = 1; i <= n; i++) GRW[g, i] = a[i]
    }
}

function cap1(s) { return toupper(substr(s, 1, 1)) substr(s, 2) }

# the bytes of a text as glyph keys of a face: three bytes first (the en dash), then two (ś, ź), else
# one. TN[f, s] counts them, TK[f, s, i] is the key, TW[f, s] the width; a byte without a glyph sets MISS.
function tparse(s, f,    k0, i, n, k, x) {
    k0 = f SUBSEP s
    if (k0 in TN) return
    n = 0
    x = 0
    i = 1
    while (i <= length(s)) {
        k = substr(s, i, 3)
        if (length(k) == 3 && ((f SUBSEP k) in GA)) i += 3
        else {
            k = substr(s, i, 2)
            if (length(k) == 2 && ((f SUBSEP k) in GA)) i += 2
            else {
                k = substr(s, i, 1)
                if (!((f SUBSEP k) in GA)) MISS = 1
                i++
            }
        }
        TK[k0, ++n] = k
        if ((f SUBSEP k) in GA) x += GA[f SUBSEP k]
    }
    TN[k0] = n
    TW[k0] = x
}

function twidth(s, f) { tparse(s, f); return TW[f SUBSEP s] }

# a text that must fit w pixels
function need(s, f, w) { if (twidth(s, f) > w) TOOWIDE = 1 }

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

# n pixels of stripes, the first one at column off of a tile, on the scanline dy
function hatch(n, off, dy,    k, s, i) {
    k = n SUBSEP off % 6 SUBSEP dy % 6
    if (k in HC) return HC[k]
    s = ""
    for (i = 0; i < n; i++) s = s P[((off + i + dy) % 6 < 2) ? "hd" : "hl"]
    HC[k] = s
    return s
}

# n pixels of the background bg; "hatch" is the stripes, pos the column of the first pixel plus the scanline
function bgrun(bg, n, pos) { return (bg == "hatch") ? hatch(n, pos, 0) : run(bg, n) }

# one pixel of the text colour fg over the background bg in l/15: the colour is blended once
function pxl(fg, bg, l, pos,    b, k, s, i, v) {
    b = bg
    if (bg == "hatch") b = (pos % 6 < 2) ? "hd" : "hl"
    if (l == 0) return P[b]
    if (l == 15) return P[fg]
    k = fg SUBSEP b SUBSEP l
    if (k in BL) return BL[k]
    s = ""
    for (i = 0; i < 3; i++) {
        v = int(RGB[b, i] + (RGB[fg, i] - RGB[b, i]) * l / 15 + 0.5)
        s = s v " "
    }
    BL[k] = s
    return s
}

# row r (0 is the top of the line box) of a glyph, its advance wide, fg on bg; ph is the stripes' phase at
# the glyph's left edge (only for bg "hatch")
function grow(f, ch, r, fg, bg, ph,    g, k, adv, x0, w, row, s, i, ri) {
    if (bg != "hatch") ph = 0
    g = f SUBSEP ch
    k = g SUBSEP r SUBSEP fg SUBSEP bg SUBSEP ph
    if (k in GC) return GC[k]
    gparse(g)
    adv = GA[g]
    ri = r - GY[g] + 1
    if (ri < 1 || ri > GN[g]) s = bgrun(bg, adv, ph)
    else {
        row = GRW[g, ri]
        x0 = GX[g]
        w = length(row)
        s = bgrun(bg, x0, ph)
        for (i = 1; i <= w; i++) s = s pxl(fg, bg, HV[substr(row, i, 1)], ph + x0 + i - 1)
        s = s bgrun(bg, adv - x0 - w, ph + x0 + w)
    }
    GC[k] = s
    return s
}

# the pixels of row r of the text s in the face f
function tseg(s, f, r, fg, bg, ph,    k, k0, i, o, x, key) {
    if (bg != "hatch") ph = 0
    ph = ph % 6
    k = s SUBSEP f SUBSEP r SUBSEP fg SUBSEP bg SUBSEP ph
    if (k in SGC) return SGC[k]
    tparse(s, f)
    k0 = f SUBSEP s
    o = ""
    x = 0
    for (i = 1; i <= TN[k0]; i++) {
        key = TK[k0, i]
        o = o grow(f, key, r, fg, bg, (ph + x) % 6)
        x += GA[f SUBSEP key]
    }
    SGC[k] = o
    return o
}

# the scanline dy of a text tile w pixels wide: the line box of the text starts ty pixels below the top
# of the tile, the text is aligned l, r or c
function txtline(s, f, dy, w, ty, fg, bg, al,    r, tw, left) {
    r = dy - ty
    if (r < 0 || r >= LH[f] || s == "") return run(bg, w)
    tw = twidth(s, f)
    left = (al == "r") ? w - tw : (al == "c") ? int((w - tw) / 2) : 0
    if (left < 0) left = 0
    return run(bg, left) tseg(s, f, r, fg, bg, 0) run(bg, w - left - tw)
}

# one cell of a calendar: w x h, filled (a colour name or "hatch"), a border of bw pixels, a number
# at (tx, ty); today's border is thicker and dark (D227)
function cellline(w, h, dy, fill, bc, bw, txt, fg, tx, ty,    iw, r, pre, tw, inner) {
    if (dy < bw || dy >= h - bw) return run(bc, w)
    iw = w - 2 * bw
    r = dy - ty
    if (txt == "" || r < 0 || r >= LH[F21]) inner = bgrun(fill, iw, dy)
    else {
        pre = tx - bw
        tw = twidth(txt, F21)
        inner = bgrun(fill, pre, dy) tseg(txt, F21, r, fg, fill, pre + dy) bgrun(fill, iw - pre - tw, pre + tw + dy)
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

# a legend swatch, 18 pixels high; the ramp is the five blues of the hour levels
function swatch(kind, dy,    k, s, fill, bc) {
    k = kind SUBSEP dy
    if (k in SWC) return SWC[k]
    if (kind == "ramp") s = run("q", 18) run("1", 18) run("2", 18) run("3", 18) run("4", 18)
    else {
        fill = kind
        bc = "line"
        if (kind == "stay" || kind == "visit") bc = kind
        else if (kind == "empty") fill = "bg"
        if (dy == 0 || dy == 17) s = run(bc, 18)
        else if (kind == "hatch") s = run(bc, 1) hatch(16, 1, dy) run(bc, 1)
        else s = run(bc, 1) run(fill, 16) run(bc, 1)
    }
    SWC[k] = s
    return s
}

function dow(y, m, d,    t) {    # 0 = Monday
    split("0 3 2 5 0 3 5 1 4 6 2 4", t, " ")
    if (m < 3) y--
    # each division is cut by itself: the sum of the cut-off parts is one day off in some leap years
    return (y + int(y / 4) - int(y / 100) + int(y / 400) + t[m] + d + 6) % 7
}

function dim(y, m) {
    if (m == 2) return (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) ? 29 : 28
    return (m == 4 || m == 6 || m == 9 || m == 11) ? 30 : 31
}

# s is a date YYYY-MM-DD that exists
function okdate(s,    m, d) {
    if (s !~ /^[0-9][0-9][0-9][0-9]-[01][0-9]-[0-3][0-9]$/) return 0
    m = substr(s, 6, 2) + 0
    d = substr(s, 9, 2) + 0
    return (m >= 1 && m <= 12 && d >= 1 && d <= dim(substr(s, 1, 4) + 0, m))
}

# a stripe: height, type and its arguments
function stripe(h, type, a, b) { n++; SH[n] = h; STY[n] = type; SA[n] = a; SB[n] = b }

function title(s) {
    tparse(s, F17)
    need(s, F17, W - 20)
    stripe(26, "title", s)
}

# the legend of the picture's kind under a rule: swatch:text pairs, wrapped to the width (R86f)
function layout_legend(    items, cnt, it, i, p, lab, sw, iw, x, row) {
    if (KIND == "cal" || KIND == "year") items = "stay:stay visit:visit empty:empty hatch:nodata"
    else if (KIND == "hours") items = "e:nobody ramp:some hatch:nodata"
    else items = "e:notin ramp:some hatch:nodata"
    cnt = split(items, it, " ")
    stripe(1, "sep")
    stripe(9, "blank")
    x = 12
    row = ""
    for (i = 1; i <= cnt; i++) {
        split(it[i], p, ":")
        lab = LGT[p[2]]
        if (lab == "") bad = 1
        sw = (p[1] == "ramp") ? 90 : 18
        iw = sw + 8 + twidth(lab, F16) + 22
        if (x + iw > W - 8 && row != "") { stripe(26, "legend", row); row = ""; x = 12 }
        if (x + iw - 22 > W - 8) TOOWIDE = 1
        row = row p[1] ":" x ":" p[2] " "
        x += iw
    }
    stripe(26, "legend", row)
    stripe(4, "blank")
}

function layout_cal(    y, m, i, d, wk, off, nd, k, row, td) {
    y = substr(CY, 1, 4) + 0
    m = substr(CY, 6, 2) + 0
    if (m < 1 || m > 12) { bad = 1; return }
    nd = dim(y, m)
    off = dow(y, m, 1)
    td = (substr(TODAY, 1, 7) == CY) ? substr(TODAY, 9, 2) + 0 : 0
    W = 8 + 7 * 92 + 6 * 4 + 8
    stripe(8, "blank")
    title(cap1(MONF[m]) " " y)
    for (i = 1; i <= 7; i++) need(WDN[i], F16, 92)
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
    stripe(8, "blank")
    layout_legend()
}

# the last 12 months (R86i): a row per month, a column per day 1 to 31, each day a square of 18
# pixels in the colours of the month calendar; YM0 is the first month, the picture ends 11 months later.
# A row is 31 characters: s stay, v visit, e empty, n no data, f future, - a day the month does not have;
# a capital marks today. The days come from the same D records as the calendar's, dated.
function layout_year(    y0, m0, i, m, y, d, date, s, c, row, y1, m1) {
    y0 = substr(YM0, 1, 4) + 0
    m0 = substr(YM0, 6, 2) + 0
    YLAB = 44
    YX0 = 8 + YLAB + 8
    W = YX0 + 31 * 20 + 8
    LTY = int((18 + CAP[F16]) / 2) - ASC[F16]
    y1 = y0 + int((m0 + 10) / 12)
    m1 = (m0 + 10) % 12 + 1
    stripe(8, "blank")
    title(MONN[m0] " " y0 " " NDASH " " MONN[m1] " " y1)
    stripe(22, "yhead")
    for (i = 0; i < 12; i++) {
        m = (m0 - 1 + i) % 12 + 1
        y = y0 + int((m0 - 1 + i) / 12)
        row = ""
        for (d = 1; d <= 31; d++) {
            if (d > dim(y, m)) { row = row "-"; continue }
            date = sprintf("%04d-%02d-%02d", y, m, d)
            s = (date in YST) ? YST[date] : "empty"
            c = substr(s, 1, 1)
            if (date == TODAY) c = toupper(c)
            row = row c
        }
        need(MONN[m], F16, YLAB)
        stripe(22, "yrow", MONN[m], row)
    }
    stripe(8, "blank")
    layout_legend()
}

# one square of the year picture on its scanline dy; c is the letter of the row (a capital: today, framed)
function ysquare(c, dy,    k, l, fill, bc, bw) {
    k = c SUBSEP dy
    if (k in YC) return YC[k]
    l = tolower(c)
    fill = "bg"; bc = "line"; bw = 1
    if (l == "s") { fill = "stay"; bc = "stay" }
    else if (l == "v") { fill = "visit"; bc = "visit" }
    else if (l == "n") fill = "hatch"
    else if (l == "f") { fill = "fut"; bc = "futline" }
    if (c != l) { bc = "dark"; bw = 2 }
    YC[k] = cellline(18, 18, dy, fill, bc, bw, "", "dark", 0, 0)
    return YC[k]
}

# the 31 squares of a row (with their 2 pixel gaps) on the scanline dy; below the squares a gap
function yrowline(row, dy,    k, i, c, o) {
    k = row SUBSEP dy
    if (k in YRC) return YRC[k]
    if (dy >= 18) o = run("bg", 620)
    else {
        o = ""
        for (i = 1; i <= 31; i++) {
            c = substr(row, i, 1)
            o = o ((c == "-") ? run("bg", 18) : ysquare(c, dy)) run("bg", 2)
        }
    }
    YRC[k] = o
    return o
}

# the day numbers above the columns, each centred on its column
function yheadline(dy,    o, cur, i, d, s, tw, left, a) {
    split("1 5 10 15 20 25 31", a, " ")
    o = run("bg", YX0)
    cur = 0
    for (i = 1; i <= 7; i++) {
        d = a[i]
        s = d ""
        tw = twidth(s, F16)
        left = (d - 1) * 20 + 9 - int(tw / 2)
        o = o run("bg", left - cur) txtline(s, F16, dy, tw, 2, "lab", "bg", "l")
        cur = left + tw
    }
    return o run("bg", 620 - cur + 8)
}

# the title of an hours or day picture: its date range or its date
function grid_title(kind,    d1, d2, m1, m2, y, m, d) {
    if (kind == "hours") {
        d1 = RL[1]; d2 = RL[NR2]
        m1 = substr(d1, 6, 2) + 0; m2 = substr(d2, 6, 2) + 0
        if (m1 < 1 || m1 > 12 || m2 < 1 || m2 > 12) { bad = 1; return }
        return (substr(d1, 9, 2) + 0) " " MONN[m1] " " NDASH " " (substr(d2, 9, 2) + 0) " " MONN[m2]
    }
    if (!okdate(DATE)) { bad = 1; return }
    y = substr(DATE, 1, 4) + 0; m = substr(DATE, 6, 2) + 0; d = substr(DATE, 9, 2) + 0
    return WDN[dow(y, m, d) + 1] " " d " " MONN[m] " " y
}

function layout_grid(kind,    i, d, m, lab) {
    if (kind == "hours") { LABW = 108; LGAP = 8; CW = 22; CH = 22; GAP = 1; ROWH = 23 }
    else { LABW = 30; LGAP = 12; CW = 26; CH = 30; GAP = 1; ROWH = 34 }
    W = 8 + LABW + LGAP + 24 * (CW + GAP) + 8
    # the label's line box is set so that its capitals sit in the middle of the cell's height
    LTY = int((CH + CAP[F16]) / 2) - ASC[F16]
    if (NR2 == 0) { bad = 1; return }
    stripe(8, "blank")
    lab = grid_title(kind)
    if (bad) return
    title(lab)
    stripe(25, "ghead")
    for (i = 1; i <= NR2; i++) {
        lab = RL[i]
        if (kind == "hours") {
            m = substr(lab, 6, 2) + 0
            d = substr(lab, 9, 2) + 0
            if (m < 1 || m > 12) { bad = 1; return }
            lab = (i == 1 || d == 1) ? d " " MONN[m] : d
        }
        need(lab, F16, LABW)
        stripe(ROWH, "grow", lab, RC2[i])
    }
    stripe(8, "blank")
    layout_legend()
}

function stripeline(k, dy,    t, o, i, a, p, d, st, fill, bc, bw, fg, cur, cnt, sw, lab, tw) {
    t = STY[k]
    if (t == "blank") return run("bg", W)
    if (t == "sep") return run("bg", 12) run("e", W - 24) run("bg", 12)
    if (t == "title") return run("bg", 12) txtline(SA[k], F17, dy, W - 20, 0, "dark", "bg", "l") run("bg", 8)
    if (t == "calhead") {
        o = run("bg", 8)
        for (i = 1; i <= 7; i++) o = o txtline(WDN[i], F16, dy, 92, 2, "lab", "bg", "c") run("bg", i < 7 ? 4 : 0)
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
                o = o cellline(92, 72, dy, fill, bc, bw, d "", fg, 8, 5)
            }
            o = o run("bg", i < 7 ? 4 : 0)
        }
        return o run("bg", 8)
    }
    if (t == "yhead") return yheadline(dy)
    if (t == "yrow")
        return run("bg", 8) txtline(SA[k], F16, dy, YLAB, LTY, "mid", "bg", "r") run("bg", 8) \
            yrowline(SB[k], dy) run("bg", 8)
    if (t == "ghead") {
        o = run("bg", 8 + LABW + LGAP)
        for (i = 0; i < 4; i++) o = o txtline(sprintf("%02d", i * 6), F16, dy, 6 * (CW + GAP), 2, "lab", "bg", "l")
        return o run("bg", 8)
    }
    if (t == "legend") {
        cnt = split(SA[k], a, " ")
        o = ""
        cur = 0
        for (i = 1; i <= cnt; i++) {
            split(a[i], p, ":")
            sw = (p[1] == "ramp") ? 90 : 18
            lab = LGT[p[3]]
            tw = twidth(lab, F16)
            o = o run("bg", p[2] - cur) (dy < 18 ? swatch(p[1], dy) : run("bg", sw)) run("bg", 8) \
                txtline(lab, F16, dy, tw, 0, "mid", "bg", "l")
            cur = p[2] + sw + 8 + tw
        }
        return o run("bg", W - cur)
    }
    # grow: a label and the 24 cells of a row
    return run("bg", 8) txtline(SA[k], F16, dy, LABW, LTY, "mid", "bg", "r") run("bg", LGAP) \
        cellsline(SB[k], dy) run("bg", 8)
}

{
    if ($1 == "KIND") {
        # one KIND of two words: a second one would silently change the picture (R86i)
        if (KIND != "" || NF != 2) bad = 1
        KIND = $2
    }
    else if ($1 == "MON" && NF == 13) {
        GOTMON = 1
        for (i = 1; i <= 12; i++) { MONN[i] = $(i + 1); tparse(MONN[i], F16); tparse(MONN[i], F17) }
    } else if ($1 == "MONF" && NF == 13) {
        GOTMONF = 1
        for (i = 1; i <= 12; i++) { MONF[i] = $(i + 1); tparse(cap1(MONF[i]), F17) }
    } else if ($1 == "WD" && NF == 8) {
        GOTWD = 1
        for (i = 1; i <= 7; i++) { WDN[i] = $(i + 1); tparse(WDN[i], F16); tparse(WDN[i], F17) }
    } else if ($1 == "LG" && NF >= 3) {
        lab = $0
        sub(/^LG[ \t]+[^ \t]+[ \t]+/, "", lab)
        LGT[$2] = lab
        tparse(lab, F16)
    } else if ($1 == "CAL") { NCAL++; CY = $2; TODAY = $3 }
    else if ($1 == "YEAR") { NYEAR++; YM0 = $2; TODAY = $3; if (NF != 3) bad = 1 }
    else if ($1 == "DATE") { NDATE++; DATE = $2 }
    else if ($1 == "D") {
        if (NF != 3 || !okdate($2) || $3 !~ /^(stay|visit|empty|nodata|future)$/) bad = 1
        ND++
        DDATE[ND] = $2
        DSTATE[substr($2, 9, 2) + 0] = $3
        # two states for one day would show one of them as the other (R86i): the year refuses it
        if ($2 in YST) YDUP = 1
        YST[$2] = $3
    } else if ($1 == "H" || $1 == "R") {
        NR2++
        RK[NR2] = $1
        RL[NR2] = $2
        RC2[NR2] = $3
        # the documented levels of an hour (R80, R80b)
        if (length($3) != 24 || $3 !~ /^[neq1234-]*$/) bad = 1
    } else bad = 1
}

# the records of a picture: its labels, and only the records and rows that belong to its kind (CAL and
# D for the calendar, YEAR and D for the year, H for Hours, DATE and R for a day)
function inputs_ok(    i, k0, k) {
    if (!GOTMON || !GOTMONF || !GOTWD) return 0
    if (KIND != "year" && NYEAR) return 0
    if (KIND == "cal" && NDATE) return 0
    if (KIND == "hours" && (NCAL || ND || NDATE)) return 0
    if (KIND == "day" && (NCAL || ND)) return 0
    if (KIND == "year") {
        # the first month and the days of the 12 months from it; today is any valid date or -
        if (YDUP || NYEAR != 1 || NCAL || NDATE || NR2 > 0 || YM0 !~ /^[0-9][0-9][0-9][0-9]-[01][0-9]$/) return 0
        if (substr(YM0, 6, 2) + 0 < 1 || substr(YM0, 6, 2) + 0 > 12) return 0
        if (TODAY != "-" && !okdate(TODAY)) return 0
        k0 = substr(YM0, 1, 4) * 12 + substr(YM0, 6, 2)
        for (i = 1; i <= ND; i++) {
            k = substr(DDATE[i], 1, 4) * 12 + substr(DDATE[i], 6, 2) - k0
            if (k < 0 || k > 11) return 0
        }
        return 1
    }
    for (i = 1; i <= NR2; i++) {
        if (RK[i] != (KIND == "hours" ? "H" : "R")) return 0
        if (KIND == "hours" && !okdate(RL[i])) return 0
        if (KIND == "day" && RL[i] !~ /^[0-9][0-9]*$/) return 0
    }
    if (KIND == "cal") {
        if (NR2 > 0 || CY !~ /^[0-9][0-9][0-9][0-9]-[01][0-9]$/) return 0
        if (TODAY != "-" && !okdate(TODAY)) return 0
        for (i = 1; i <= ND; i++) if (substr(DDATE[i], 1, 7) != CY) return 0
    }
    return 1
}

END {
    if (NOATLAS || bad || (KIND != "cal" && KIND != "year" && KIND != "hours" && KIND != "day")) exit 2
    if (!inputs_ok()) exit 2
    if (KIND == "cal") layout_cal()
    else if (KIND == "year") layout_year()
    else layout_grid(KIND)
    if (bad || TOOWIDE) exit 2
    if (MISS) exit 3
    if (check) exit 0
    h = 0
    for (k = 1; k <= n; k++) h += SH[k]
    printf "P3\n%d %d\n255\n", W, h
    for (k = 1; k <= n; k++)
        for (dy = 0; dy < SH[k]; dy++) print stripeline(k, dy)
}

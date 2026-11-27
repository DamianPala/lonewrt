# The text work of the bot's presence answers (SPEC R82a, R86 to R86h, D234, D263), called by
# /usr/lib/lw/presence.sh with one of three modes. busybox awk, which counts bytes: the width of a text
# in characters is worked out here (ulen). No Telegram text is written in this file: the words come in
# through the variables below, from the dictionary of the chat's language.
#   -v mode=month   stdin: `lw-presence query multi calendar:YM stays:YM gaps` -> the lines for the
#                   month caption and its picture (variables ym, mon, cap)
#   -v mode=year    stdin: `query multi calendar:YM:12 stays:366 gaps` -> the lines for the year caption and
#                   its picture (R86i): nights, stays, months with data, the lists of the month mode
#   -v mode=hours   stdin: `query multi hours:30 gaps now` -> the lines for the Hours caption and picture
#   -v mode=day     stdin: `query day DATE` -> the lines for the day caption and picture
#   -v mode=block   stdin: start TAB end TAB nights TAB phones per line -> the aligned lines of the
#                   stays block (a monospace block, R86a)
# Variables: mon (12 abbreviations, time.months), unk (dev.unknown with {1}), dup (pres.dupname with {1}
# and {2}), flat (pres.flat), max (entries of a list, D234), dmax (devices of a day, R86d).

function ulen(s,    i, n, c) {
    if (!CONT_DONE) {
        for (i = 128; i < 192; i++) CONT[sprintf("%c", i)] = 1
        CONT_DONE = 1
    }
    n = 0
    for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (!(c in CONT)) n++
    }
    return n
}

function spaces(n,    s) {
    s = ""
    while (n-- > 0) s = s " "
    return s
}

function dim(y, m) {
    if (m == 2) return (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) ? 29 : 28
    return (m == 4 || m == 6 || m == 9 || m == 11) ? 30 : 31
}

# "YYYY-MM-DD" (a time after it is ignored) as "5 Nov"
function fd(d) { return (substr(d, 9, 2) + 0) " " MONN[substr(d, 6, 2) + 0] }

function fdy(d) { return fd(d) " " substr(d, 1, 4) }

function tpl(t, a, b,    o, i, c) {
    o = ""
    while ((i = index(t, "{")) > 0) {
        c = substr(t, i + 1, 2)
        if (c == "1}") { o = o substr(t, 1, i - 1) a; t = substr(t, i + 3) }
        else if (c == "2}") { o = o substr(t, 1, i - 1) b; t = substr(t, i + 3) }
        else { o = o substr(t, 1, i); t = substr(t, i + 1) }
    }
    return o t
}

# a run of hours without a sample (R82a): "4 Nov", "3-5 Nov", "16 Nov 03-07", "3 Nov 22 - 5 Nov 07";
# d1 h1 the first hour, d2 h2 the last one (inclusive), so a part of a day ends at h2 + 1
function gapfmt(d1, h1, d2, h2,    e) {
    e = sprintf("%02d", h2 + 1)
    if (h1 == 0 && h2 == 23) {
        if (d1 == d2) return fd(d1)
        if (substr(d1, 1, 7) == substr(d2, 1, 7)) return (substr(d1, 9, 2) + 0) "–" fd(d2)
        return fd(d1) " – " fd(d2)
    }
    if (d1 == d2) return fd(d1) " " sprintf("%02d", h1) "–" e
    return fd(d1) " " sprintf("%02d", h1) " – " fd(d2) " " e
}

# one G line of `gaps` clipped to the dates from..to, into the list GT
function addgap(g1, g2, from, to,    d1, h1, d2, h2) {
    d1 = substr(g1, 1, 10); h1 = substr(g1, 12, 2) + 0
    d2 = substr(g2, 1, 10); h2 = substr(g2, 12, 2) + 0
    if (d2 < from || d1 > to) return
    if (d1 < from) { d1 = from; h1 = 0 }
    if (d2 > to) { d2 = to; h2 = 23 }
    GT[++NG] = gapfmt(d1, h1, d2, h2)
}

# the last MAX of the entries LIST[1..N] (the newest, D234) in order, joined by ", ", and how many were
# left out: "<text> TAB <more>"
function lastlist(L, cnt, mx,    i, from, o) {
    from = (cnt > mx) ? cnt - mx + 1 : 1
    o = ""
    for (i = from; i <= cnt; i++) o = o (o == "" ? "" : ", ") L[i]
    return o "\t" (from - 1)
}

function section(line,    w) { split(line, w, " "); return w[2] }

BEGIN {
    FS = "\t"
    split(mon, MONN, " ")
    if (max == "") max = 3
    if (dmax == "") dmax = 5
}

mode == "block" {
    n++
    s1[n] = $1; s2[n] = $2; s3[n] = $3; s4[n] = $4
    if (ulen($1) > w1) w1 = ulen($1)
    if (ulen($2) > w2) w2 = ulen($2)
    if (ulen($3) > w3) w3 = ulen($3)
    next
}

mode == "month" || mode == "year" || mode == "hours" || mode == "day" {
    if ($1 ~ /^## /) { sec = section($1); next }
    if (mode == "year") {
        # the 12 months of one `calendar:YM:12` block, the stays that ended within 366 days, the gaps
        if (sec == "calendar" && $1 == "M") { if (!y0) y0 = $2; y1 = $2; yn += $3; yh += $5 }
        else if (sec == "calendar" && $1 == "D") { ND++; DD[ND] = $2; DS[ND] = $3 }
        else if (sec == "stays" && $1 == "S") YS[++NSR] = $0
        else if (sec == "gaps" && $1 == "G") GAPS[++NGR] = $2 "\t" $3
        next
    }
    if (mode == "month") {
        if (sec == "calendar" && $1 == "M") { ym = $2; mn = $3; ms = $4; mh = $5; mp = $6; mx2 = $7 }
        else if (sec == "calendar" && $1 == "D") { ND++; DD[ND] = $2; DS[ND] = $3 }
        else if (sec == "stays" && $1 == "S") {
            if ($2 == "stay") { NS++; ST[NS] = fd($3) "\t" ($4 == "" ? "-" : fd($4)) "\t" $5 "\t" $6 }
            else { v = fd($3); if (v != lastv) VIS[++NV] = v; lastv = v }
        }
        else if (sec == "gaps" && $1 == "G") GAPS[++NGR] = $2 "\t" $3
        next
    }
    if (mode == "hours") {
        if (sec == "hours" && $1 == "W") { wf = $2; wl = $3 }
        else if (sec == "hours" && $1 == "H") { NH++; HDATE[NH] = $2; HLEV[NH] = $3 }
        else if (sec == "gaps" && $1 == "G") GAPS[++NGR] = $2 "\t" $3
        else if (sec == "now" && $1 == "N") { nst = $2; nse = $3; nsince = $4; nnew = $6 }
        next
    }
    # day
    if ($1 == "Y") { ydate = $2; ystate = $3; ys = $4; ye = $5; ykind = $6; yph = $7 }
    else if ($1 == "R") {
        NR3++
        RKIND[NR3] = $2; RCLS[NR3] = $3; RLEV[NR3] = $4; RNAME[NR3] = $6
        RMAC[NR3] = $2
    }
    next
}

END {
    if (mode == "block") {
        for (i = 1; i <= n; i++)
            printf "%s%s – %s%s  %s%s  %s\n", spaces(w1 - ulen(s1[i])), s1[i], s2[i], spaces(w2 - ulen(s2[i])), \
                spaces(w3 - ulen(s3[i])), s3[i], s4[i]
        exit 0
    }
    # the other modes: one fact per line on stdout, in the order of the lines below; the lists go to
    # files next to `out`, for the picture and the caption
    if (mode == "month") {
        split(ym, ymp, "-")
        from = ym "-01"
        to = ym "-" sprintf("%02d", dim(ymp[1] + 0, ymp[2] + 0))
        for (i = 1; i <= ND; i++) printf "D %s %s\n", DD[i], DS[i] > (out ".d")
        for (i = 1; i <= NS && i <= 5; i++) printf "%s\n", ST[i] > (out ".st")
        for (i = NV; i >= 1; i--) RV[NV - i + 1] = VIS[i]
        for (i = 1; i <= NGR; i++) { split(GAPS[i], g, "\t"); addgap(g[1], g[2], from, to) }
        hint = ""
        if (mh != 0) for (i = ND; i >= 1; i--) if (DS[i] != "future") { hint = (substr(DD[i], 9, 2) + 0) "." (substr(DD[i], 6, 2) + 0); break }
        print mn; print ms; print mh; print mp; print mx2
        print (NS > 5 ? NS - 5 : 0)
        split(lastlist(RV, NV, max), vl, "\t"); print vl[1]; print vl[2]
        split(lastlist(GT, NG, max), gl, "\t"); print gl[1]; print gl[2]
        print hint
        exit 0
    }
    if (mode == "year") {
        # the window is the first day of the first month to the last of the last (R86i); a stay that ended
        # before it is not the year's, and a stay is counted once, not once per month it overlaps
        split(y0, ymp, "-"); split(y1, ymq, "-")
        from = y0 "-01"
        to = y1 "-" sprintf("%02d", dim(ymq[1] + 0, ymq[2] + 0))
        for (i = 1; i <= ND; i++) printf "D %s %s\n", DD[i], DS[i] > (out ".d")
        for (i = 1; i <= NSR; i++) {
            split(YS[i], f, "\t")
            # a stay with no end goes on, so it overlaps the window whenever it began (R86i)
            if (f[4] != "" && f[4] < from) continue
            if (f[2] == "stay") { NS++; ST[NS] = fd(f[3]) "\t" (f[4] == "" ? "-" : fd(f[4])) "\t" f[5] "\t" f[6] }
            else { v = fd(f[3]); if (v != lastv) VIS[++NV] = v; lastv = v }
        }
        for (i = 1; i <= NS && i <= 5; i++) printf "%s\n", ST[i] > (out ".st")
        for (i = NV; i >= 1; i--) RV[NV - i + 1] = VIS[i]
        for (i = 1; i <= NGR; i++) { split(GAPS[i], g, "\t"); addgap(g[1], g[2], from, to) }
        hint = ""
        if (yh != 0) for (i = ND; i >= 1; i--) if (DS[i] != "future") { hint = (substr(DD[i], 9, 2) + 0) "." (substr(DD[i], 6, 2) + 0); break }
        print yn + 0; print NS + 0; print yh + 0; print (NS > 5 ? NS - 5 : 0)
        split(lastlist(RV, NV, max), vl, "\t"); print vl[1]; print vl[2]
        split(lastlist(GT, NG, max), gl, "\t"); print gl[1]; print gl[2]
        print hint
        exit 0
    }
    if (mode == "hours") {
        for (i = 1; i <= NH; i++) printf "H %s %s\n", HDATE[i], HLEV[i] > (out ".h")
        for (i = 1; i <= NGR; i++) { split(GAPS[i], g, "\t"); addgap(g[1], g[2], wf, wl) }
        print fd(wf); print fd(wl)
        split(lastlist(GT, NG, max), gl, "\t"); print gl[1]; print gl[2]
        print nst; print nsince; print nnew
        exit 0
    }
    # day: the rows of the picture (after its date, the title, R86f), their names, the facts of the header
    printf "DATE %s\n", ydate > (out ".r")
    nonempty = 0
    for (i = 1; i <= NR3; i++) if (RKIND[i] == "flat") nonempty = (RLEV[i] ~ /[^n-]/)
    shown = 0
    for (i = 1; i <= NR3; i++) {
        if (RKIND[i] == "flat") { printf "R 1 %s\n", RLEV[i] > (out ".r"); printf "%s\n", flat > (out ".n"); continue }
        if (shown >= dmax) { more++; continue }
        shown++
        nm = RNAME[i]
        UNKF[shown] = (index(nm, "Unknown device (…") == 1)
        if (UNKF[shown]) nm = tpl(unk, substr(RMAC[i], 13))
        SN[shown] = nm; SM2[shown] = RMAC[i]; SL[shown] = RLEV[i]
        CNT[nm]++
    }
    for (i = 1; i <= shown; i++) {
        nm = SN[i]
        # an unknown device's name has the end of its MAC address already
        if (CNT[nm] > 1 && !UNKF[i]) nm = tpl(dup, nm, substr(SM2[i], 13))
        printf "R %d %s\n", i + 1, SL[i] > (out ".r")
        printf "%s\n", nm > (out ".n")
    }
    print ystate; print (ys == "" ? "" : fd(ys)); print (ye == "" ? "" : fd(ye)); print ykind; print yph + 0
    print nonempty; print more + 0
}

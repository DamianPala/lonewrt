# Pass 1 of a read: the class of every device (SPEC R79, R79a, R79c as revised by the owner's home
# device rule). It reads the presence lines of the history stream once, in time order, and keeps
# per day and device only counters, never one entry per sample.
# Input: X lines (now, nowslot, first), C lines (explicit settings), then the stream (P, E, T lines).
# -v tz=<zone> and the limits K_FREQ (R79), K_DAYS (R79), K_BOOT (R79a), K_BLOCK (R79a, slots of
# a 24-hour block). Output, one line per device ever seen:
#   K <mac> <h|g> <a|h|g> <first slot> <last slot> <always> <seen days>
# class h = home, g = guest; third field the setting (a = Auto); `always` is 1 when the device was
# present in every valid sample of its counted days. A last line `L <newest valid slot> <oldest>`.
#
# A device that is not a reference device is a home device when it was present in at least K_FREQ
# percent of the valid samples of its last K_DAYS seen days and one of two observations holds: it
# was there from the first sample and no reference device was seen in the K_BOOT 24-hour blocks
# after it (1), or on a run of at least 3 whole days the flat had it and no reference device and
# a day next to the run had it together with one (2). The reference devices are those set to
# Guest and those on Auto whose address is locally administered, so no candidate can make another
# one eligible by being promoted.
function isref(m) { return (set[m] == "guest") || (set[m] != "home" && is_la(m)) }
function segday(s) {
    if (s >= CEND || s < CBEG) {
        CDN = ldn(s * 300); CBEG = dstart(CDN) / 300; CEND = dstart(CDN + 1) / 300
    }
}
# bookkeeping of the K_BOOT blocks after the first sample, for the valid slots [a,b)
function blocks(a, b,   k, bs, be, x, y, n, m) {
    if (first < 0 || b <= first || a >= first + K_BOOT * K_BLOCK) return
    for (k = 0; k < K_BOOT; k++) {
        bs = first + k * K_BLOCK; be = bs + K_BLOCK
        x = a > bs ? a : bs; y = b < be ? b : be
        if (y <= x) continue
        n = y - x
        bt[k] += n
        if (nref > 0) br[k] += n
        for (m in pres) bc[k, m] += n
    }
}
# the valid slots [a,b) with one state: the totals of each local day and the cumulative counters
function crun(a, b,   s, e, n) {
    if (b <= a) return
    blocks(a, b)
    if (mins < 0) mins = a
    for (s = a; s < b; s = e) {
        segday(s)
        e = CEND < b ? CEND : b
        n = e - s
        if (!(CDN in cvs)) { cvs[CDN] = cv; rfs[CDN] = rf }
        tk[CDN] += n
        if (nref > 0) rd[CDN] = 1
        cv += n
        if (nref > 0) rf += n
    }
    LE = b
}
# the device m was present in the slots [s,e): counts per day, and whether a reference device was
# there in the same sample on some slot of the day (rf is the cumulative count of such slots)
function iv(m, s, e, r0,   x, ee, n, key, rs, re) {
    if (e <= s) return
    if (!(m in fs)) fs[m] = s
    ls[m] = e - 1
    for (x = s; x < e; x = ee) {
        segday(x)
        ee = CEND < e ? CEND : e
        key = CDN SUBSEP m
        if (!(key in cnt)) { nd[m]++; dl[m, nd[m]] = CDN }
        cnt[key] += ee - x
        rs = (x == s) ? r0 : rfs[CDN]
        re = (ee == e) ? rf : rfs[CDN + 1]
        if (re > rs) co[key] = 1
    }
}
function endall(at,   m) {
    for (m in pres) iv(m, since[m], at, r0[m])
    delete pres; delete since; delete r0
    nref = 0
}
function join(m, y) {
    pres[m] = 1; since[m] = y; r0[m] = rf
    if (!(m in cv0)) cv0[m] = cv
    if (isref(m)) nref++
    if (y == first) infirst[m] = 1
}
function leave(m, y) {
    if (!(m in pres)) return
    iv(m, since[m], y, r0[m])
    delete pres[m]; delete since[m]; delete r0[m]
    if (isref(m)) nref--
}
function tokens(y, snapshot,   i, m, op) {
    if (snapshot) { endall(LE); runstart = y }
    for (i = 4; i <= NF; i++) {
        m = substr($i, 1, 12); op = substr($i, 13, 1)
        if (op == "+") join(m, y)
        else leave(m, y)
    }
}
function qual1(m,   k) {
    if (first < 0 || mins > first || nowslot - first < K_BOOT * K_BLOCK || !(m in infirst)) return 0
    for (k = 0; k < K_BOOT; k++) {
        if (bt[k] * 100 < K_BLOCK * K_FREQ || bc[k, m] * 100 < bt[k] * K_FREQ || br[k] > 0) return 0
    }
    return 1
}
function dsl(dn) { if (!(dn in DSL)) DSL[dn] = dslots(dn); return DSL[dn] }
function qual2(m,   dn, run, rs, ok) {
    run = 0
    for (dn = dl[m, 1]; dn <= today; dn++) {
        ok = dn < today && (dn in tk) && tk[dn] * 100 >= dsl(dn) * K_FREQ &&
            cnt[dn, m] * 100 >= tk[dn] * K_FREQ && !(dn in rd)
        if (ok) { if (run == 0) rs = dn; run++; continue }
        if (run >= 3 && ((rs - 1, m) in co) && ((dn, m) in co)) return 1
        run = 0
    }
    return 0
}
# present in K_FREQ percent of the valid samples of the last K_DAYS seen days; `always` when in all
function window(m,   i, from, dn) {
    from = nd[m] - K_DAYS + 1
    if (from < 1) from = 1
    NUM = 0; DEN = 0
    for (i = from; i <= nd[m]; i++) {
        dn = dl[m, i]
        NUM += cnt[dn, m]
        DEN += tk[dn]
        if (i == 1) DEN -= cv0[m] - cvs[dn]
    }
}
function freq(m) { window(m); return DEN > 0 && NUM * 100 >= DEN * K_FREQ }
function always(m) { window(m); return DEN > 0 && NUM == DEN }
$1 == "X" { if ($2 == "now") now = $3 + 0; else if ($2 == "nowslot") nowslot = $3 + 0; else if ($2 == "first") first = $3 + 0; next }
$1 == "C" { set[$2] = $3; next }
$1 == "P" {
    y = $2 + 0
    if (open && y < runstart) next
    if ($3 == "s") { tokens(y, 1); open = 1; next }
    if (!open) next
    crun(runstart, y)
    runstart = y
    tokens(y, 0)
    next
}
$1 == "E" { if (open) { crun(runstart, $2 + 1); endall($2 + 1); open = 0 } next }
$1 == "T" { if (open && $2 + 1 >= runstart) { crun(runstart, $2 + 1); runstart = $2 + 1 } next }
BEGIN { first = -1; mins = -1; CEND = 0; CBEG = 1; LE = 0; tz_init(tz) }
END {
    endall(LE)
    today = ldn(now)
    for (m in nd) {
        s = set[m]
        # R83j: ac is what Auto gives this device, kept for the device lists while the next table is
        # made after the setting goes back to Auto. It is worked out from this pass's own counters,
        # so a device set to Guest counts as a reference device to itself (a limit of the estimate)
        ac = (is_la(m) || !(freq(m) && (qual1(m) || qual2(m)))) ? "g" : "h"
        if (s == "home") c = "h"
        else if (s == "guest") c = "g"
        else c = ac
        al = always(m)
        printf "K %s %s %s %d %d %d %d %s\n", m, c, (s == "home" ? "h" : (s == "guest" ? "g" : "a")), fs[m], ls[m], al, nd[m], ac
    }
    printf "L %d %d\n", LE - 1, mins
}

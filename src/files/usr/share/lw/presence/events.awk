# The two alerts as events (SPEC R85a to R85d, as revised: detected live, facts frozen, one key each).
# Input: the class table of the cache (the K lines of pass 1, `K <mac> <h|g> ...`; the Home set is the
# devices with h, every device that is not in the table counts as a guest, so a new device needs no
# history), the settings file (`<mac> home|guest`, an explicit setting wins), then the raw samples of the last hours (`<slot> <mac>:<p|a> ...`, one line per valid
# sample, ascending). Output, one line per new event, tab separated, MACs as in `query` (`aa:bb:...`):
#   <key> arrived <created epoch> pending <since epoch> <phones> <active home device or ->
#   <key> empty   <created epoch> pending <left epoch> <held 0|1>
# The file of the events (flash) has these lines; the fourth field becomes `sent` (lw-presence
# event-sent KEY).
# The key is `<first slot>-a-<first sample of the arrival>` or `<first slot>-e-<last guest sample>`,
# so one event is one key whatever happens to the history (restart, new class, rewritten hour).
# A key that is in the file -v evfile is not reported again. -v alert_arrived, alert_empty (0|1),
# first (slot of the history's first sample), now (epoch), the limits K_ARRIVE, K_DEPART, K_NEW,
# K_BOOT, K_BLOCK, K_FRESH (slots), K_NIGHT_FROM, K_NIGHT_TO, K_HOLD_TO (hours) and tz.
#
# An arrival is a run of samples with a guest device, after a sample without (within K_NEW), that has lasted
# K_ARRIVE slots and whose guest devices, all of them, were not in the K_NEW slots before it (so the
# flat was empty of guests and these phones are new). A departure is the end of such a run
# followed by K_DEPART slots without a guest device. R85k: a slot with no sample (a pass that failed
# or did not run) neither ends nor resets either wait; the waits are clock time over the samples
# there are, and an event qualifies at the first sample after its wait with the condition still
# true. When the last phone left at night (from K_NIGHT_FROM to K_NIGHT_TO o'clock) it waits for
# K_HOLD_TO o'clock, to the first sample at or after it, and is dropped if a guest device came back
# before or in it. Neither is reported when its first sample lies in the first K_BOOT blocks of the
# history, nor when it came to hold more than K_FRESH slots ago (an old condition
# that nobody asked about: an alert switched on later, a restart).
function guest(m) { return !(m in home) }
BEGIN {
    tz_init(tz)
    while ((getline line < evfile) > 0) { split(line, a, "\t"); have[a[1]] = 1 }
    close(evfile)
}
$1 == "K" { if ($3 == "h") home[$2] = 1; next }
# R79b: the lines of the settings file (`<mac> home|guest`) win at once, in the table or not
NF == 2 && $2 == "home" { home[$1] = 1; next }
NF == 2 && $2 == "guest" { delete home[$1]; next }
$1 == "L" { next }
{
    n++
    sl[n] = $1 + 0; sm[n] = " "; sg[n] = 0; sgl[n] = " "; sha[n] = ""
    for (i = 2; i <= NF; i++) {
        split($i, a, ":")
        sm[n] = sm[n] a[1] " "
        if (guest(a[1])) { sg[n]++; sgl[n] = sgl[n] a[1] " " }
        else if (a[2] == "a") sha[n] = sha[n] " " a[1]
    }
}
function present(i, m) { return index(sm[i], " " m " ") > 0 }
# the guest run that begins at sample index rs ends at the index returned; a missing slot between
# two samples with a guest device does not end it (R85k)
function runend(rs,   j) {
    for (j = rs; j < n && sg[j + 1] > 0; j++) ;
    return j
}
function arrival(rs, re,   r0, i, j, k, d, nd, ok, list, cnt, best, bn, m, q, qe) {
    r0 = sl[rs]; q = r0 + K_ARRIVE
    # R85k: a missing slot right before the run does not hide it; the sample without a guest before it
    # must lie within the K_NEW slots that show the phones are new
    if (sl[re] < q || rs < 2 || sl[rs - 1] < r0 - K_NEW || r0 < first + K_BOOT * K_BLOCK) return
    if (sl[n] - q > K_FRESH) return
    if (((first "-a-" r0) in have)) return
    # R85f: the facts are those of the samples up to the one at which the arrival comes (after a gap it
    # is later than the 15 min)
    for (qe = rs; qe < re && sl[qe] < q; qe++) ;
    list = " "; nd = 0
    for (i = rs; i <= qe; i++) {
        k = split(sgl[i], d, " ")
        for (j = 1; j <= k; j++) if (index(list, " " d[j] " ") == 0) { list = list d[j] " "; nd++ }
    }
    k = split(list, d, " ")
    for (j = 1; j <= k; j++) {
        for (i = rs - 1; i >= 1 && sl[i] >= r0 - K_NEW; i--) if (present(i, d[j])) return
    }
    for (i = rs; i <= qe; i++) {
        k = split(sha[i], d, " ")
        for (j = 1; j <= k; j++) cnt[d[j]]++
    }
    best = ""; bn = 0
    for (m in cnt) if (cnt[m] > bn || (cnt[m] == bn && m < best)) { bn = cnt[m]; best = m }
    printf "%s-a-%d\tarrived\t%d\tpending\t%d\t%d\t%s\n", first, r0, now, r0 * 300, nd, best == "" ? "-" : macfmt(best)
}
function night(t,   x) { x = lt(t); x -= fdiv(x, 86400) * 86400; return x >= K_NIGHT_FROM * 3600 || x < K_NIGHT_TO * 3600 }
function departure(rs, re,   l, q, dn, x, held, i) {
    l = sl[re]
    if (sl[re] - sl[rs] < K_ARRIVE || l < first + K_BOOT * K_BLOCK) return
    if (((first "-e-" l) in have)) return
    held = night(l * 300)
    if (held) {
        x = lt(l * 300)
        dn = fdiv(x, 86400)
        if (x - dn * 86400 >= K_NIGHT_FROM * 3600) dn++
        q = utc_of_local(dn * 86400 + K_HOLD_TO * 3600) / 300
        # R85b: the hold ends at the first sample at or after K_HOLD_TO o'clock, so a guest seen at
        # that sample, when the one at 09:00 is missing (R85k), drops the report as one at 09:00 does
        # R85i: the condition first holds at that sample, so the hour of freshness counts from it
        for (i = re + 1; i <= n; i++) {
            if (sg[i] > 0) return
            if (sl[i] >= q) { q = sl[i]; break }
        }
    } else {
        q = l + K_DEPART
        for (i = re + 1; i <= n && sl[i] < q; i++) if (sg[i] > 0) return
        if (i > n || sg[i] > 0) return
    }
    if (sl[n] < q || sl[n] - q > K_FRESH) return
    printf "%s-e-%d\tempty\t%d\tpending\t%d\t%d\n", first, l, now, l * 300, held ? 1 : 0
}
END {
    for (i = 1; i <= n; i++) {
        if (sg[i] == 0 || (i > 1 && sg[i - 1] > 0)) continue
        j = runend(i)
        if (alert_arrived == 1) arrival(i, j)
        if (alert_empty == 1) departure(i, j)
    }
}

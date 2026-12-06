# Pass 2 of a read: the views (SPEC R80 to R82a, R86e, R87). It reads the history stream in time
# order once, keeps the state of the flat as counters and the hours as one number each, and prints
# the view named by -v view=... (see /usr/sbin/lw-presence for the list and the columns), or, with
# -v views="VIEW[:ARG[:ARG2]] ...", each of them behind a `## VIEW ARG ARG2` line.
# Input: X lines (now, nowslot, first), K lines (the classes of pass 1, the table of the cache), C
# lines (the explicit settings), N and O lines (device and owner names), then optionally the checkpoint (Z lines, below) and the
# stream (P, A, E, T lines) that follows it. Output lines are TSV; the first field is the record
# type. Limits come as -v K_*.
#
# The checkpoint (the cache of SPEC R83 read speed): -v view=checkpoint -v cpf=FILE -v cphf=FILE runs
# the stream of the flushed history only and writes the state at its end instead of a view, as Z lines
# (cpf: the scalars, the devices present and active, the guest runs of the open period, the stays;
# cphf: one line per hour with samples). A later run that reads these two files before the stream of
# the newer lines (RAM) ends in the state of one run over both streams, so it prints the same views.
# -v part=head|rows splits the day view: the day's state and flat row (from the whole history), and the
# rows of the devices (from the stream of that month alone, which starts with a snapshot).
# R79b: an explicit setting (C line, the settings the cache was made with) wins, also for a device not
# in the table. R83j: the device list (view classes) shows the settings stored now (D lines) and
# what the table decided for a device on Auto; for a device whose setting went back to Auto after an
# explicit one, what Auto gave in the table (field 12 of a V line; field 13 is the setting the table was made with, `a`, `h` or `g`, which the bot's open list uses to see whether that estimate is exact; fields 14 and 15 are the name without the owner's and the owner's name or empty, for the name field of the LuCI page, R117)
function cl(m) {
    if (m in cset) return cset[m] == "home" ? "h" : "g"
    return (m in cls) ? cls[m] : "g"
}
function dcl(m) {
    if (m in dset) return dset[m] == "home" ? "h" : "g"
    return (m in kac) ? kac[m] : "g"
}
# bn: the name without the owner's (the DHCP name the history kept, else the end of the MAC); R117's field shows it as its placeholder
function bn(m) {
    if ((m in dname) && dname[m] != "") return dname[m]
    return "Unknown device (…" substr(m, 9, 2) ":" substr(m, 11, 2) ")"
}
function nm(m) {
    if (m in oname) return oname[m]
    return bn(m)
}
# the local hour of the slot s: HB is its number, HEND the first slot of the next one
function hseg(s,   x) {
    x = fdiv(lt(s * 300), 300)
    HB = fdiv(x, 12)
    HEND = s + HB * 12 + 12 - x
}
# an hour of a device's own row, and of the flat (R80): its character
function lvl(n, g,   k) {
    if (n > 0) { k = int((n + 2) / 3); return k > 4 ? 4 : k }
    return g > 0 ? "q" : "e"
}
function hchar(hb) {
    if (hb > curhb) return "-"
    if (!(hb in hs)) return exists_hour(hb) ? "n" : "-"
    return lvl(ha[hb] + 0, hg[hb] + 0) ""
}

# --- the state of the flat ----------------------------------------------------------------------
function hmark(m, s, e,   x, y) {
    for (x = s; x < e; x = y) {
        hseg(x); y = HEND < e ? HEND : e
        if (hlast[m] != HB) { hlast[m] = HB; hhc[HB]++ }
    }
}
function pjoin(m) {
    pres[m] = 1
    if (cl(m) == "h") nH++
    else { nG++; needtouch = 1 }
}
function aon(m, y) {
    if (!(m in pres) || (m in act)) return
    act[m] = 1; nA++
    if (cl(m) == "h") { nHA++; astart[m] = y }
}
function aoff(m, y) {
    if (!(m in act)) return
    delete act[m]; nA--
    if (cl(m) == "h") { nHA--; hmark(m, astart[m], y) }
}
# lp: the last slot a device was present (the classes view shows it for the newest samples)
function pleave(m, y) {
    if (!(m in pres)) return
    aoff(m, y)
    lp[m] = y - 1
    delete pres[m]
    if (cl(m) == "h") nH--
    else nG--
}
function clearstate(at,   m) {
    for (m in act) aoff(m, at)
    for (m in pres) lp[m] = at - 1
    delete pres
    nG = 0; nH = 0
}
function ptokens(y, snap,   i, m, op) {
    if (snap) clearstate(LE)
    for (i = 4; i <= NF; i++) {
        m = substr($i, 1, 12); op = substr($i, 13, 1)
        if (op == "+") pjoin(m)
        else pleave(m, y)
    }
}
function atokens(y, snap,   i, m, op) {
    if (snap) for (m in act) aoff(m, LE)
    for (i = 4; i <= NF; i++) {
        m = substr($i, 1, 12); op = substr($i, 13, 1)
        if (op == "+") aon(m, y)
        else aoff(m, y)
    }
}

# --- guest runs, joined periods, stays (R81 family) ---------------------------------------------
function touchall(   m) {
    for (m in pres) if (cl(m) != "h") { if (!(m in fr)) fr[m] = gi; lr[m] = gi }
    needtouch = 0
}
function addstay(p, q,   k, ph) {
    ns++
    Ss[ns] = gs[p]; Se[ns] = ge[q]
    ph = 0
    for (k = p; k <= q; k++) if (gm[k] > ph) ph = gm[k]
    Sp[ns] = ph
    Sn[ns] = nights(gs[p] * 300, ge[q] * 300)
    Sk[ns] = Sn[ns] > 0 ? "stay" : "visit"
}
# a joined period (the guest runs p0..p1) is cut at a gap of K_SPLIT slots without a 03:00 that no
# guest device spans, that is a change of guests (R81a)
function period(p0, p1,   g, m, pa, cut) {
    for (g = p0; g < p1; g++) span[g] = 0
    for (m in fr) for (g = fr[m]; g < lr[m]; g++) span[g]++
    pa = p0
    for (g = p0; g <= p1; g++) {
        cut = 0
        if (g < p1 && gs[g + 1] - ge[g] >= K_SPLIT && span[g] == 0 &&
            nights(ge[g] * 300, gs[g + 1] * 300) == 0) cut = 1
        if (g == p1 || cut) { addstay(pa, g); pa = g + 1 }
    }
}
function endguest() { ge[gi] = gre; gm[gi] = gmax; ing = 0 }
function startguest(a) {
    if (ing) endguest()
    if (gi > 0 && a - ge[gi] >= K_JOIN) { period(ps, gi); delete fr; delete lr; ps = gi + 1 }
    if (gi == 0) ps = 1
    gi++; gs[gi] = a; gmax = 0; ing = 1; needtouch = 1
}

# --- one run: the valid slots [a,b) in which the state did not change ---------------------------
function run(a, b,   s, e, n, m, l) {
    if (b <= a) return
    if (mins < 0) mins = a
    last = b - 1; LE = b
    nvalid += b - a
    for (s = a; s < b; s = e) {
        hseg(s)
        e = HEND < b ? HEND : b
        n = e - s
        hs[HB] += n
        if (nA > 0) ha[HB] += n
        if (nG > 0) { hg[HB] += n; if (nG > hm[HB]) hm[HB] = nG }
        if (dayrows && e > DS && s < DE) {
            for (m in pres) {
                dp[m, HB] += n; dpt[m] += n
                if (m in act) { da[m, HB] += n; dat[m] += n }
            }
        }
    }
    if (nG > 0) {
        if (!ing || a != gre + 1) startguest(a)
        gre = b - 1
        if (nG > gmax) gmax = nG
        if (needtouch) touchall()
    } else if (ing) endguest()
    if (view == "rawtail" && b > arg + 0) {
        l = ""
        for (m in pres) l = l " " m ":" ((m in act) ? "a" : "p")
        for (s = (a > arg + 0 ? a : arg + 0); s < b; s++) print s l
    }
}

# --- the stream ---------------------------------------------------------------------------------
$1 == "X" { if ($2 == "now") now = $3 + 0; else if ($2 == "nowslot") nowslot = $3 + 0; next }
$1 == "K" { cls[$2] = $3; kac[$2] = ($9 == "" ? $3 : $9); set[$2] = $4; kf[$2] = $5 + 0; kl[$2] = $6 + 0; kal[$2] = $7 + 0; kd[$2] = $8 + 0; next }
$1 == "N" { split($0, f, "\t"); dlink[f[2]] = f[3]; dfs[f[2]] = f[4] + 0; dls[f[2]] = f[5] + 0; dname[f[2]] = f[6]; ndev++; next }
$1 == "O" { split($0, f, "\t"); oname[f[2]] = f[3]; next }
$1 == "C" { cset[$2] = $3; next }
$1 == "D" { dset[$2] = $3; next }
$1 == "L" { kend = $2 + 0; next }
$1 == "Z" { zload(); next }
$1 == "P" || $1 == "A" {
    y = $2 + 0
    if (open && y < runstart) next
    if ($3 == "s") {
        if ($1 == "P") ptokens(y, 1); else atokens(y, 1)
        open = 1; runstart = y
        next
    }
    if (!open) next
    run(runstart, y); runstart = y
    if ($1 == "P") ptokens(y, 0); else atokens(y, 0)
    next
}
$1 == "E" { if (open) { run(runstart, $2 + 1); open = 0 } clearstate($2 + 1); next }
$1 == "T" { if (open && $2 + 1 >= runstart) { run(runstart, $2 + 1); runstart = $2 + 1 } next }

# --- the views ----------------------------------------------------------------------------------
function cover(dn, kind,   i, ds, de) {
    ds = dstart(dn) / 300; de = dstart(dn + 1) / 300
    for (i = 1; i <= ns; i++) if (Ss[i] < de && Se[i] >= ds && (kind == "" || Sk[i] == kind)) return i
    return 0
}
# the state of a day (R82): stay, visit, nodata, empty, future
function dstate(dn,   hb, t, due, ds) {
    if (dn > today) return "future"
    if (cover(dn, "stay")) return "stay"
    if (cover(dn, "visit")) return "visit"
    t = 0
    for (hb = dn * 24; hb < dn * 24 + 24; hb++) if (hb in hs) t += hs[hb]
    ds = dstart(dn) / 300
    due = (dn == today) ? nowslot - ds + 1 : dslots(dn)
    return (due > 0 && t * 2 < due) ? "nodata" : "empty"
}
function monthnights(mk,   i, n) {
    for (i = 1; i <= ns; i++) n += nights(Ss[i] * 300, Se[i] * 300, mk)
    return n + 0
}
function monthstays(mk,   i, n, y, m, ms, me) {
    y = substr(mk, 1, 4) + 0; m = substr(mk, 5, 2) + 0
    ms = dstart(dfc(y, m, 1)) / 300
    me = dstart(dfc(y, m, 1) + ndays(y, m)) / 300
    for (i = 1; i <= ns; i++) if (Sk[i] == "stay" && Ss[i] < me && Se[i] >= ms) n++
    return n + 0
}
function mkfmt(mk) { return substr(mk, 1, 4) "-" substr(mk, 5, 2) }
function msamples(   hb, dn, k) {
    for (hb in hs) {
        dn = fdiv(hb + 0, 24)
        if (!(dn in dmk)) dmk[dn] = ymk(dn)
        k = dmk[dn]
        msamp[k] += hs[hb]
    }
}
function stayline(i,   open2) {
    open2 = ongoing && i == ns
    printf "%s\t%s\t%s\t%d\t%d\t%d\t%d\n", Sk[i], fdt(Ss[i] * 300), open2 ? "" : fdt(Se[i] * 300), Sn[i], Sp[i], Ss[i] * 300, open2 ? 0 : Se[i] * 300
}
function view_stays(   i, lo, hi, ok, mk, y, m) {
    for (i = ns; i >= 1; i--) {
        ok = 1
        if (arg ~ /^[0-9]+$/ && arg + 0 > 0) ok = (ongoing && i == ns) || Se[i] * 300 >= now - arg * 86400
        else if (arg ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]$/) {
            y = substr(arg, 1, 4) + 0; m = substr(arg, 6, 2) + 0
            lo = dstart(dfc(y, m, 1)) / 300; hi = dstart(dfc(y, m, 1) + ndays(y, m)) / 300
            ok = Ss[i] < hi && Se[i] >= lo
        }
        if (ok) { printf "S\t"; stayline(i) }
    }
}
# the months arg (default: this one), arg2 of them (default 1), each with its M line and its D lines
function view_calendar(   mk, y, m, n, i) {
    mk = arg
    if (mk == "") mk = mkfmt(ymk(today))
    y = substr(mk, 1, 4) + 0; m = substr(mk, 6, 2) + 0
    n = (arg2 ~ /^[0-9]+$/ && arg2 + 0 > 0) ? arg2 + 0 : 1
    msamples()
    for (i = 0; i < n; i++) {
        calmonth(y, m)
        if (++m > 12) { m = 1; y++ }
    }
}
function calmonth(y, m,   mk, d, dn0, prev, next2, k) {
    mk = sprintf("%04d%02d", y, m)
    for (k in msamp) {
        if (k < mk && (prev == "" || k > prev)) prev = k
        if (k > mk && (next2 == "" || k < next2)) next2 = k
    }
    printf "M\t%s\t%d\t%d\t%d\t%s\t%s\n", mkfmt(mk), monthnights(mk), monthstays(mk), (mk in msamp) ? 1 : 0,
        prev == "" ? "-" : mkfmt(prev), next2 == "" ? "-" : mkfmt(next2)
    dn0 = dfc(y, m, 1)
    for (d = 0; d < ndays(y, m); d++) printf "D\t%s\t%s\n", ymd(dn0 + d), dstate(dn0 + d)
}
function view_hours(   n, dn, h, row) {
    n = (arg ~ /^[0-9]+$/ && arg + 0 > 0) ? arg + 0 : 30
    printf "W\t%s\t%s\n", ymd(today - n + 1), ymd(today)
    for (dn = today - n + 1; dn <= today; dn++) {
        row = ""
        for (h = 0; h < 24; h++) row = row hchar(dn * 24 + h)
        printf "H\t%s\t%s\n", ymd(dn), row
    }
}
function view_day(   dn, row, h, m, n, i, j, t, st, ph) {
    dn = DAYN
    if (part != "rows") {
        st = dstate(dn)
        i = cover(dn, "stay"); if (!i) i = cover(dn, "visit")
        ph = hm[dn * 24 + 3] + 0
        printf "Y\t%s\t%s\t%s\t%s\t%s\t%d\n", ymd(dn), st, i ? fdt(Ss[i] * 300) : "",
            (i && !(ongoing && i == ns)) ? fdt(Se[i] * 300) : "", i ? Sk[i] : "", ph
        row = ""
        for (h = 0; h < 24; h++) row = row hchar(dn * 24 + h)
        printf "R\tflat\t-\t%s\t0\t\n", row
    }
    if (part == "head") return
    delete order
    n = 0
    for (m in dpt) order[++n] = m
    for (i = 2; i <= n; i++) {                       # guests first, then the most active
        t = order[i]
        for (j = i - 1; j >= 1 && dayless(order[j], t); j--) order[j + 1] = order[j]
        order[j + 1] = t
    }
    for (i = 1; i <= n; i++) {
        m = order[i]; row = ""
        for (h = 0; h < 24; h++) {
            t = dn * 24 + h
            if (t > curhb) row = row "-"
            else if (!(t in hs)) row = row (exists_hour(t) ? "n" : "-")
            else if (da[m, t] > 0) row = row lvl(da[m, t], 0)
            else row = row ((cl(m) != "h" && dp[m, t] > 0) ? "q" : "e")
        }
        printf "R\t%s\t%s\t%s\t%d\t%s\n", macfmt(m), cl(m) == "h" ? "home" : "guest", row, dat[m] + 0, nm(m)
    }
}
# true when device b ranks before device a (a guest before a home device, then more active samples)
function dayless(a, b) {
    if ((cl(a) != "h") != (cl(b) != "h")) return cl(b) != "h"
    if (dat[a] != dat[b]) return dat[b] > dat[a]
    return b < a
}
function exists_hour(hb) { return lhour(utc_of_local(hb * 3600)) == hb }
function gapline(s, e, n) {
    printf "G\t%s %02d\t%s %02d\t%d\n", ymd(fdiv(s, 24)), s % 24, ymd(fdiv(e, 24)), e % 24, n
}
# the hours without a sample between the first and the newest sample, adjacent ones merged (R82a);
# an hour that the local clock skips is not one; arg and arg2 limit them to the days of that range
function view_gaps(   hb, h0, h1, s, e, n, lo, hi) {
    if (mins < 0) return
    lo = -1e18; hi = 1e18
    if (arg ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/) {
        lo = dfc(substr(arg, 1, 4) + 0, substr(arg, 6, 2) + 0, substr(arg, 9, 2) + 0) * 24
        hi = lo + 23
        if (arg2 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/)
            hi = dfc(substr(arg2, 1, 4) + 0, substr(arg2, 6, 2) + 0, substr(arg2, 9, 2) + 0) * 24 + 23
    }
    h0 = lhour(mins * 300); h1 = lhour(last * 300)
    s = -1
    for (hb = h0; hb <= h1; hb++) {
        if (hb in hs) {
            if (s >= 0) { gapline(s, e, n); s = -1; n = 0 }
            continue
        }
        if (!exists_hour(hb)) continue
        if (hb < lo || hb > hi) {
            if (s >= 0) { gapline(s, e, n); s = -1; n = 0 }
            continue
        }
        if (s < 0) s = hb
        e = hb; n++
    }
    if (s >= 0) gapline(s, e, n)
}
function view_nights(   k, mi, mk, best, bn, nn) {
    msamples()
    civil(today); mi = CY * 12 + CM - 1
    for (k = 11; k >= 0; k--) {
        mk = sprintf("%04d%02d", int((mi - k) / 12), (mi - k) % 12 + 1)
        nn = monthnights(mk)
        printf "M\t%s\t%d\t%d\t%d\n", mkfmt(mk), nn, monthstays(mk), (mk in msamp) ? 1 : 0
        if (nn > bn) { bn = nn; best = mk }
    }
    if (bn > 0) printf "B\t%s\t%d\n", mkfmt(best), bn
}
function view_now(   state, since, m) {
    if (last < 0) state = "nodata"
    else if (now - last * 300 > K_STALE) state = "nodata"
    else state = (ing_end) ? "someone" : "empty"
    if (last < 0) since = 0
    else if (state == "nodata") since = last * 300
    else if (ing_end) since = Ss[ns] * 300
    else since = ns > 0 ? Se[ns] * 300 : 0
    printf "N\t%s\t%d\t%s\t%d\t%d\n", state, since, (since > 0) ? fdt(since) : "", ing_end ? nG : 0, (last < 0) ? 0 : last * 300
    if (state != "nodata") for (m in act) if (cl(m) == "h") printf "A\t%s\t%s\n", macfmt(m), nm(m)
}
function view_status() {
    printf "T\t%d\t%d\t%d\t%d\n", mins < 0 ? 0 : mins * 300, last < 0 ? 0 : last * 300, nvalid, ndev
}
# the table of the cache lists the devices of the flushed history; a device that came after it is
# there as a guest on Auto, with its times from the device list, and the newest samples move the
# last time of a device (lp) and say who is there now
function view_classes(   m, n, i, j, t, days, nowp) {
    days = (arg ~ /^[0-9]+$/) ? arg + 0 : 30
    for (m in pres) lp[m] = last
    for (m in dfs) {
        if ((m in cls) || (dls[m] <= kend && !(m in pres))) continue
        kf[m] = dfs[m]; kl[m] = dls[m]; kal[m] = 0; kd[m] = 1; known[m] = 1
    }
    for (m in cls) known[m] = 1
    delete order
    for (m in known) {
        if ((m in lp) && lp[m] > kl[m]) kl[m] = lp[m]
        if (days > 0 && kl[m] * 300 < now - days * 86400) continue
        order[++n] = m
    }
    for (i = 2; i <= n; i++) {
        t = order[i]
        for (j = i - 1; j >= 1 && (kl[order[j]] < kl[t] || (kl[order[j]] == kl[t] && order[j] > t)); j--) order[j + 1] = order[j]
        order[j + 1] = t
    }
    for (i = 1; i <= n; i++) {
        m = order[i]
        nowp = ((m in pres) && last >= 0 && now - last * 300 <= K_STALE) ? 1 : 0
        printf "V\t%s\t%s\t%s\t%s\t%s\t%d\t%d\t%d\t%d\t%d\t%s\t%s\t%s\t%s\n", macfmt(m), nm(m), (m in dlink) ? dlink[m] : "wifi",
            (m in dset) ? dset[m] : "auto", dcl(m) == "h" ? "home" : "guest",
            kf[m] * 300, kl[m] * 300, nowp, kal[m], kd[m], ((m in kac) ? kac[m] : "g") == "h" ? "home" : "guest", (m in set) ? set[m] : "-",
            bn(m), (m in oname) ? oname[m] : ""
    }
}
function view_csvstays(   i, n, line, size, from, k, cap) {
    n = 0
    for (i = 1; i <= ns; i++) {
        if (Sk[i] != "stay") continue
        line = fdt(Ss[i] * 300) "," ((ongoing && i == ns) ? "" : fdt(Se[i] * 300)) "," Sn[i] "," Sp[i]
        L[++n] = line
    }
    csvout("start,end,nights,devices", n)
}
function view_csvhours(   hb, h0, h1, n, line, lv, g) {
    if (mins < 0) { csvout("date,hour,level,guest_devices,home_devices_active", 0); return }
    h0 = lhour(mins * 300); h1 = lhour(last * 300)
    for (hb = h0; hb <= h1; hb++) {
        if (!exists_hour(hb)) continue
        if (hb in hs) {
            if (ha[hb] > 0) lv = lvl(ha[hb], 0); else lv = (hg[hb] > 0) ? "quiet" : "empty"
            if (lv == 1) lv = "0.25"; else if (lv == 2) lv = "0.5"; else if (lv == 3) lv = "0.75"; else if (lv == 4) lv = "1"
            line = sprintf("%s,%02d,%s,%d,%d", ymd(fdiv(hb, 24)), hb % 24, lv, hm[hb] + 0, hhc[hb] + 0)
        } else line = sprintf("%s,%02d,nodata,,", ymd(fdiv(hb, 24)), hb % 24)
        L[++n] = line
    }
    csvout("date,hour,level,guest_devices,home_devices_active", n)
}
# the file of the csv views: the header and the newest lines that fit K_CSV bytes (R86e); prints
# `F <stays|hours> <bytes> <date of the first line kept, or -> <1 when lines were left out>`
function csvout(header, n,   size, from, k) {
    size = length(header) + 1
    from = n + 1
    for (k = n; k >= 1; k--) {
        if (size + length(L[k]) + 1 > K_CSV) break
        size += length(L[k]) + 1
        from = k
    }
    print header > arg
    for (k = from; k <= n; k++) print L[k] > arg
    close(arg)
    printf "F\t%s\t%d\t%s\t%d\n", substr(view, 4), size, (from <= n) ? substr(L[from], 1, 10) : "-", (from > 1) ? 1 : 0
}
# --- the checkpoint -----------------------------------------------------------------------------
function zload(   k, v) {
    k = $2
    if (k == "s") {
        v = $4 + 0
        if ($3 == "open") open = v
        else if ($3 == "runstart") runstart = v
        else if ($3 == "mins") mins = v
        else if ($3 == "last") last = v
        else if ($3 == "LE") LE = v
        else if ($3 == "nvalid") nvalid = v
        else if ($3 == "nA") nA = v
        else if ($3 == "nHA") nHA = v
        else if ($3 == "nG") nG = v
        else if ($3 == "nH") nH = v
        else if ($3 == "ing") ing = v
        else if ($3 == "gi") gi = v
        else if ($3 == "ps") ps = v
        else if ($3 == "gmax") gmax = v
        else if ($3 == "gre") gre = v
        else if ($3 == "needtouch") needtouch = v
        else if ($3 == "ns") ns = v
    }
    else if (k == "p") pres[$3] = 1
    else if (k == "c") { act[$3] = 1; astart[$3] = $4 + 0 }
    else if (k == "hl") hlast[$3] = $4 + 0
    else if (k == "l") lp[$3] = $4 + 0
    else if (k == "f") { fr[$3] = $4 + 0; lr[$3] = $5 + 0 }
    else if (k == "g") { gs[$3 + 0] = $4 + 0; ge[$3 + 0] = $5 + 0; gm[$3 + 0] = $6 + 0 }
    else if (k == "t") { Ss[$3 + 0] = $4 + 0; Se[$3 + 0] = $5 + 0; Sp[$3 + 0] = $6 + 0; Sn[$3 + 0] = $7 + 0; Sk[$3 + 0] = $8 }
    else if (k == "h") {
        if ($4 >= 0) hs[$3 + 0] = $4 + 0
        ha[$3 + 0] = $5 + 0; hg[$3 + 0] = $6 + 0
        if ($7 > 0) hm[$3 + 0] = $7 + 0
        if ($8 > 0) hhc[$3 + 0] = $8 + 0
    }
}
function zs(n, v) { printf "Z s %s %d\n", n, v > cpf }
function dumpstate(   m, i, hb) {
    printf "" > cpf; printf "" > cphf      # both files exist, whatever the history holds
    zs("open", open); zs("runstart", runstart); zs("mins", mins); zs("last", last); zs("LE", LE)
    zs("nvalid", nvalid); zs("nA", nA); zs("nHA", nHA); zs("nG", nG); zs("nH", nH); zs("ing", ing)
    zs("gi", gi); zs("ps", ps); zs("gmax", gmax); zs("gre", gre); zs("needtouch", needtouch); zs("ns", ns)
    for (m in pres) printf "Z p %s\n", m > cpf
    for (m in act) printf "Z c %s %d\n", m, astart[m] > cpf
    for (m in hlast) printf "Z hl %s %d\n", m, hlast[m] > cpf
    for (m in lp) printf "Z l %s %d\n", m, lp[m] > cpf
    for (m in fr) printf "Z f %s %d %d\n", m, fr[m], lr[m] > cpf
    for (i = (ps > 1 ? ps : 1); i <= gi; i++) printf "Z g %d %d %d %d\n", i, gs[i], ge[i], gm[i] > cpf
    for (i = 1; i <= ns; i++) printf "Z t %d %d %d %d %d %s\n", i, Ss[i], Se[i], Sp[i], Sn[i], Sk[i] > cpf
    for (hb in hs) printf "Z h %d %d %d %d %d %d\n", hb, hs[hb], ha[hb], hg[hb], hm[hb], hhc[hb] > cphf
    for (hb in hhc) if (!(hb in hs)) printf "Z h %d -1 0 0 0 %d\n", hb, hhc[hb] > cphf
    close(cpf); close(cphf)
}

# --- the end: the views of this read ------------------------------------------------------------
function emit() {
    if (view == "stays") view_stays()
    else if (view == "calendar") view_calendar()
    else if (view == "hours") view_hours()
    else if (view == "gaps") view_gaps()
    else if (view == "nights") view_nights()
    else if (view == "now") view_now()
    else if (view == "status") view_status()
    else if (view == "classes") view_classes()
    else if (view == "csvstays") view_csvstays()
    else if (view == "csvhours") view_csvhours()
    else if (view == "day") view_day()
}
BEGIN {
    mins = -1; last = -1; LE = 0; tz_init(tz)
    if (view == "day" && arg ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]$/) {
        DAYN = dfc(substr(arg, 1, 4) + 0, substr(arg, 6, 2) + 0, substr(arg, 9, 2) + 0)
        DS = dstart(DAYN) / 300; DE = dstart(DAYN + 1) / 300; dayrows = (part != "head")
    }
}
END {
    if (view == "checkpoint") { dumpstate(); exit }
    for (m in act) if (cl(m) == "h") hmark(m, astart[m], LE)   # still active at the newest sample
    ingEnd = ing
    if (ing) endguest()
    if (gi > 0) period(ps, gi)
    ing_end = ingEnd && ns > 0 && Se[ns] == last
    ongoing = ing_end
    today = ldn(now); curhb = lhour(now)
    if (views == "") { emit(); exit }
    n = split(views, vl, " ")
    for (i = 1; i <= n; i++) {
        split(vl[i], vp, ":")
        view = vp[1]; arg = vp[2]; arg2 = vp[3]
        printf "## %s%s%s\n", view, arg == "" ? "" : " " arg, arg2 == "" ? "" : " " arg2
        emit()
    }
}

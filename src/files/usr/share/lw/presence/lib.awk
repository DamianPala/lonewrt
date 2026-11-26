# Shared functions of the presence recorder's awk programs (SPEC R78 to R86e). Loaded first with
# `awk -f lib.awk -f <program>.awk`; busybox awk, so no gawk extensions, and no %d above 2^31.
#
# Time: samples are numbered in slots of 300 s (slot = epoch / 300). Local time follows the POSIX
# zone string of /etc/TZ (R39), worked out here from the string instead of by libc, so a day, an
# hour or a 03:00 means the same in every program and in every test. Supported: `STD-1`,
# `STD-1DST,Mm.w.d[/time],Mm.w.d[/time]` with the quoted `<+03>` names and a negative or >24 h time;
# a zone with another rule form is read as without DST.

function fdiv(a, b) { return (a - ((a % b) + b) % b) / b }

# --- calendar -----------------------------------------------------------------------------------
# days since 1970-01-01 of a civil date, and back (Howard Hinnant's algorithms)
function dfc(y, m, d,   era, yoe, doy, doe) {
    if (m <= 2) y--
    era = fdiv(y, 400)
    yoe = y - era * 400
    doy = int((153 * (m + (m > 2 ? -3 : 9)) + 2) / 5) + d - 1
    doe = yoe * 365 + int(yoe / 4) - int(yoe / 100) + doy
    return era * 146097 + doe - 719468
}
# civil(z) sets CY, CM, CD
function civil(z,   era, doe, yoe, doy, mp) {
    z += 719468
    era = fdiv(z, 146097)
    doe = z - era * 146097
    yoe = int((doe - int(doe / 1460) + int(doe / 36524) - int(doe / 146096)) / 365)
    doy = doe - (365 * yoe + int(yoe / 4) - int(yoe / 100))
    mp = int((5 * doy + 2) / 153)
    CD = doy - int((153 * mp + 2) / 5) + 1
    CM = mp < 10 ? mp + 3 : mp - 9
    CY = yoe + era * 400 + (CM <= 2 ? 1 : 0)
}
function ndays(y, m) {
    if (m == 2) return (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) ? 29 : 28
    return (m == 4 || m == 6 || m == 9 || m == 11) ? 30 : 31
}

# --- the zone -----------------------------------------------------------------------------------
function tz_name(s,   c) {
    if (substr(s, TZ_I, 1) == "<") { TZ_I += index(substr(s, TZ_I), ">"); return }
    while ((c = substr(s, TZ_I, 1)) ~ /[A-Za-z]/) TZ_I++
}
# [+-]hh[:mm[:ss]] at TZ_I, in seconds
function tz_num(s,   sg, h, m, sc) {
    sg = 1
    if (substr(s, TZ_I, 1) == "-") { sg = -1; TZ_I++ } else if (substr(s, TZ_I, 1) == "+") TZ_I++
    h = 0; m = 0; sc = 0
    while (substr(s, TZ_I, 1) ~ /^[0-9]$/) { h = h * 10 + substr(s, TZ_I, 1); TZ_I++ }
    if (substr(s, TZ_I, 1) == ":") {
        TZ_I++
        while (substr(s, TZ_I, 1) ~ /^[0-9]$/) { m = m * 10 + substr(s, TZ_I, 1); TZ_I++ }
        if (substr(s, TZ_I, 1) == ":") {
            TZ_I++
            while (substr(s, TZ_I, 1) ~ /^[0-9]$/) { sc = sc * 10 + substr(s, TZ_I, 1); TZ_I++ }
        }
    }
    return sg * (h * 3600 + m * 60 + sc)
}
# Mm.w.d[/time] at TZ_I into TZ_R<which>M/W/D/T; 0 when it is another form
function tz_rule(s, w,   v) {
    if (substr(s, TZ_I, 1) != "M") return 0
    TZ_I++
    v = 0; while (substr(s, TZ_I, 1) ~ /^[0-9]$/) { v = v * 10 + substr(s, TZ_I, 1); TZ_I++ }
    TZ_RM[w] = v; TZ_I++
    v = 0; while (substr(s, TZ_I, 1) ~ /^[0-9]$/) { v = v * 10 + substr(s, TZ_I, 1); TZ_I++ }
    TZ_RW[w] = v; TZ_I++
    v = 0; while (substr(s, TZ_I, 1) ~ /^[0-9]$/) { v = v * 10 + substr(s, TZ_I, 1); TZ_I++ }
    TZ_RD[w] = v
    TZ_RT[w] = 7200
    if (substr(s, TZ_I, 1) == "/") { TZ_I++; TZ_RT[w] = tz_num(s) }
    return 1
}
function tz_init(s) {
    TZ_I = 1; TZ_DST = 0
    tz_name(s)
    TZ_STD = -tz_num(s)
    if (TZ_I > length(s)) return
    tz_name(s)
    TZ_DSTOFF = TZ_STD + 3600
    if (substr(s, TZ_I, 1) != "," && TZ_I <= length(s)) TZ_DSTOFF = -tz_num(s)
    if (substr(s, TZ_I, 1) == ",") {
        TZ_I++
        if (!tz_rule(s, 1)) return
        if (substr(s, TZ_I, 1) != ",") return
        TZ_I++
        if (!tz_rule(s, 2)) return
    } else {
        TZ_RM[1] = 3; TZ_RW[1] = 2; TZ_RD[1] = 0; TZ_RT[1] = 7200
        TZ_RM[2] = 11; TZ_RW[2] = 1; TZ_RD[2] = 0; TZ_RT[2] = 7200
    }
    TZ_DST = 1
}
# the local midnight (as a day number) on which rule w falls in year y
function tz_ruleday(y, w,   first, dow, d) {
    first = dfc(y, TZ_RM[w], 1)
    dow = ((first % 7) + 11) % 7
    d = 1 + (TZ_RD[w] - dow + 7) % 7 + (TZ_RW[w] - 1) * 7
    if (d > ndays(y, TZ_RM[w])) d -= 7
    return dfc(y, TZ_RM[w], d)
}
# UTC offset (seconds east) at the UTC epoch t
function off(t,   y, s, e) {
    if (!TZ_DST) return TZ_STD
    y = 1970 + int((t + TZ_STD) / 31556952)
    if (!(y in TZ_S)) {
        TZ_S[y] = tz_ruleday(y, 1) * 86400 + TZ_RT[1] - TZ_STD
        TZ_E[y] = tz_ruleday(y, 2) * 86400 + TZ_RT[2] - TZ_DSTOFF
    }
    s = TZ_S[y]; e = TZ_E[y]
    if (s < e) return (t >= s && t < e) ? TZ_DSTOFF : TZ_STD
    return (t >= e && t < s) ? TZ_STD : TZ_DSTOFF
}

# --- local time ---------------------------------------------------------------------------------
function lt(t) { return t + off(t) }
function ldn(t) { return fdiv(lt(t), 86400) }
# the UTC epoch of the local time L
function utc_of_local(L,   t) { t = L - off(L - TZ_STD); return L - off(t) }
function dstart(dn) { return utc_of_local(dn * 86400) }
# slots of local day dn (288, and 276 or 300 on a day with a clock change)
function dslots(dn) { return (dstart(dn + 1) - dstart(dn)) / 300 }
function ymd(dn) { civil(dn); return sprintf("%04d-%02d-%02d", CY, CM, CD) }
function ymk(dn) { civil(dn); return sprintf("%04d%02d", CY, CM) }
function hhmm(t,   x) { x = lt(t); x = x - fdiv(x, 86400) * 86400; return sprintf("%02d:%02d", int(x / 3600), int((x % 3600) / 60)) }
function fdt(t) { return ymd(ldn(t)) " " hhmm(t) }
# local hour number of the epoch t (day number * 24 + hour)
function lhour(t) { return fdiv(lt(t), 3600) }
# the 03:00 instants of the local days from t0 to t1 inclusive: their number, and the one in the
# month key mk (YYYYMM) when mk is given
function nights(t0, t1, mk,   d, d1, x, n) {
    d = ldn(t0); d1 = ldn(t1); n = 0
    for (; d <= d1; d++) {
        x = utc_of_local(d * 86400 + 10800)
        if (x >= t0 && x <= t1 && (mk == "" || ymk(d) == mk)) n++
    }
    return n
}

# --- stream tokens ------------------------------------------------------------------------------
# the MAC of a stream token is 12 lower-case hex digits; mac12 turns aa:bb:.. into it, macfmt back
function mac12(s) { gsub(/:/, "", s); return tolower(s) }
function macfmt(m) {
    return substr(m, 1, 2) ":" substr(m, 3, 2) ":" substr(m, 5, 2) ":" substr(m, 7, 2) ":" substr(m, 9, 2) ":" substr(m, 11, 2)
}
# locally administered unicast address (R79): the second digit is 2, 6, a or e
function is_la(m) { return substr(m, 2, 1) ~ /^[26ae]$/ }
# one-line text: control characters and tabs gone, at most 40 bytes
function clean(s) { gsub(/[^ -~]/, "", s); return substr(s, 1, 40) }

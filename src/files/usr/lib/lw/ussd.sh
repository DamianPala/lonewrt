# The USSD walk of remote SIM control (SPEC R135 to R138, R136a to R136f): the code behind
# /usr/sbin/lw-ussd. Sourced by it after common.sh. POSIX sh for busybox ash; every name has the us_
# prefix. The service (remote.sh, rs_act_ussd) writes the request and starts the worker; this file
# walks the path on the modem in 2G, leaves the last screen for the service to send, and gives the
# modem its mode back. Nothing here knows an operator: the codes come from the owner's SMS (R139).
# shellcheck disable=SC2034  # US_* are read by /usr/sbin/lw-ussd
#
# State is in RAM, in $US_RUN (= $NT_RUN/ussd, the service's directory):
#   w/steps    the code and the choices, one a line (written by the service)
#   w/admin    the admin number the walk is for
#   w/old/sN   the screens the step N got in the walk before, for the comparison of R135f
#   w/state    where the walk stands (phase, step, the mode and wwan before it, the worker's pid): what
#              the recovery of a walk cut short needs (R136d, us_recover)
#   w/out      the result, key=value lines: kind (ok, stopped, changed, busy), step, menu, err
#   w/screen   the screen the result is about, decoded to UTF-8 (R133b is the service's business)
#   w/path/    the path to keep: steps and the screen of each step (absent when it is cleared)
#   w/reply    written after w/out: the service may send the reply now, before the mode is back
#   w/done     the walk is over (the mode is back, or not): its content is ok or not-restored
#   scan       the service's pid while its store scan waits for its turn at the AT lock (R135e)
# Every constant is an environment variable with the value of the spec as default, so no test waits
# minutes; the timing is on the uptime clock of the host, the hold on the scripts' clock (lw_uptime).

US_RUN=${LW_NOTIFY_RUN:-/tmp/lw-notify}/ussd
US_W=$US_RUN/w
US_TAG=lw-sms
US_CLOCK=${LW_USSD_CLOCK:-/proc/uptime}
# R136e: the 2G network must be there this long after the switch; R138: a first step that gets
# "retry operation" is tried again until this long after the switch
US_SETTLE=${LW_USSD_SETTLE:-60}
US_RETRY=${LW_USSD_RETRY:-60}
# R138: one step, its wait for the AT lock included; R135c: the walk ends 3 min 30 s after its start
US_STEP=${LW_USSD_STEP:-25}
US_CAP=${LW_USSD_CAP:-210}
# R136a: the hold of the link repair; R136: the mode is back within this long after the last step
US_HOLD=${LW_USSD_HOLD:-420}
US_RETURN=${LW_USSD_RETURN:-60}
# R136b, R136a: how long the walk waits for a running action of the link repair and the rest (us_busy_parts)
US_WAIT=${LW_USSD_WAIT:-120}
# R12b: one short AT command, its wait for the lock included; the pause between two looks at the modem
US_AT=${LW_USSD_AT:-10}
US_GAP=${LW_USSD_GAP:-2}
# how long wwan gets to go down before the first step (D476)
US_DOWN=${LW_USSD_DOWN:-10}
# R135e: the longest a scan of the store holds the next step back
US_SCAN=${LW_USSD_SCAN:-60}
US_LADDER_LOCK=/tmp/wwan-recover.lock
# R136b: where the other actions leave their mark (a lock they hold, a marker); the same paths their own
# scripts use, each overridable like theirs
US_BANDS_LOCK=${LW_BANDS_LOCK:-/tmp/lw-bands.lock}
US_MODEM_LOCK=/tmp/lw-modem-mode.lock
US_APN_LOCK=/tmp/lw-apn.lock
US_WIFI_LOCK=/var/run/lw-wifi-backup/lifecycle.lock

us_now() { cut -d. -f1 "$US_CLOCK"; }

# us_term: the worker is stopped (the service's stop or start, rs_ukill): the step in flight goes with it,
# as the AT lock it holds would stay until its own limit. The record of the walk and the hold stay: the
# recovery of a walk cut short (R136d) and the deadline of the hold take it from there.
us_term() {
    if [ -n "${US_PID:-}" ]; then
        kill -TERM "-$US_PID" 2>/dev/null || :
        kill -TERM "$US_PID" 2>/dev/null || :
    fi
    exit 143
}

# us_state KEY=VALUE...: the state file, whole; read by the recovery of a cut-short walk.
us_state() {
    for _usk in "$@"; do
        US_S=$(printf '%s\n' "$US_S" | grep -v "^${_usk%%=*}=" || :)
        US_S="$US_S
$_usk"
    done
    printf '%s\n' "$US_S" | sed '/^$/d' | lw_write_atomic "$US_W/state" || :
}

# us_at COMMAND [LIMIT]: one AT command under the lock on its own (R138, R12b).
us_at() {
    lw_at "${2:-$US_AT}" "$1" 7>&- 8>&- 9>&-
}

# us_left DEADLINE: the AT limit that fits before DEADLINE, at least 1 s.
us_left() {
    _usl=$(($1 - $(us_now)))
    [ "$_usl" -ge 1 ] || _usl=1
    [ "$_usl" -le "$US_AT" ] || _usl=$US_AT
    echo "$_usl"
}

# us_wwan_json: what netifd says about wwan, in $US_WJ; fails when it cannot be read.
us_wwan_json() {
    US_WJ=$(timeout 5 ifstatus wwan 2>&1) || return 1
}

# us_wwan_live: up, down or unknown for the interface wwan as it is now: up, or a setup under way.
us_wwan_live() {
    if ! us_wwan_json; then
        case $US_WJ in *'not found'*) echo down ;; *) echo unknown ;; esac
        return 0
    fi
    if [ "$(printf '%s\n' "$US_WJ" | jsonfilter -e '@.up' 2>/dev/null)" = true ] ||
        [ "$(printf '%s\n' "$US_WJ" | jsonfilter -e '@.pending' 2>/dev/null)" = true ]; then
        echo up
    else
        echo down
    fi
}

# us_wwan: up, down or unknown for the walk's return (R136a, R136c): an interface that is up, being set
# up, or that netifd will set up again (autostart on, as between two retries of a setup that fails) is up,
# and the walk brings it back with ifup; one netifd does not know is down.
us_wwan() {
    _usw=$(us_wwan_live)
    if [ "$_usw" = down ] && us_wwan_json &&
        [ "$(printf '%s\n' "$US_WJ" | jsonfilter -e '@.autostart' 2>/dev/null)" = true ]; then
        _usw=up
    fi
    echo "$_usw"
}

# us_wwan_down: wwan is down before the first step (D476). ifdown always runs, also when the interface
# reads down: it is what stops netifd's retries of a setup that fails (the autostart), and each setup
# would set the network mode (R10, R136a). The hold is written and the ladder's lock was free, but the
# watcher and watchcat have no lock, so a pass that began before the hold may still bring the interface
# up: another ifdown each second until it is down or US_DOWN s are over.
us_wwan_down() {
    _usd0=$(us_now)
    while :; do
        ifdown wwan 7>&- 8>&- 9>&- >/dev/null 2>&1 || :
        [ "$(us_wwan_live)" = down ] && return 0
        [ $(($(us_now) - _usd0)) -lt "$US_DOWN" ] || return 1
        sleep 1
    done
}

# us_ladder_busy: a cycle of wwan-recover runs (its lock names a live wwan-recover). The ladder reads
# the hold only after it took its lock, so once the hold is written and this lock is free no cycle
# can act during the walk (D476).
us_ladder_busy() {
    _usll=$(readlink "$US_LADDER_LOCK" 2>/dev/null) || return 1
    _uslp=${_usll%%:*}
    case $_uslp in '' | *[!0-9]*) return 1 ;; esac
    tr '\0' ' ' <"/proc/$_uslp/cmdline" 2>/dev/null | grep -q wwan-recover
}

# us_lock_held FILE: a process holds the flock of FILE. A file nobody holds, or none, is no action. The
# check takes the lock for the length of `true` and gives it back; fds 7 to 9 are not passed on.
us_lock_held() {
    [ -e "$1" ] || return 1
    ! flock -n "$1" true 7>&- 8>&- 9>&-
}

# us_restart_busy: a restart of wwan by watchcat, the session watcher or Auto-APN is under way (R136b):
# the start it begins publishes the negotiation mark (R14f, R14i), and the watcher's bounded reconnect
# its reservation (R49j). Both are read as their writers' readers read them, bounds included.
us_restart_busy() {
    lw_negotiation_deadline "$LW_FAMILY_DIR/negotiating" "$(lw_uptime)" >/dev/null || lw_v4_reserved
}

# us_busy_parts (R136b): a part of the link repair or of the modem's set-up runs. Each line is one of
# the actions of the rule, read from what its script already leaves, with no job of its own:
#   the recovery ladder's cycle, which includes its restart and its LTE probe (R22b, R23): its lock
#   a restart of the link by watchcat, the watcher or the ladder's ifup: the mark of the start (above)
#   a band change of LTE quality (and the bands part of the start routine): the bands lock (R96)
#   a switch to backup Wi-Fi (R131a): the lifecycle lock of lw-wifi-backup
#   the start routine of R11 at this start: the run lock of the init script lw-modem-mode
#   a running Auto-APN worker (R13b): its run lock
us_busy_parts() {
    us_ladder_busy || us_restart_busy || us_lock_held "$US_BANDS_LOCK" || us_lock_held "$US_WIFI_LOCK" ||
        us_lock_held "$US_MODEM_LOCK" || us_lock_held "$US_APN_LOCK"
}

# us_wait_idle (R136b, D476): up to US_WAIT s for what runs to end; fails when it does not.
us_wait_idle() {
    _usi0=$(us_now)
    while us_busy_parts; do
        [ $(($(us_now) - _usi0)) -lt "$US_WAIT" ] || return 1
        sleep "$US_GAP"
    done
    return 0
}

# us_yield (R135e): the scan of the store has its turn at the lock: the next step does not start while
# the service's flag stands, so the scan is not starved (flock is not first come first served) and
# its read and its busy reply are one hold of the lock. The flag holds the service's pid: one that is
# gone, or one that stands longer than US_SCAN s, holds nothing back.
us_yield() {
    [ -f "$US_RUN/scan" ] || return 0
    _usy=0
    while [ -f "$US_RUN/scan" ] && [ "$_usy" -lt "$US_SCAN" ]; do
        _usyp=''
        read -r _usyp <"$US_RUN/scan" 2>/dev/null || :
        case $_usyp in '' | *[!0-9]*) ;; *) [ -d "/proc/$_usyp" ] || return 0 ;; esac
        sleep 1
        _usy=$((_usy + 1))
    done
    return 0
}

# us_parse FILE: the answer of the tool's ussd verb with -D -R -r (upstream 6d84013, sms_main.c, case
# "ussd"): US_M, US_DCS and the payload in $US_W/payload, or US_ERR. The tool prints, with -D, "debug: " and each
# line it reads from the modem after the first "+CUSD:" line (each ends CR LF and the tool adds one
# more line feed), and, with -r, the payload once more; a "+CME ERROR: <text>" it prints on stderr as
# "error: <text>" and still exits 0; with no answer in time it prints "No response from modem." and
# exits 2. A "+CUSD: 4" or "+CUSD: 5" has no text, which the tool takes for an unfinished line, so it
# waits for its own time to run out: the m is the debug line, the exit is 2.
us_parse() {
    US_M='' US_DCS='' US_ERR=''
    rm -f "$US_W/payload"
    LC_ALL=C awk -v out="$US_W/payload" '
{ sub(/\r$/, "") }
done { next }
skip { skip = 0; if ($0 == "") next }
substr($0, 1, 7) == "debug: " {
    c = substr($0, 8); skip = 1
    # a new "+CUSD:" line starts the answer again, as the tool does (sms_main.c 758-762)
    if (substr(c, 1, 6) == "+CUSD:") { started = 1; acc = "" } else if (!started) next
    acc = (acc == "") ? c : acc "\n" c
    p = index(acc, "\"")
    if (p == 0) {
        if (match(acc, /^\+CUSD: *[0-9]+ *$/)) { h = acc; sub(/^\+CUSD: */, "", h); sub(/ *$/, "", h); hm = h }
        next
    }
    h = substr(acc, 1, p - 1)
    if (!match(h, /^\+CUSD: *[0-9]+ *, *$/)) { bad = 1; done = 1; next }
    sub(/^\+CUSD: */, "", h); sub(/ *,.*$/, "", h)
    rest = substr(acc, p + 1); q = index(rest, "\"")
    if (q == 0) next
    tail = substr(rest, q + 1)
    if (match(tail, /^ *, *[0-9]+/)) {
        d = substr(tail, RSTART, RLENGTH); sub(/^ *, */, "", d)
        m = h; dcs = d; payload = substr(rest, 1, q - 1); got = 1; done = 1
    } else if (tail != "" && tail !~ /^ *,? *$/) { bad = 1; done = 1 }
    next
}
/^error: / { e = substr($0, 8); sub(/ +$/, "", e); if (e != "") err = e; next }
/^No response from modem/ { silent = 1; next }
END {
    if (got) { printf "%s", payload > out; close(out); print "m=" m; print "dcs=" dcs }
    else if (hm != "") print "m=" hm
    else if (err != "") print "err=" err
    else if (bad) print "err=unreadable answer"
    else if (silent) print "err=no answer in time"
    else print "err=unreadable answer"
}' "$1" >"$US_W/parsed"
    while IFS='=' read -r _usk _usv; do
        case $_usk in m) US_M=$_usv ;; dcs) US_DCS=$_usv ;; err) US_ERR=$_usv ;; esac
    done <"$US_W/parsed"
}

# us_decode DCS FILE: the payload of a "+CUSD" as UTF-8 text on stdout (R138). The coding comes from
# the data coding scheme of USSD (3GPP TS 23.038, section 5, as R138 says): the GSM 7-bit alphabet, 8-bit data or UCS2.
# Under AT+CSCS="GSM" the modem gives the first one as one byte for each septet, the escape 0x1B
# before a character of the extension table, and the other two as hex (3GPP TS 27.007, section
# 7.15); how this modem really answers is not verified (Unverified in the spec), so the tables are
# here and nowhere else. A byte of 0x80 or more in a GSM text goes through as it is (UTF-8), hex
# that is not hex is read as a GSM text, so a modem that answers differently loses the accents, not
# the menu.
us_decode() {
    LC_ALL=C awk -v dcs="$1" '
function utf8(c) {
    if (c < 128) return sprintf("%c", c)
    if (c < 2048) return sprintf("%c%c", 192 + int(c / 64), 128 + c % 64)
    if (c < 65536) return sprintf("%c%c%c", 224 + int(c / 4096), 128 + int(c / 64) % 64, 128 + c % 64)
    return sprintf("%c%c%c%c", 240 + int(c / 262144), 128 + int(c / 4096) % 64, 128 + int(c / 64) % 64, 128 + c % 64)
}
function hexval(h,   i, v, n) {
    n = length(h); v = 0
    for (i = 1; i <= n; i++) v = v * 16 + index("0123" "456789abcdef", tolower(substr(h, i, 1))) - 1
    return v
}
function coding(d,   c) {
    # group 0000 of the CBS scheme is GSM 7-bit in every language (as the tool reads it, sms_main.c 806)
    if (d < 16) return "gsm"
    if (d == 17) return "ucs2"
    if (d >= 240) return (int(d / 4) % 2) ? "8bit" : "gsm"
    if (d == 15 || d == 16 || (d > 17 && d < 64) || (d > 127 && d < 144) || d > 159) return "gsm"
    c = int(d / 4) % 4
    return (c == 1) ? "8bit" : (c == 2) ? "ucs2" : "gsm"
}
BEGIN {
    for (i = 1; i < 256; i++) ord[sprintf("%c", i)] = i
    # 3GPP TS 23.038, section 6.2.1: the characters that are not those of ASCII (in UTF-8)
    g[0] = "@"; g[1] = "£"; g[2] = "$"; g[3] = "¥"; g[4] = "è"; g[5] = "é"; g[6] = "ù"; g[7] = "ì"
    g[8] = "ò"; g[9] = "Ç"; g[11] = "Ø"; g[12] = "ø"; g[13] = "\r"; g[14] = "Å"; g[15] = "å"
    g[16] = "Δ"; g[17] = "_"; g[18] = "Φ"; g[19] = "Γ"; g[20] = "Λ"; g[21] = "Ω"; g[22] = "Π"
    g[23] = "Ψ"; g[24] = "Σ"; g[25] = "Θ"; g[26] = "Ξ"; g[28] = "Æ"; g[29] = "æ"; g[30] = "ß"
    g[31] = "É"; g[36] = "¤"; g[64] = "¡"; g[91] = "Ä"; g[92] = "Ö"; g[93] = "Ñ"; g[94] = "Ü"
    g[95] = "§"; g[96] = "¿"; g[123] = "ä"; g[124] = "ö"; g[125] = "ñ"; g[126] = "ü"; g[127] = "à"
    # the extension table, after the escape
    x[10] = "\n"; x[20] = "^"; x[40] = "{"; x[41] = "}"; x[47] = "\\"; x[60] = "["; x[61] = "~"
    x[62] = "]"; x[64] = "|"; x[101] = "€"
}
{ buf = (NR == 1) ? $0 : buf "\n" $0 }
END {
    cod = coding(dcs + 0); out = ""; n = length(buf)
    if ((cod == "ucs2" || cod == "8bit") && n > 0 && buf ~ /^[0-9A-Fa-f]+$/ && n % 2 == 0 &&
        (cod == "8bit" || n % 4 == 0)) {
        if (cod == "8bit") {
            for (i = 1; i <= n; i += 2) out = out sprintf("%c", hexval(substr(buf, i, 2)))
        } else {
            for (i = 1; i <= n; i += 4) {
                u = hexval(substr(buf, i, 4))
                if (u >= 55296 && u <= 56319 && i + 4 <= n) {
                    l = hexval(substr(buf, i + 4, 4))
                    if (l >= 56320 && l <= 57343) { u = 65536 + (u - 55296) * 1024 + (l - 56320); i += 4 }
                }
                out = out utf8(u)
            }
        }
        printf "%s", out
        exit
    }
    esc = 0
    for (i = 1; i <= n; i++) {
        ch = substr(buf, i, 1); c = ord[ch] + 0
        if (esc) { esc = 0; out = out ((c in x) ? x[c] : (c in g) ? g[c] : ch); continue }
        if (c == 27) { esc = 1; continue }
        if (c >= 128) { out = out ch; continue }
        out = out ((c in g) ? g[c] : ch)
    }
    printf "%s", out
}' "$2"
}

# us_norm: the screen on stdin with runs of spaces and TABs as one space (R135f).
us_norm() {
    tr -s ' \t' '  '
}

# us_err_words TEXT: the error of the tool as plain lower case words.
us_err_words() {
    # the router's busybox tr has no character classes; the A-Z range is the ASCII one here
    # shellcheck disable=SC2018,SC2019
    printf '%s' "$1" | tr -cd ' -~' | tr 'A-Z' 'a-z' | cut -c1-60
}

# us_step CODE (R138): one step, the CUSD command with the code and the coding 15, through the tool
# (-R raw input, -D to see the "+CUSD" line with its <m> and <dcs>, -r so it decodes nothing), under the lock within US_STEP s,
# the wait for the lock included. Its own time is a second shorter than ours, so it ends first and
# flushes what it read (its output is cut by a kill). After the call the screen is in $US_W/screen,
# US_M and US_ERR say what came.
us_step() {
    _uss=$((US_STEP - 1))
    [ "$_uss" -ge 1 ] || _uss=1
    _usrc=0
    # in the background and waited for, so a stop of the service (TERM, us_term) ends the step in flight
    # at once and not at its own limit, with the AT lock it holds
    timeout "$US_STEP" flock "$LW_AT_LOCK" sms_tool -d "$LW_AT_PORT" -t "$_uss" -D -R -r ussd "$1" \
        </dev/null >"$US_W/raw" 2>&1 7>&- 8>&- 9>&- &
    US_PID=$!
    wait "$US_PID" || _usrc=$?
    US_PID=''
    rm -f "$US_W/screen"
    US_M='' US_DCS='' US_ERR=''
    if [ "$_usrc" = 124 ]; then
        US_ERR='no answer in time'
        return 0
    fi
    us_parse "$US_W/raw"
    if [ -n "$US_M" ] && [ -f "$US_W/payload" ]; then
        us_decode "$US_DCS" "$US_W/payload" >"$US_W/screen"
    fi
    # R135c: an answer that ends or keeps a session but holds no text is no screen in its time (the tool
    # waited its whole time for the closing quote); a session it kept open is still ended by the walk
    case $US_M in
        0 | 1 | 2)
            [ -s "$US_W/screen" ] || { US_ERR='no answer in time'; [ "$US_M" != 1 ] || US_OPEN=1; }
            ;;
    esac
    [ -n "$US_ERR" ] || [ -n "$US_M" ] || US_ERR='no answer in time'
    US_ERR=$(us_err_words "$US_ERR")
    return 0
}

# us_res KIND [STEP [ERR]]: what the walk came to; us_publish leaves it for the service.
us_res() {
    US_RK=$1 US_RS=${2:-} US_RE=${3:-}
}

# us_publish: the result for the service, whole, then the reply marker, so a reply is never read half
# written. It goes before the mode is back (R135).
us_publish() {
    {
        echo "kind=$US_RK"
        [ -z "$US_RS" ] || echo "step=$US_RS"
        [ -z "$US_RE" ] || echo "err=$US_RE"
        [ "$US_RK" != ok ] || echo "menu=$US_MENU"
    } | lw_write_atomic "$US_W/out"
    : >"$US_W/reply"
}

# us_path_keep N: the path to keep is the first N steps and their screens.
us_path_keep() {
    rm -rf "$US_W/path"
    mkdir -p "$US_W/path"
    head -n "$1" "$US_W/steps" >"$US_W/path/steps"
    _usp=1
    while [ "$_usp" -le "$1" ]; do
        [ ! -f "$US_W/s$_usp" ] || cp "$US_W/s$_usp" "$US_W/path/s$_usp"
        _usp=$((_usp + 1))
    done
}

# us_walk (R135 to R135h, R138): the steps, in one session. Sets the result with us_res, the path to
# keep in $US_W/path, and US_OPEN when a session may be open.
us_walk() {
    US_OPEN=0 US_MENU=0
    _usn=$(grep -c '' "$US_W/steps")
    _usi=1
    while [ "$_usi" -le "$_usn" ]; do
        us_state "step=$_usi"
        _usc=$(sed -n "${_usi}p" "$US_W/steps")
        while :; do
            # R135e first, then the cap: a wait for the scan cannot carry a step past R135c or the hold
            us_yield
            if [ $(($(us_now) - US_T0)) -ge "$US_CAP" ]; then
                # R135c: a step then running ends within its own time, no later one starts
                us_res stopped "$_usi" 'no answer in time'
                return 0
            fi
            us_step "$_usc"
            # R138: the first step is refused for a while after the switch
            if [ "$_usi" = 1 ] && [ "$US_ERR" = 'retry operation' ] &&
                [ $(($(us_now) - US_SW)) -lt "$US_RETRY" ]; then
                sleep "$US_GAP"
                continue
            fi
            break
        done
        if [ -n "$US_ERR" ]; then
            us_res stopped "$_usi" "$US_ERR"
            return 0
        fi
        case $US_M in
            1) US_OPEN=1 ;;
            0 | 2) US_OPEN=0 ;;
            4) us_res stopped "$_usi" 'the network does not support it'; return 0 ;;
            5) us_res stopped "$_usi" 'the network did not answer'; return 0 ;;
            *) us_res stopped "$_usi" 'the network gave an answer the router cannot use'; return 0 ;;
        esac
        # the walk's own copy of this screen: the next walk is compared with it
        if [ -f "$US_W/screen" ]; then cp "$US_W/screen" "$US_W/s$_usi"; else : >"$US_W/s$_usi"; fi
        if [ "$_usi" -lt "$_usn" ]; then
            if [ "$US_M" != 1 ]; then
                # R135c: a step before the last got an ended session
                us_res stopped "$_usi"
                return 0
            fi
            if [ -f "$US_W/old/s$_usi" ] &&
                [ "$(us_norm <"$US_W/s$_usi")" != "$(us_norm <"$US_W/old/s$_usi")" ]; then
                # R135f: the menu is not the one the stored path was made on; this screen is kept
                us_path_keep "$_usi"
                us_res changed "$_usi"
                return 0
            fi
        fi
        _usi=$((_usi + 1))
    done
    if [ "$US_M" = 1 ]; then
        US_MENU=1
        us_path_keep "$_usn"
    else
        rm -rf "$US_W/path"
    fi
    us_res ok
}

# us_mode_before: the mode of the modem before the walk, 6 (LTE-only) or 0 (automatic). Read as it
# is; when the modem gives another one (left by a walk cut short) or none, the mode the router intends
# (lw-fallback, R22).
us_mode_before() {
    _usm=$(us_at 'AT+ZSNT?' | sed -n 's/^+ZSNT: *\([0-9]*\),.*/\1/p' | head -n 1)
    case $_usm in
        6 | 0) US_MODE=$_usm ;;
        *) if [ "$(/usr/sbin/lw-fallback mode 2>/dev/null)" = edge ]; then US_MODE=0; else US_MODE=6; fi ;;
    esac
}

# us_session_end: the network kept the session open, so the router ends it (R135b).
us_session_end() {
    [ "$US_OPEN" != 1 ] || us_at 'AT+CUSD=2' 5 >/dev/null || :
    US_OPEN=0
}

# us_start_state LIMIT: the modem to its start state (R11) as at a start, for a return that did not hold
# after a walk from LTE-only (R136). The check of the init script, without its settling time and with its
# retries close together, and cut after LIMIT s: the hold of 7 min is the walk's bound (R136a), so what
# the walk starts after its return failed ends with it. The AT limit and the wait for the bands lock
# are cut to what is left, so no command of it is in flight at the end. With less than 5 s left it is
# not started.
us_start_state() {
    [ "$1" -ge 5 ] || return 1
    LW_MODEM_SETTLE=0 LW_MODEM_RETRY=$US_GAP LW_MODEM_AT_LIMIT=$US_AT LW_MODEM_BANDS_WAIT=$1 \
        timeout "$1" sh -c '. /etc/init.d/lw-modem-mode; lwmm_check' 7>&- 8>&- 9>&- >/dev/null 2>&1
}

# us_wwan_up: wwan up again when it was up or being set up before the walk (R136a, R136c), but not while
# data is off (R148b): the flag is read here, at the end of the walk, on every path that brings wwan up
# (the return, a return that did not hold, a walk that stopped before it moved the mode, the recovery of a
# cut-short walk), so a walk that began on a wwan netifd read as up, or with the autostart of a setup that
# fails, still leaves it down. `data on` and `data off` do not come during a walk (R135e): the state the
# walk reads here is the one it began with.
us_wwan_up() {
    [ "$US_WWAN" = up ] || return 0
    ! lw_data_off || return 0
    ifup wwan 7>&- 8>&- 9>&- >/dev/null 2>&1 || :
}

# us_back DEADLINE (R136): the character set and the mode back: the mode is written until a read gives
# it, until DEADLINE. Sets _usok to 1 when the read gave it.
us_back() {
    if [ -n "$US_CS" ]; then us_at "AT+CSCS=\"$US_CS\"" "$(us_left "$1")" >/dev/null || :; fi
    _usok=0
    while :; do
        us_at "AT+ZSNT=$US_MODE,0,0" "$(us_left "$1")" >/dev/null || :
        _usz=$(us_at 'AT+ZSNT?' "$(us_left "$1")" | sed -n 's/^+ZSNT: *//p' | head -n 1 | tr -d ' ')
        if [ "$_usz" = "$US_MODE,0,0" ]; then _usok=1; break; fi
        [ "$(us_now)" -lt "$1" ] || break
        sleep "$US_GAP"
    done
}

# us_not_restored LIMIT: a return that did not hold (R136): the syslog entry, then the start state (R11)
# after a walk from LTE-only, or the automatic mode again (R22) after one from the automatic mode, both
# within LIMIT s from now, and wwan up again if it was.
us_not_restored() {
    lw_log "$US_TAG" 'modem mode not restored after USSD'
    if [ "$US_MODE" = 6 ]; then
        us_start_state "$1" || :
    else
        us_at 'AT+ZSNT=0,0,0' "$(us_left $(($(us_now) + $1)))" >/dev/null || :
    fi
    us_wwan_up
}

# us_return LAST (R136): the mode back (us_back), wwan up again if it was, the hold ends. LAST is the
# uptime of the end of the last step: the mode is written for US_RETURN s from then. Leaves w/done. A
# return that did not hold gives the syslog entry, then the start state (R11) after a walk from
# LTE-only, or the automatic mode again (R22) after one from the automatic mode, both within the hold
# (R136a: its 7 min are the bound); the hold is left to run out then, with no tail (R136d).
us_return() {
    _usdl=$(($1 + US_RETURN))
    # R136a: the hold is the bound, 7 min from the walk's start; the mode is written until it is read back
    # or this runs out, so the hold ends in time in the worst case (wait, cap, last step, session end, return)
    _usend=$((US_H0 + US_HOLD - 1))
    [ "$_usdl" -le "$_usend" ] || _usdl=$_usend
    us_state phase=return
    us_back "$_usdl"
    if [ "$_usok" = 1 ]; then
        us_wwan_up
        # R136d: only a walk that gave the mode back within its hold leaves the tail of R136f
        ! lw_ussd_hold || lw_ussd_hold_clear || :
        echo ok | lw_write_atomic "$US_W/done"
        return 0
    fi
    us_not_restored $((_usend - $(us_now)))
    echo not-restored | lw_write_atomic "$US_W/done"
}

# us_sget KEY: a value of the state file.
us_sget() {
    sed -n "s/^$1=//p" "$US_W/state" 2>/dev/null | head -n 1
}

# us_recover (R136d): the walk in $US_W was cut short, its worker is gone without w/done (killed, crashed,
# the service stopped, or the service found it at its start): the modem is given what the worker's state
# file says it took. Run by the service (lw-ussd recover), which has ended the worker and everything it
# started but a step in flight (up to US_STEP s, holding the AT lock: the commands below wait for it). What
# is undone depends on the phase the state file names:
#   hold, wait: nothing moved yet but the hold
#   down: wwan may be down (ifdown), the mode was not touched
#   switch, walk, return: the character set and the mode (and the session, in the walk), then wwan
# The mode is written for US_RETURN s from now, the start state of the fallback has as long again. The
# hold is not touched: it ends at its deadline with no tail (R136d), the repair acts again then. Exit 0
# when the mode is back (or was never moved), 1 when it is not.
us_recover() {
    [ -f "$US_W/state" ] || return 0
    US_WWAN=$(us_sget wwan)
    _usph=$(us_sget phase)
    case $_usph in
        hold | wait) return 0 ;;
        down) us_wwan_up; return 0 ;;
    esac
    US_MODE=$(us_sget mode) US_CS=$(us_sget charset)
    case $US_MODE in 6 | 0) ;; *) us_mode_before ;; esac
    # the session the walk may have left open is ended: a step in flight holds the AT lock up to US_STEP s,
    # so a harmless read waits for it first (the end of the session has a short limit of its own)
    if [ "$_usph" = walk ]; then
        us_at 'AT+CSCS?' "$US_STEP" >/dev/null || :
        US_OPEN=1
        us_session_end
    fi
    us_back $(($(us_now) + US_RETURN))
    if [ "$_usok" = 1 ]; then
        us_wwan_up
        return 0
    fi
    us_not_restored "$US_RETURN"
    return 1
}

# us_unchanged: the walk ends before it changed the mode (what US_RK says is the result): wwan up again
# if it was, and the hold gone with no tail, as the repair never stood still for a mode that moved.
us_unchanged() {
    us_publish
    us_wwan_up
    rm -f "$LW_USSD_HOLD_FILE"
    echo ok | lw_write_atomic "$US_W/done"
}

# us_main: the worker (R135 to R138). The service started it with the request in $US_W.
us_main() {
    [ -s "$US_W/steps" ] || return 1
    rm -f "$US_W/out" "$US_W/reply" "$US_W/done" "$US_W/screen" "$US_W"/s[0-9]*
    rm -rf "$US_W/path"
    US_S=''
    US_MODE=6 US_CS='' US_WWAN=unknown US_OPEN=0 US_MENU=0 US_H0=0 US_PID=''
    # wpid: the service ends what is left of this worker before it recovers the walk (R136d)
    us_state wpid=$$ phase=hold
    # R136a, D476: the hold first, then the wait for a cycle of the ladder that began before it
    if ! lw_ussd_hold_set "$US_HOLD"; then
        us_res stopped 1 'the router could not hold its link repair'
        us_unchanged
        return 0
    fi
    US_H0=$(us_now)
    us_state phase=wait
    if ! us_wait_idle; then
        us_res busy
        us_unchanged
        return 0
    fi
    # R135c: the walk counts from here, after the wait (R136b)
    US_T0=$(us_now)
    us_state t0="$US_T0" phase=down
    US_WWAN=$(us_wwan)
    us_state wwan="$US_WWAN"
    if ! us_wwan_down; then
        us_res stopped 1 'the internet link would not stop'
        us_unchanged
        return 0
    fi
    us_mode_before
    US_CS=$(us_at 'AT+CSCS?' | sed -n 's/^+CSCS: *"\([^"]*\)".*/\1/p' | head -n 1)
    us_state mode="$US_MODE" charset="$US_CS" phase=switch
    us_at 'AT+CSCS="GSM"' >/dev/null || :
    # R136: 2G only, from either mode, wwan down
    US_SW=$(us_now)
    us_state switched=1
    if ! us_at 'AT+ZSNT=1,0,0' >/dev/null; then
        us_res stopped 1 'the modem did not answer'
        us_publish
        us_return "$(us_now)"
        return 0
    fi
    # R136e: GSM or EDGE within US_SETTLE s of the switch, else the first step fails
    _usg=0
    while :; do
        case $(us_at 'AT+ZPAS?') in *'"GSM"'* | *'"EDGE"'*) _usg=1; break ;; esac
        [ $(($(us_now) - US_SW)) -lt "$US_SETTLE" ] && [ $(($(us_now) - US_T0)) -lt "$US_CAP" ] || break
        sleep "$US_GAP"
    done
    if [ "$_usg" = 0 ]; then
        us_res stopped 1 'no 2G network'
        us_publish
        us_return "$(us_now)"
        return 0
    fi
    us_state phase=walk
    us_walk
    # R136: the 60 s of the return count from the end of the last step, not of the session's end
    _usl=$(us_now)
    us_session_end
    # the reply goes before the mode is back (R135); the last step has ended
    us_publish
    us_return "$_usl"
}

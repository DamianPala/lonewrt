# Helpers of the presence tests (SPEC R78 to R85d), sourced after tests/lib.sh inside the rootfs sandbox.
# All MACs and names are made up. Time is a slot (5 minutes) counted from PR_D0, Monday 2026-03-02
# 00:00 in the zone below (the zone changes its clock only on 2026-03-29, after every scenario).
# shellcheck shell=sh

PR_TZ='CET-1CEST,M3.5.0,M10.5.0/3'
PR_D0=5908020
PR_E0=1772406000
export LW_PRESENCE_TZ=$PR_TZ
export LW_PRESENCE_NOW_FILE="$T/pr/now"
export LW_PRESENCE_SRC_LIMIT=3
# a pass makes the cache in the foreground, so a test sees it (lifecycle.sh also runs the detached way)
export LW_PRESENCE_CACHE_FG=1

# the made-up devices
TV=001122000001        # home device: factory address, there from the first sample
HUB=001122000002       # second home device, a speaker
GA=a2aaaa000001        # a guest's phone with a random (locally administered) address
GB=a6bbbb000002        # a second guest phone, random
GC=aacccc000003        # a third
GL=00cc00000001        # a guest's laptop with a factory address (a guest by default)
CLEAN=a2dddd000004     # the cleaner's phone

# pr_setup [presence]: the image's files, the stubs' data, the uci fixture, the clock
pr_setup() {
    lw_setup
    rm -rf /tmp/lw-presence /etc/lw-presence /etc/lw-notify "$T/pr"
    rm -f /tmp/dhcp.leases /etc/lw-presence.deleting
    mkdir -p "$T/pr/ap" "$T/pr/sys/br-lan/brif/lan" /var/state
    : >/var/state/dnsmasqsec
    echo 3 >"$T/pr/sys/br-lan/brif/lan/port_no"
    export LW_PRESENCE_SYS="$T/pr/sys"
    : >/etc/config/lw_state
    uci set lw_state.settings=settings
    uci set "lw_state.settings.presence=${1:-1}"
    uci set lw_state.settings.alert_arrived=0
    uci set lw_state.settings.alert_empty=0
    uci commit lw_state
    uci set lonewrt.notify.token=111111:made-up-token
    uci set lonewrt.notify.chat=-100123
    uci commit lonewrt
    mkdir -p /etc/crontabs
    : >/etc/crontabs/root
    pr_now $((PR_E0 + 60))
    if [ "${1:-1}" = 1 ]; then lw-presence start; fi
}

pr_now() { echo "$1" >"$T/pr/now"; }
# pr_s DAY HH MM: the slot of that moment of day DAY (0 = 2026-03-02)
pr_s() { echo $((PR_D0 + $1 * 288 + $2 * 12 + $3 / 5)); }
# pr_at DAY HH MM: the clock (the 5-min cron minute 1 of that slot) is set to it
pr_at() { pr_now $((($(pr_s "$1" "$2" "$3") * 300) + 60)); }
# pr_range FIRST LAST DEVICE...: one line per slot FIRST..LAST (inclusive) with the devices
# (MAC:p or MAC:a); no devices gives lines with only the slot
pr_range() {
    _a=$1
    _b=$2
    shift 2
    awk -v a="$_a" -v b="$_b" -v d="$*" 'BEGIN { for (s = a; s <= b; s++) print s (d == "" ? "" : " " d) }'
}
pr_feed() { lw-presence _feed; }
# pr_plan: stdin is a plan, stdout the samples of it. Lines (DAY counts from 0 = 2026-03-02, times HH:MM):
#   up   D HH:MM D HH:MM          the router samples in that span (end excluded); no line, no sample
#   on   MAC[:a] D HH:MM D HH:MM  the device is there (and active with :a) in that span
# A line may repeat for other spans. Lines starting with # are comments.
pr_plan() {
    awk -v d0="$PR_D0" '
        function sl(d, t,   p) { split(t, p, ":"); return d0 + d * 288 + p[1] * 12 + p[2] / 5 }
        /^#/ || NF == 0 { next }
        $1 == "up" { for (s = sl($2, $3); s < sl($4, $5); s++) up[s] = 1; next }
        $1 == "on" {
            split($2, m, ":")
            for (s = sl($3, $4); s < sl($5, $6); s++) {
                if (!((s, m[1]) in seen)) { n[s]++; dv[s, n[s]] = m[1]; seen[s, m[1]] = 1 }
                if (m[2] == "a") act[s, m[1]] = 1
            }
            next
        }
        END {
            for (s in up) { if (min == "" || s + 0 < min) min = s + 0; if (s + 0 > max) max = s + 0 }
            for (s = min; s <= max; s++) {
                if (!(s in up)) continue
                line = s
                for (i = 1; i <= n[s]; i++) line = line " " dv[s, i] ":" (((s, dv[s, i]) in act) ? "a" : "p")
                print line
            }
        }'
}
# pr_load: the plan goes in and is written to flash (what the 6-hour write does), so the cache sees it;
# pr_load_ram leaves it in RAM, as the lines of the last hours are
pr_load() { pr_plan | pr_feed && lw-presence flush; }
pr_load_ram() { pr_plan | pr_feed; }
# pr_q VIEW ARGS...: a view of the history
pr_q() { lw-presence query "$@"; }

# pr_ap IFACE MAC[:bytes[:connected]]...: what the access point IFACE reports (bytes of rx+tx)
pr_ap() {
    _if=$1
    shift
    {
        echo '{"results":['
        _sep=
        for _d in "$@"; do
            _m=${_d%%:*}
            _r=${_d#*:}
            [ "$_r" != "$_d" ] || _r=1000
            _b=${_r%%:*}
            _c=${_r#*:}
            [ "$_c" != "$_r" ] || _c=3600
            _mac=$(echo "$_m" | sed 's/../&:/g; s/:$//')
            printf '%s{"mac":"%s","signal":-50,"connected_time":%s,"rx":{"bytes":%s,"packets":9},"tx":{"bytes":0,"packets":1}}\n' "$_sep" "$_mac" "$_c" "$_b"
            _sep=,
        done
        echo ']}'
    } >"$T/pr/ap/$_if.json"
}
# pr_expect_has TEXT PATTERN LABEL: a line of TEXT matches the pattern (grep -E)
pr_expect_has() {
    printf '%s\n' "$1" | grep -Eq -- "$2" || lw_fail "$3: no line matches $2, got:
$1"
}
pr_expect_no() {
    if printf '%s\n' "$1" | grep -Eq -- "$2"; then lw_fail "$3: a line matches $2, got:
$1"; fi
}

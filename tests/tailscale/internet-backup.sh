# R124b, R68b: while a backup network works, Tailscale's internet test counts the internet as working
# although the signal log (the ping through cellular, R28) says 100 % loss: a removed router is
# restarted on a request. With no backup network, or a status that names none, a line with no answer
# still does not restart. The pings of the signal log stay on cellular (R124a); only this test widens.
# shellcheck source=tests/tailscale/ts.inc
. /fw/tests/tailscale/ts.inc
ts_setup
LOG=/tmp/lw-signal.log
STATUS=/tmp/lw-link.status

ts_init() {
    mkdir -p /etc/init.d
    cp /fw/tests/tailscale/stubs/init-tailscale /etc/init.d/tailscale
}
ts_restarts() { if [ -f "$D/init-calls" ]; then grep -c '^restart$' "$D/init-calls" || :; else echo 0; fi; }
ts_line() {
    printf '2026-11-23_10:00:00 zsnt=6 net=LTE pb=B3 s1=? rsrp=-90dBm rsrq=-10dB sinr=12dB rssi=-60dBm pci=1 %s\n' \
        "$1" >"$LOG"
}
ts_removed() {
    ts_world
    ts_init
    ts_added $((BASE + 100 * 86400))
    ts_once
    : >"$D/offline"
    echo url >"$D/up-mode"
}
# shellcheck disable=SC2016  # the hook script expands $LW_TEST when it runs
ts_hook '[ -e /tmp/lw-tailscale/restart-at ] && [ ! -e /tmp/lw-tailscale/restart-done ] &&
    [ ! -e "$LW_TEST/ts/restart-hold" ] && /bin/sleep 1; exit 0'

# link STATUS_LINES...: the request of a removed router with no answer on cellular; "EXIT RESTARTS"
link() {
    ts_removed
    ts_line 'loss=100% rtt=? wg_age=?'
    rm -f "$STATUS"
    if [ $# -gt 0 ]; then
        {
            printf 'time=1900000000\nresult=offline\nnetwork=LTE\nradio=unknown\n'
            printf '%s\n' "$@"
        } >"$STATUS"
    fi
    rc=0
    lw-tailscale link >/dev/null 2>&1 || rc=$?
    echo "$rc $(ts_restarts)"
}

lw_expect_eq "$(link)" "2 0" "no backup network, no answer on cellular: no restart"
lw_expect_eq "$(link 'backup=' )" "2 0" "an empty name is no backup network"
lw_expect_eq "$(link 'backup=zz' )" "2 0" "a name that is no hex is no backup network"
lw_expect_eq "$(link 'backup=43616665' 'backup_since=1900000000')" "0 1" "a backup network in use counts as internet"
lw_expect_eq "$(link 'down_since=1900000000')" "2 0" "a down time alone is no backup network"
echo ok

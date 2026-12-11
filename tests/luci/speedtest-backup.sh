# R129, D425: while a backup network is in use the speed test is not refused. The program behind the LuCI
# section answers `state` as available and `start` runs the tool whatever the repair says (a failure, 2G,
# 3G, no first check of the boot: the refusals of R114a do not apply, the traffic goes through the backup
# network); the result carries the network the test went through, in hex, and no count of data used
# (`wwan0` was not the road); a test that started before the network was joined is the plain one; the
# bot's /speedtest answers the same way and a running test still comes first.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup 7.50
lw_net up down
wifi_set 1
passes 2

ACT=/usr/libexec/lw-speedtest-action
SIGLOG=/tmp/lw-signal.log
FAIL_STATE=/etc/wwan-recover.state
EDGE=/tmp/lw-edge

act() {
    RC=0
    OUT=$("$ACT" "$@" 2>"$T/act.err") || RC=$?
}
jv() { jsonfilter -s "$OUT" -e "$1" || :; }
state() { act state; lw_expect_eq "$RC" 0 "state: exit"; }
start() { act start; lw_expect_eq "$RC" 0 "start: exit"; }
bk_on() {
    printf 'time=%s\nresult=%s\nnetwork=%s\nradio=%s\n' "$(cat "$T/wall")" "${2:-offline}" "${1:-LTE}" "${3:-unknown}" \
        >/tmp/lw-link.status
    printf 'backup=43616665\nbackup_since=%s\ndown_since=%s\ndown_ntp=1\n' "$(cat "$T/wall")" "$(cat "$T/wall")" \
        >>/tmp/lw-link.status
}
workers() { pgrep -f 'lw-speedtest-action run|stubs/speedtest|sleep 3601|timeout --foreground' >/dev/null; }
lw_done() {
    _i=0
    while workers && [ "$_i" -lt 30 ]; do
        sleep 1
        _i=$((_i + 1))
    done
    ! workers || lw_fail "the worker did not end"
}
# runs: a start that is accepted, the tool runs, the result is there
runs() {
    calls_before=$(st_calls)
    start
    lw_expect_eq "$(jv '@.ok')|$(jv '@.code')" "true|started" "start over backup: $1"
    lw_done
    lw_expect_eq "$(st_calls)" $((calls_before + 1)) "the tool ran: $1"
    state
    lw_expect_eq "$(jv '@.result.status')" ok "a good result: $1"
}

echo '2026-11-07_11:20:00 zsnt=6 net=LTE loss=0%' >"$SIGLOG"
st_json 31.4 12.2 28 5
echo 100000000 >"$T/wwan0/rx"
echo 50000000 >"$T/wwan0/tx"

# in use, down on LTE: available and the result carries the network
bk_on
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')|$(jv '@.running')" "true||false" "state while a backup network is in use"
mkdir -p /etc/lw-data && printf 'off\n' >/etc/lw-data/off
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')" "true|" "R148f: data off by SMS does not refuse a test over backup Wi-Fi"
rm -f /etc/lw-data/off && rmdir /etc/lw-data
runs "the network is in use"
lw_expect_eq "$(jv '@.result.through_hex')" 43616665 "the network the test went through"
lw_expect_eq "$(jv '@.result.used_mb')" "" "no data used from wwan0"
lw_expect_eq "$(jv '@.result.download')|$(jv '@.result.upload')" "31|12" "the speeds"

# none of R114a's other refusals applies while it is in use
printf 'cycles=2\nreboots=0\nclass=hang\npassive=0\n' >"$FAIL_STATE"
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')" "true|" "a failure going on"
runs "a failure"
: >"$EDGE"
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')" "true|" "on 2G"
runs "2G"
bk_on EDGE online 3g
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')" "true|" "on 3G"
runs "3G"
# the one refusal that stays is the first check of the boot (no signal reading yet): R129 drops the
# refusals of 2G, 3G and a failure, not this one
rm -f "$SIGLOG" "$FAIL_STATE" "$EDGE"
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')" "false|no_signal" "before the first check of the boot"
echo '2026-11-07_11:20:00 zsnt=6 net=LTE loss=0%' >"$SIGLOG"

# the bot: no refusal, the network in the result, no bytes
echo '2026-11-07_11:20:00 zsnt=6 net=LTE loss=0%' >"$SIGLOG"
bk_on
passes 2
calls=$(st_calls)
st_run
lw_expect_eq "$(st_calls)" $((calls + 1)) "the bot ran the tool"
case $(last_text) in *'4G is down now'*) lw_fail "the bot refused: $(last_text)" ;; esac
case $(last_text) in *'Through backup Wi-Fi Cafe'*) ;; *) lw_fail "the bot's result lacks the network: $(last_text)" ;; esac
case $(last_text) in *'used'*) lw_fail "the bot counted bytes of wwan0: $(last_text)" ;; esac

# a running test still comes first
st_mode hang
rm -f /tmp/lw-notify/speedtest.result* /tmp/lw-notify/speedtest.msg*
start
lw_expect_eq "$(jv '@.code')" started "a test starts"
workers || lw_fail "no test runs"
state
lw_expect_eq "$(jv '@.reason')|$(jv '@.running')" "running|true" "a running test comes first"
act start
lw_expect_eq "$(jv '@.code')" running "a second start while one runs"
kill $(pgrep -f 'sleep 3601') 2>/dev/null || :
lw_done

# the network is left: the plain test again, with its bytes and no network
rm -f /tmp/lw-link.status /tmp/lw-notify/speedtest.pid /tmp/lw-notify/speedtest.by
st_mode ok
echo 100000000 >"$T/wwan0/rx"
echo 50000000 >"$T/wwan0/tx"
runs "after the network is left"
lw_expect_eq "$(jv '@.result.through_hex')" "" "no network on a plain test"
echo ok

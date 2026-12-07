# R129: the speed test measures cellular only. While a backup network is in use the program behind
# the LuCI section refuses in `state` and in `start` with the code `backup` (the page shows `The speed
# test measures 4G, and 4G is down now.`), right after a test that is running and before every other
# case of R114a (2G, 3G, a failure, no signal); the bot's /speedtest refuses the same way, also when
# LuCI's test is the one that runs it first. A refusal runs no tool and writes nothing to the chat.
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
refused() {
    calls_before=$(st_calls)
    start
    lw_expect_eq "$(jv '@.ok')|$(jv '@.code')" "false|$1" "start refused: $1"
    lw_expect_eq "$(st_calls)" "$calls_before" "a refused start ($1) ran the tool"
}
bk_on() {
    printf 'time=%s\nresult=%s\nnetwork=%s\nradio=%s\n' "$(cat "$T/wall")" "${2:-offline}" "${1:-LTE}" "${3:-unknown}" \
        >/tmp/lw-link.status
    printf 'backup=43616665\nbackup_since=%s\ndown_since=%s\ndown_ntp=1\n' "$(cat "$T/wall")" "$(cat "$T/wall")" \
        >>/tmp/lw-link.status
}
workers() { pgrep -f 'lw-speedtest-action run|stubs/speedtest|sleep 3601|timeout --foreground' >/dev/null; }

echo '2026-11-07_11:20:00 zsnt=6 net=LTE loss=0%' >"$SIGLOG"
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')" "true|" "a test may start without a backup network"

# in use: refused in the state and in the start
bk_on
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')|$(jv '@.running')" "false|backup|false" "state while a backup network is in use"
refused backup
# before every later case of R114a
printf 'cycles=2\nreboots=0\nclass=hang\npassive=0\n' >"$FAIL_STATE"
state
lw_expect_eq "$(jv '@.reason')" backup "before a failure"
refused backup
: >"$EDGE"
state
lw_expect_eq "$(jv '@.reason')" backup "before 2G"
refused backup
bk_on EDGE online 3g
state
lw_expect_eq "$(jv '@.reason')" backup "before 3G"
refused backup
rm -f "$SIGLOG" "$FAIL_STATE" "$EDGE"
state
lw_expect_eq "$(jv '@.reason')" backup "before the first check of the boot"
refused backup

# after a test that is running (R114a: right after it): the running test wins
echo '2026-11-07_11:20:00 zsnt=6 net=LTE loss=0%' >"$SIGLOG"
rm -f /tmp/lw-link.status
st_mode hang
start
lw_expect_eq "$(jv '@.code')" started "a test starts without a backup network"
workers || lw_fail "no test runs"
bk_on
state
lw_expect_eq "$(jv '@.reason')|$(jv '@.running')" "running|true" "a running test comes first"
refused running
passes 2
tg_push "$TG_CHAT" /speedtest
pass
lw_expect_eq "$(last_text)" "⏳ A speed test is already running, the result comes in a moment." \
    "the bot too: a running test comes first"
# the test ends; the refusal is then the backup one
kill $(pgrep -f 'sleep 3601') 2>/dev/null || :
i=0
while workers && [ "$i" -lt 30 ]; do
    sleep 1
    i=$((i + 1))
done
rm -f /tmp/lw-notify/speedtest.pid /tmp/lw-notify/speedtest.by /tmp/lw-notify/speedtest.result* \
    /tmp/lw-notify/speedtest.msg*
state
lw_expect_eq "$(jv '@.reason')" backup "after the test"

# the bot refuses the same way, behind a running test only
st_mode ok
# the message about the backup network (R127) goes first; the refusal is the one after it
passes 2
n=$(sent)
calls=$(st_calls)
tg_push "$TG_CHAT" /speedtest
pass
lw_expect_eq "$(sent)" $((n + 1)) "one answer"
lw_expect_eq "$(last_text | head -n 1)" "🟠 The speed test measures 4G, and 4G is down now." "the bot's refusal"
lw_expect_eq "$(st_calls)" "$calls" "the bot ran no tool"

# the network is left: the section works again
rm -f /tmp/lw-link.status
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')" "true|" "after the backup network is left"
echo ok

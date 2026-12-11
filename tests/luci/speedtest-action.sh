# The program behind the Speed test section of Status > Internet, /usr/libexec/lw-speedtest-action (SPEC
# R114 to R114b, R41 to R41d, R109c to R109e, D395): a start from LuCI answers at once and the test runs
# detached; one test at a time and one result shared with the bot (a start of either path while the other's
# test runs is refused, a result of either is seen by both, `Previous today` is the good test before it on
# the same day); a test started in LuCI posts nothing to the chat while /status shows it; every refusal of
# R114a in its own order and made by the program whatever the page showed; the names the tool gives stay
# literal; the detached run leaves no process after its limit and a worker that died leaves no block; the
# state call writes nothing. The tool, the counters and Telegram are stand-ins; every number is made up.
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
RUN=/tmp/lw-notify

act() {
    RC=0
    OUT=$("$ACT" "$@" 2>"$T/act.err") || RC=$?
    ERR=$(cat "$T/act.err")
}
jv() { jsonfilter -s "$OUT" -e "$1" || :; }
state() {
    act state
    lw_expect_eq "$RC" 0 "state: exit"
    lw_expect_eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 1 "state: one line"
    lw_expect_eq "$(jv '@.ok')$(jv '@.code')" truestate "state: ok and code"
}
start() { act start; lw_expect_eq "$RC" 0 "start: exit"; lw_expect_eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 1 "start: one line"; }
# refused CODE: the start answers with this code and runs no tool
refused() {
    calls_before=$(st_calls)
    start
    lw_expect_eq "$(jv '@.ok')|$(jv '@.code')" "false|$1" "start refused: $1"
    lw_expect_eq "$(st_calls)" "$calls_before" "a refused start ($1) ran the tool"
}
workers() { pgrep -f 'lw-speedtest-action run|stubs/speedtest|sleep 3601|timeout --foreground' >/dev/null; }
# lw_done: no worker of LuCI left, within 30 s
lw_done() {
    _i=0
    while workers && [ "$_i" -lt 30 ]; do
        sleep 1
        _i=$((_i + 1))
    done
    ! workers || { ps >&2; lw_fail "the worker did not end"; }
}
flash_state() {
    find /etc /root -type f -exec ls -li {} + | sort
    find /etc /root -type f -exec md5sum {} + | sort
}
snap() { find "$RUN" -type f -exec md5sum {} + 2>/dev/null | sort; }
# ask the bot (a message of its own, so it is counted by the caller)
status_text() {
    tg_push "$TG_CHAT" /status
    pass
    last_text
}

# ---- calls the page never makes
for a in '' bogus 'state x' 'start now'; do
    rc=0
    # shellcheck disable=SC2086
    "$ACT" $a >/dev/null 2>&1 || rc=$?
    lw_expect_eq "$rc" 2 "usage error for '$a'"
done

# ---- R114a: the cases, in their order, in the state and in the start
rm -f "$SIGLOG" "$FAIL_STATE" "$EDGE"
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')|$(jv '@.running')|$(jv '@.by')" "false|no_signal|false|" "no log line yet this boot"
lw_expect_eq "$(jv '@.result')" "" "no result in a boot with no test"
refused no_signal
echo '2026-11-07_11:20:00 zsnt=6 net=LTE loss=0%' >"$SIGLOG"
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')" "true|" "a test may start"
printf 'cycles=2\nreboots=0\nclass=hang\npassive=0\n' >"$FAIL_STATE"
state
lw_expect_eq "$(jv '@.reason')" failure "a failure"
refused failure
printf 'cycles=0\nreboots=0\nclass=none\npassive=0\n' >"$FAIL_STATE"
state
lw_expect_eq "$(jv '@.reason')" "" "a failure state with no cycle is no failure"
printf 'cycles=2\nreboots=0\nclass=hang\npassive=0\n' >"$FAIL_STATE"
: >"$EDGE"
state
lw_expect_eq "$(jv '@.reason')" edge "EDGE comes before a failure"
refused edge
printf 'network=EDGE\nresult=online\nradio=3g\n' >/tmp/lw-link.status
state
lw_expect_eq "$(jv '@.reason')" edge_3g "3G before failure"
refused edge_3g
printf 'network=EDGE\nresult=online\nradio=lte\n' >/tmp/lw-link.status
state
lw_expect_eq "$(jv '@.available')" true "online LTE backup can run a test"
printf 'network=EDGE\nresult=offline\nradio=lte\n' >/tmp/lw-link.status
refused failure
rm -f /tmp/lw-link.status
rm -f "$FAIL_STATE"
refused edge
rm -f "$EDGE" "$SIGLOG"
printf 'cycles=2\n' >"$FAIL_STATE"
refused failure
rm -f "$FAIL_STATE"
# a file the answer rests on that cannot be read: the state cannot be read
mkdir "$FAIL_STATE"
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')" "false|unreadable" "the failure state is no file"
refused unreadable
rmdir "$FAIL_STATE"
echo '2026-11-07_11:20:00 zsnt=6 net=LTE loss=0%' >"$SIGLOG"
# R148b: data off by SMS with no backup network in use, before 2G (owner, 2026-12-11)
mkdir -p /etc/lw-data && printf 'off\n' >/etc/lw-data/off && : >"$EDGE"
state
lw_expect_eq "$(jv '@.available')|$(jv '@.reason')" "false|data_off" "data off comes before 2G"
refused data_off
rm -f /etc/lw-data/off "$EDGE" && rmdir /etc/lw-data
lw_expect_eq "$(st_calls)" 0 "no refusal ran the tool"
lw_expect_eq "$(sent)" 0 "no refusal wrote to the chat"

# ---- a start: at once, detached, the page's call ends and the test goes on (R114b, R41d)
flash_before=$(flash_state)
wall_set '2026-11-07 11:40'
st_json 129.4 61.2 14 2
echo 190000000 >"$T/speedtest/rx"
echo 100000000 >"$T/speedtest/tx"
st_mode ok 3
t0=$(date +%s)
start
t1=$(date +%s)
lw_expect_eq "$(jv '@.ok')|$(jv '@.code')" "true|started" "the start"
[ $((t1 - t0)) -le 1 ] || lw_fail "the start waited for the test: $((t1 - t0)) s"
workers || lw_fail "no test runs after the start"
state
lw_expect_eq "$(jv '@.running')|$(jv '@.by')|$(jv '@.available')|$(jv '@.reason')" "true|luci|false|running" "a test is on"
lw_expect_eq "$(jv '@.result')" "" "no result yet"
# R41c, R114b: a second start of LuCI and a /speedtest of the bot see the test, and start no second one
refused running
tg_push "$TG_CHAT" /speedtest
pass
lw_expect_eq "$(last_text)" "⏳ A speed test is already running, the result comes in a moment." "the bot while LuCI's test runs"
lw_expect_eq "$(sent)" 1 "that is the one message so far"
lw_expect_eq "$(st_calls)" 1 "one tool for three requests"
lw_done
st_calls_now=$(st_calls)
lw_expect_eq "$st_calls_now" 1 "one tool in all"
# the result is seen by the page, whole, and the chat has nothing of it (R114b)
passes 3
lw_expect_eq "$(sent)" 1 "LuCI's test posts nothing, passes later too"
state
lw_expect_eq "$(jv '@.running')|$(jv '@.available')|$(jv '@.reason')" "false|true|" "the test is over"
lw_expect_eq "$(jv '@.result.status')|$(jv '@.result.today')|$(jv '@.result.at')" "ok|true|2026-11-07 11:40" "the result, its day"
lw_expect_eq "$(jv '@.result.download')|$(jv '@.result.upload')|$(jv '@.result.ping')|$(jv '@.result.jitter')" "129|61|14|2" "speeds, ping, jitter"
lw_expect_eq "$(jv '@.result.server')|$(jv '@.result.distance')|$(jv '@.result.used_mb')" "Example Telecom, Springfield|7|290" "server, distance, data used"
lw_expect_eq "$(jv '@.result.prev')" "" "no test before it"
# /status shows it (R41b), the bot's own text, one answer to /status
s=$(status_text)
case $s in *'🚀 Speed test: 129 ⬇️ / 61 ⬆️ Mbit/s · ping 14 ms (today 11:40)'*) ;; *) lw_fail "/status lacks the test of LuCI: $s" ;; esac
lw_expect_eq "$(sent)" 2 "/status was the only message"

# ---- a second test of LuCI the same day: the one before it is Previous today
wall_set '2026-11-07 17:52'
st_json 98.81 62.32 16 1
echo 196000000 >"$T/speedtest/rx"
echo 134000000 >"$T/speedtest/tx"
st_mode ok 1
start
lw_expect_eq "$(jv '@.code')" started "the second start"
lw_done
state
lw_expect_eq "$(jv '@.result.download')|$(jv '@.result.upload')|$(jv '@.result.ping')|$(jv '@.result.used_mb')" "99|62|16|330" "the second result"
lw_expect_eq "$(jv '@.result.prev.at')|$(jv '@.result.prev.download')|$(jv '@.result.prev.upload')" "11:40|129|61" "Previous today"
s=$(status_text)
case $s in *'🚀 Speed test: 99 ⬇️ / 62 ⬆️ Mbit/s · ping 16 ms (today 17:52)'*) ;; *) lw_fail "/status lacks the second test: $s" ;; esac
lw_expect_eq "$(sent)" 3 "still only the answers to /status"
# after midnight the page and /status show no test of yesterday
wall_set '2026-11-08 00:05'
state
lw_expect_eq "$(jv '@.result.status')|$(jv '@.result.today')" "ok|false" "yesterday's test is marked not today"
case $(status_text) in *'Speed test'*) lw_fail "yesterday's test in /status" ;; esac

# ---- the reverse: a /speedtest of the bot is on, LuCI is refused; the bot's result is the shared one
wall_set '2026-11-08 09:30'
st_json 47.2 20 22 4
st_mode ok 3
n=$(sent)
tg_push "$TG_CHAT" /speedtest
pass
lw_expect_eq "$(sent_text $((n + 1)))" "⏱ Speed test started, result in about 60 s." "the bot's start"
state
lw_expect_eq "$(jv '@.running')|$(jv '@.by')|$(jv '@.reason')" "true|bot|running" "the bot's test seen by LuCI"
refused running
st_wait
state
lw_expect_eq "$(jv '@.running')" true "the result is not picked up yet: still one test (R41c)"
pass
lw_expect_eq "$(sent)" $((n + 2)) "the bot posts its own result"
case $(last_text) in *'Speed test: OK'*) ;; *) lw_fail "no result in the chat: $(last_text)" ;; esac
state
lw_expect_eq "$(jv '@.running')|$(jv '@.result.status')|$(jv '@.result.download')|$(jv '@.result.today')" "false|ok|47|true" "the bot's result seen by LuCI"
lw_expect_eq "$(jv '@.result.prev')" "" "yesterday's test is no Previous today"
# one more of LuCI the same day: the bot's test is the one before it
st_json 52.4 21 20 3
st_mode ok 0
start
lw_expect_eq "$(jv '@.code')" started "LuCI after the bot"
lw_done
state
lw_expect_eq "$(jv '@.result.download')|$(jv '@.result.prev.at')|$(jv '@.result.prev.download')|$(jv '@.result.prev.upload')" "52|09:30|47|20" "the bot's test is Previous today"
# and the bot's next text knows LuCI's test as its previous one
st_json 60 22 18 2
st_run
case $(last_text) in *'Previous today: 52 ⬇️ / 21 ⬆️ (09:30)'*) ;; *) lw_fail "the bot does not know LuCI's test: $(last_text)" ;; esac
[ "$(flash_state)" = "$flash_before" ] || lw_fail "a test wrote to flash (R41b)"

# ---- a failure of the tool: what failed and the ping of that run (R41c, R114)
n=$(sent)
st_mode fail 0
start
lw_expect_eq "$(jv '@.code')" started "start for a failing tool"
lw_done
state
lw_expect_eq "$(jv '@.result.status')|$(jv '@.result.reason')" "fail|error" "a failed test"
[ -n "$(jv '@.result.net_ping')" ] || lw_fail "no ping verdict of the failed test"
lw_expect_eq "$(jv '@.result.download')" "" "a failure has no speeds"
lw_expect_eq "$(sent)" "$n" "a failure of LuCI's test posts nothing"
st_mode garbage 0
start
lw_done
state
lw_expect_eq "$(jv '@.result.status')|$(jv '@.result.reason')" "fail|error" "no JSON from the tool"

# ---- the names of the tool stay literal text (R89a), HTML characters as they are
st_mode ok 0
st_json 20 5 30 4 'A & B <i>x</i> AD' 'Town \"q\" <b>' 3
start
lw_done
state
lw_expect_eq "$(jv '@.result.server')" 'A & B <i>x</i>, Town "q" <b>' "the server name as written"

# ---- no clock: the test runs and its result is shown to this boot but is no test of today (R41b)
ntp_off
start
lw_done
state
lw_expect_eq "$(jv '@.result.status')|$(jv '@.result.at')|$(jv '@.result.today')" "ok||false" "a test without a synced clock"
ntp_on

# ---- the state call writes nothing (R109d) and runs no modem command
before=$(snap)
state
state
lw_expect_eq "$(snap)" "$before" "state changed the state directory"

# ---- the whole-test limit ends the detached test with all it started, and what it leaves blocks nothing
st_mode hang
export LW_NOTIFY_ST_LIMIT=20 LW_NOTIFY_ST_TOTAL=3
n=$(sent)
start
lw_expect_eq "$(jv '@.code')" started "start of a test that hangs"
workers || lw_fail "the hanging test is not running"
sleep 6
! workers || { ps >&2; lw_fail "left over after the whole-test limit"; }
state
lw_expect_eq "$(jv '@.running')|$(jv '@.available')" "false|true" "a dead worker blocks nothing (R41c)"
lw_expect_eq "$(jv '@.result.status')|$(jv '@.result.reason')" "fail|gone" "its failure, as the page shows it"
passes 3
lw_expect_eq "$(sent)" "$n" "a test that died of LuCI posts nothing to the chat"
[ ! -e "$RUN/speedtest.pid" ] || lw_fail "the service left the dead test's pid file"
state
lw_expect_eq "$(jv '@.result.reason')" gone "the failure stays after the service has cleaned up"
# without the service the leftover is the same, and a start goes through
export LW_NOTIFY_ST_LIMIT=5 LW_NOTIFY_ST_TOTAL=12
st_mode ok 0
start
lw_expect_eq "$(jv '@.code')" started "start after a dead test"
lw_done
state
lw_expect_eq "$(jv '@.result.status')" ok "and its result"

# ---- R41c: starts of the page and a /speedtest at the same moment start one test, not one each
st_mode ok 2
c0=$(st_calls)
n=$(sent)
for i in 1 2 3 4 5 6; do "$ACT" start >"$T/par.$i" 2>/dev/null & done
tg_push "$TG_CHAT" /speedtest
pass &
wait
won=$(cat "$T"/par.* | grep -c '"started"') || :
case $(sent_text $((n + 1))) in *'Speed test started'*) won=$((won + 1)) ;; esac
lw_expect_eq "$won" 1 "starts at the same moment: one test"
lw_done
passes 2
lw_expect_eq "$(st_calls)" $((c0 + 1)) "starts at the same moment: one tool"
no_orphans
echo ok

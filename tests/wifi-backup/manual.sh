# R131e to R131g, R131j: the workers behind `Use backup Wi-Fi now` with a confirmation, `Back to 4G` and
# `Test`. A click with 4G online on LTE joins in manual use only after the owner confirmed (without it the
# word stays `lte`), and a confirmed click does not probe cellular again when the repair's sample is fresh;
# `Back to 4G` leaves within the answer, refuses while 4G is not online on LTE and keeps a failed leave for
# the cycle; `Test` holds the lock, refuses while 4G is not online on LTE or a network is in use, runs
# detached, writes only its own outcome, and touches neither the failure state nor the RAM status.
# B2's lifecycle is the stand-in of tests/stubs.
. /fw/tests/lib.sh
lw_setup
LW_WIFI_BACKUP=/fw/tests/stubs/lw-wifi-backup-stub
export LW_WIFI_BACKUP

now=/usr/sbin/lw-wifi-backup-now
run=/var/run/lw-wifi-backup
BK=$T/bk
status=/tmp/lw-link.status
hex=5361766564
mkdir -p "$run" "$BK"
: >"$BK/calls"
. /usr/lib/lw/common.sh
. /usr/lib/lw/link-records.sh
printf '{"ssid_hex":"%s","security":"open"}\n' "$hex" | /usr/libexec/lw-wifi-backup-action add >/dev/null

lock_free() { ( exec 8>>"$run/lifecycle.lock" && flock -n 8 ); }
worker() {
    rc=0
    "$now" "$@" >"$T/w.out" 2>&1 </dev/null || rc=$?
    word=$(cat "$T/w.out")
}
wait_for() {
    _n=0
    until "$@"; do
        _n=$((_n + 1))
        [ "$_n" -lt 40 ] || lw_fail "timeout waiting for: $*"
        sleep 1
    done
}
jf() { jsonfilter -i "$1" -e "$2" 2>/dev/null || :; }
click_done() { [ "$(jf "$run/click.json" '@.state')" = done ]; }
test_done() { [ "$(jf "$run/test.json" '@.state')" = done ]; }
calls() { grep -c . "$BK/calls" || true; }
# sample LTE|3g|2g [AGE]: the repair's last sample
sample() {
    case $1 in
        LTE) printf 'time=%s\nresult=online\nnetwork=LTE\nradio=unknown\n' "$(($(date +%s) - ${2:-0}))" ;;
        *) printf 'time=%s\nresult=online\nnetwork=EDGE\nradio=%s\n' "$(($(date +%s) - ${2:-0}))" "$1" ;;
    esac >"$status"
}
reset() {
    rm -f "$run/click.json" "$run/back.json" "$run/test.json" "$run/outcomes.json" "$run/back-requested" "$run/withdrawing" \
        "$status" /tmp/lw-link.backup "$BK/try-hold" "$BK/release" "$BK/try-rc" "$BK/leave-rc" \
        "$BK/test-word" "$BK/test-rc"
    : >"$BK/calls"
}
join_manual() {
    printf '{"trying":false,"active":"%s","outcomes":{"%s":"In use"}}\n' "$hex" "$hex" >"$run/outcomes.json"
    lw_link_backup_start "$hex" '' '' manual
}

# --- a click with LTE online and no confirmation: the word `lte`, nothing started (R131e)
reset
lw_net up down
worker
lw_expect_eq "$rc|$word" "4|lte" "no confirmation, LTE online"
lw_expect_eq "$(calls)" 0 "nothing tried"
lock_free || lw_fail "the lock was taken by a refused click"
[ ! -e "$run/click.json" ] || lw_fail "a refused click left an outcome"

# --- confirmed, LTE online by a probe (no sample): started, manual (R131e, R131f)
echo 0 >"$BK/try-rc"
worker confirm
lw_expect_eq "$rc|$word" "0|started" "confirmed, LTE online"
wait_for click_done
lw_expect_eq "$(jf "$run/click.json" '@.result')" in_use "outcome"
lw_expect_eq "$(jf "$run/click.json" '@.manual')" true "the outcome says manual"
wait_for lock_free
lw_expect_eq "$(sed -n 's/^backup=//p' "$status")" "$hex" "the status names the network"
lw_expect_grep "$status" '^backup_manual=1$'
lw_expect_grep "$status" '^down_since=$'
lw_expect_grep "$status" '^backup_since=[0-9][0-9]*$'
lw_link_backup_manual || lw_fail "the RAM record does not say manual"
lw_expect_eq "$(sed 's/^[0-9]* //' "$BK/calls")" "try 180" "the tries run without the cap of a cycle"

# --- a marker of an earlier, failed Back to 4G does not outlive the manual use it was about (R131g)
reset
lw_net up down
: >"$run/back-requested"
echo 0 >"$BK/try-rc"
worker confirm
lw_expect_eq "$rc|$word" "0|started" "confirmed with an old marker"
wait_for click_done
wait_for lock_free
lw_expect_grep "$status" '^backup_manual=1$'
[ ! -e "$run/back-requested" ] || lw_fail "the old marker outlived the new manual use"

# --- confirmed with a fresh sample that says LTE: no new probe, even though the probes would say offline
reset
lw_net down down
sample LTE 30
echo 0 >"$BK/try-rc"
: >"$T/net-calls"
worker confirm
lw_expect_eq "$rc|$word" "0|started" "confirmed on a fresh sample"
wait_for click_done
wait_for lock_free
lw_expect_grep "$status" '^backup_manual=1$'
lw_expect_eq "$(cat "$T/net-calls" 2>/dev/null | grep -c . || true)" 0 "no probe was sent"

# --- a stale sample is no sample: the probes decide (offline: automatic)
reset
lw_net down down
sample LTE 2000
echo 0 >"$BK/try-rc"
worker confirm
lw_expect_eq "$rc|$word" "0|started" "confirmed on a stale sample"
wait_for click_done
wait_for lock_free
lw_expect_grep "$status" "^backup=$hex\$"
lw_expect_no_grep "$status" '^backup_manual'
lw_expect_eq "$(jf "$run/click.json" '@.manual')" false "automatic"

# --- confirmed while cellular is not online on LTE: it changes nothing (R131b): automatic use
reset
sample 3g 20
lw_net down up
/usr/sbin/lw-fallback edge
echo 0 >"$BK/try-rc"
worker confirm
lw_expect_eq "$rc|$word" "0|started" "confirmed on 3g"
wait_for click_done
wait_for lock_free
lw_expect_no_grep "$status" '^backup_manual'
lw_expect_grep "$status" '^down_since=[0-9][0-9]*$'
/usr/sbin/lw-fallback lte

# --- Back to 4G (R131g)
reset
worker back
lw_expect_eq "$rc|$word" "7|none" "back with no network in use"
join_manual
worker back
lw_expect_eq "$rc|$word" "6|down" "back with no sample of 4G"
sample 3g 20
worker back
lw_expect_eq "$rc|$word" "6|down" "back while 4G is not online on LTE"
lw_expect_eq "$(calls)" 0 "nothing left"
[ ! -e "$run/back-requested" ] || lw_fail "a refused back left its marker"
sample LTE 20
join_manual
worker back
lw_expect_eq "$rc|$word" "0|left" "back leaves"
lw_expect_eq "$(sed 's/^[0-9]* //' "$BK/calls")" "leave" "one leave"
lw_expect_eq "$(jf "$run/back.json" '@.state')|$(jf "$run/back.json" '@.result')" "done|ok" "back.json"
[ ! -e "$run/back-requested" ] || lw_fail "the marker stays after a good leave"
lw_expect_no_grep "$status" '^backup'
lw_link_backup_manual && lw_fail "still manual"

# a leave that fails: the answer, the marker for the cycle, manual use stays
reset
join_manual
sample LTE 20
echo 2 >"$BK/leave-rc"
worker back
lw_expect_eq "$rc|$word" "8|failed" "a failed leave"
[ -e "$run/back-requested" ] || lw_fail "no marker for the cycle's retry"
lw_expect_eq "$(jf "$run/back.json" '@.result')" failed "back.json"
lw_link_backup_manual || lw_fail "manual use did not stay"
rm -f "$BK/leave-rc"

# a busy lock: the word, no marker
reset
join_manual
sample LTE 20
(
    exec 9>>"$run/lifecycle.lock"
    flock -n 9 || exit 1
    # the stand-in holds no lock itself, so the busy answer comes from a lifecycle that does: simulate it
    printf '#!/bin/sh\nexit 3\n' >"$T/busy-bk"
    chmod +x "$T/busy-bk"
    _r=0
    LW_WIFI_BACKUP=$T/busy-bk "$now" back >"$T/w.out" 2>&1 </dev/null || _r=$?
    echo "$_r" >"$T/w.rc"
)
lw_expect_eq "$(cat "$T/w.rc")|$(cat "$T/w.out")" "3|busy" "back while a try runs"
[ ! -e "$run/back-requested" ] || lw_fail "a busy back left its marker"

# --- Test (R131j)
reset
lw_net down down
worker test "$hex"
lw_expect_eq "$rc|$word" "6|down" "test while 4G is down"
lw_expect_eq "$(calls)" 0 "nothing tried"
sample 3g 20
lw_net up down
worker test "$hex"
lw_expect_eq "$rc|$word" "6|down" "test on 3g by the sample"
sample LTE 20
worker test 4f74686572
lw_expect_eq "$rc|$word" "7|none" "test of a network that is not in the list"
worker test 'not-hex'
lw_expect_eq "$rc|$word" "7|none" "test of no network"
join_manual
worker test "$hex"
lw_expect_eq "$rc|$word" "5|active" "test while a network is in use"
rm -f "$run/outcomes.json" /tmp/lw-link.backup
lw_expect_eq "$(calls)" 0 "still nothing tried"
[ ! -e "$run/test.json" ] || lw_fail "a refused test left an outcome"

# the lock is taken before the answer, the test runs detached and writes only its own outcome
sample LTE 20
printf 'cycles=3\nreboots=0\nclass=hang\npassive=0\nuptime=1000\n' >/etc/wwan-recover.state
state_before=$(cat /etc/wwan-recover.state)
status_before=$(cat "$status")
touch "$BK/try-hold"
worker test "$hex"
lw_expect_eq "$rc|$word" "0|started" "test started"
lock_free && lw_fail "the lock is not held after the answer"
lw_expect_eq "$(jf "$run/test.json" '@.state')|$(jf "$run/test.json" '@.ssid_hex')" "running|$hex" "test.json while it runs"
wait_for test -s "$BK/try-pid"
lw_expect_grep "$BK/env" 'lock_held=1'
worker test "$hex"
lw_expect_eq "$rc|$word" "3|busy" "a second test while one runs"
touch "$BK/release"
wait_for test_done
lw_expect_eq "$(jf "$run/test.json" '@.result')" passed "Test passed"
wait_for lock_free
lw_expect_eq "$(sed 's/^[0-9]* //' "$BK/calls" | head -n 1)" "test $hex 60" "one scan and one try, at most a minute"
lw_expect_eq "$(jf "$run/outcomes.json" "@.outcomes[\"$hex\"]")" 'Test passed' "the network's outcome"
lw_expect_eq "$(cat /etc/wwan-recover.state)" "$state_before" "the failure state is untouched"
lw_expect_eq "$(cat "$status")" "$status_before" "the RAM status is untouched"
[ ! -e /tmp/lw-link.backup ] || lw_fail "a test left a record of use"
[ ! -e "$run/click.json" ] || lw_fail "a test wrote the click's outcome"
[ -z "$(lw_wifi_backup_active 2>/dev/null || . /usr/lib/lw/wifi-backup.sh; lw_wifi_backup_active)" ] ||
    lw_fail "a test left a network in use"
[ ! -e /etc/lw-notify ] || lw_fail "a test wrote to the chat's state"

# every other outcome: a failed one, an error
rm -f "$BK/try-hold" "$BK/release" "$BK/try-pid"
echo 'Wrong password' >"$BK/test-word"
worker test "$hex"
wait_for test_done
lw_expect_eq "$(jf "$run/test.json" '@.result')" failed "a wrong password is a failed test"
lw_expect_eq "$(jf "$run/outcomes.json" "@.outcomes[\"$hex\"]")" 'Wrong password' "the reason"
wait_for lock_free
rm -f "$run/test.json"
echo 2 >"$BK/test-rc"
worker test "$hex"
wait_for test_done
lw_expect_eq "$(jf "$run/test.json" '@.result')" error "a test that errored"
wait_for lock_free

# a lock held by another try: busy, and no outcome
reset
sample LTE 20
(
    exec 9>>"$run/lifecycle.lock"
    flock -n 9 || exit 1
    worker test "$hex"
    lw_expect_eq "$rc|$word" "3|busy" "test while another try holds the lock"
) || exit 1
[ ! -e "$run/test.json" ] || lw_fail "a busy test wrote an outcome"
echo ok

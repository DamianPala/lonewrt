# R131 to R131c, R131a, R131b: the worker of the button. It checks cellular as a cycle does and refuses
# on LTE with a stable word; otherwise it holds the lifecycle lock before it answers, returns at once,
# and the tries go on after the caller is gone; a join shows in the RAM status at once; the failure
# state is not touched. B2's lifecycle is the stand-in of tests/stubs.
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

lock_free() { ( exec 8>>"$run/lifecycle.lock" && flock -n 8 ); }
click() {
    rc=0
    "$now" >"$T/click.out" 2>&1 </dev/null || rc=$?
}
wait_for() {
    _n=0
    until "$@"; do
        _n=$((_n + 1))
        [ "$_n" -lt 40 ] || lw_fail "timeout waiting for: $*"
        sleep 1
    done
}
state_of() { jsonfilter -i "$run/click.json" -e '@.state'; }
result_of() { jsonfilter -i "$run/click.json" -e '@.result'; }
done_state() { [ "$(state_of 2>/dev/null)" = done ]; }
alive() { [ -d "/proc/$(cat "$BK/try-pid" 2>/dev/null || echo x)" ]; }
calls() { grep -c . "$BK/calls" || true; }
set_status() {
    printf 'time=%s\nresult=online\nnetwork=EDGE\nradio=%s\n' "${2:-$(date +%s)}" "$1" >"$status"
}

# LTE-only and online: refused with the word, nothing started, no lock taken
lw_net up down
click
lw_expect_eq "$rc" 4 "refused on LTE: exit code"
lw_expect_eq "$(cat "$T/click.out")" lte "refused on LTE: word"
lw_expect_eq "$(calls)" 0 "no try on LTE"
lock_free || lw_fail "the lock was taken by a refused click"
[ ! -e "$run/click.json" ] || lw_fail "a refused click left an outcome"

# automatic mode, online, radio lte from the repair's fresh sample: refused; a stale sample: not
/usr/sbin/lw-fallback edge
lw_net down up
set_status lte
click
lw_expect_eq "$rc" 4 "EDGE online on lte"
lw_expect_eq "$(calls)" 0 "no try on EDGE with lte"
for radio in 3g 2g unknown; do
    set_status "$radio"
    echo 1 >"$BK/try-rc"
    click
    lw_expect_eq "$rc" 0 "EDGE online on $radio does not refuse"
    wait_for done_state
    lw_expect_eq "$(result_of)" none "the stand-in's answer, no network, on $radio"
    wait_for lock_free
done
set_status lte $(($(date +%s) - 2000))
click
lw_expect_eq "$rc" 0 "a stale sample of the radio does not refuse"
wait_for done_state
wait_for lock_free
rm -f "$status" "$run/click.json"
: >"$BK/calls"

# offline in LTE-only mode: the lock is held before the answer, the answer comes at once
/usr/sbin/lw-fallback lte
: >"$T/events"
lw_net down down
printf 'cycles=3\nreboots=0\nclass=hang\npassive=0\nuptime=1000\n' >/etc/wwan-recover.state
state_before=$(cat /etc/wwan-recover.state)
echo 0 >"$BK/try-rc"
touch "$BK/try-hold"
click
lw_expect_eq "$rc" 0 "started: exit code"
lw_expect_eq "$(cat "$T/click.out")" started "started: word"
lock_free && lw_fail "the lock is not held after the answer"
lw_expect_eq "$(state_of)" running "outcome while it runs"
wait_for alive
# the caller is gone and the tries still run, with the lock
lock_free && lw_fail "the lock went with the caller"
lw_expect_grep "$BK/env" 'lock_held=1'
lw_expect_eq "$(sed -n 's/^[0-9]* //p' "$BK/calls")" "try 180" "no cap of a cycle"
# a second click finds the lock taken
click
lw_expect_eq "$rc" 3 "second click: exit code"
lw_expect_eq "$(cat "$T/click.out")" busy "second click: word"
lw_expect_eq "$(calls)" 1 "the second click tried nothing"
# the failure state and the ladder stay as they are (R131b)
lw_expect_eq "$(cat /etc/wwan-recover.state)" "$state_before" "failure state"
[ ! -s "$T/events" ] || lw_fail "events: $(cat "$T/events")"
# release: the outcome and the status come before the next cycle (R131c)
touch "$BK/release"
wait_for done_state
lw_expect_eq "$(result_of)" in_use "outcome"
wait_for lock_free
lw_expect_eq "$(sed -n 's/^backup=//p' "$status")" "$hex" "the status names the network"
lw_expect_grep "$status" '^backup_since=[0-9][0-9]*$'
lw_expect_grep "$status" '^down_since=[0-9][0-9]*$'
lw_expect_grep "$status" '^down_ntp=0$'
lw_expect_grep "$status" '^result=offline$'
lw_expect_grep "$status" '^network=LTE$'
lw_expect_grep "$status" '^time=[0-9][0-9]*$'
lw_expect_no_grep "$status" '^first_offline='
lw_expect_eq "$(cat /etc/wwan-recover.state)" "$state_before" "failure state after the join"

# a network in use already: its own word, nothing tried
rm -f "$BK/try-hold" "$BK/release"
: >"$BK/calls"
click
lw_expect_eq "$rc" 5 "in use: exit code"
lw_expect_eq "$(cat "$T/click.out")" active "in use: word"
lw_expect_eq "$(calls)" 0 "nothing tried while in use"

# a leave takes the backup lines away
lw_link_backup_stop
lw_expect_no_grep "$status" '^backup'
rm -f "$run/outcomes.json"

# a lock held by another try: busy, and the click's outcome is not touched
rm -f "$run/click.json"
(
    exec 9>>"$run/lifecycle.lock"
    flock -n 9 || exit 1
    click
    lw_expect_eq "$rc" 3 "busy: exit code"
    lw_expect_eq "$(cat "$T/click.out")" busy "busy: word"
) || exit 1
[ ! -e "$run/click.json" ] || lw_fail "a busy click wrote an outcome"

# the tries found nothing: the outcome says none and there are no backup lines
echo 1 >"$BK/try-rc"
rm -f "$status"
click
lw_expect_eq "$rc" 0 "started again"
wait_for done_state
lw_expect_eq "$(result_of)" none "no network worked"
wait_for lock_free
[ ! -e "$status" ] || lw_expect_no_grep "$status" '^backup'

# a worker that is cut off leaves an outcome of error and frees the lock
echo 0 >"$BK/try-rc"
touch "$BK/try-hold"
rm -f "$BK/release" "$BK/try-pid"
click
lw_expect_eq "$rc" 0 "started for the cut"
wait_for alive
# the group of the tries, as timeout's limit cuts it
group=$(awk '{ print $5 }' "/proc/$(cat "$BK/try-pid")/stat")
kill -TERM "-$group"
wait_for lock_free
lw_expect_eq "$(state_of)" done "outcome after a cut"
lw_expect_eq "$(result_of)" error "result after a cut"
echo ok

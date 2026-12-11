# R143a, R144a, R142b: one detached process counts down and outlives the session that started it; it acts only
# for the guard it was started for and only while that guard is armed; its end is noticed by `status`; one lock
# orders start, ok, undo and the countdown's putting back.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup

STARTED='lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'
STARTED1='lw-guard: armed for 1 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'
# the poll of the countdown is at most 10 s
poll=$(sed -n 's/^LG_POLL=\${LW_GUARD_POLL:-\([0-9]*\)}$/\1/p' /usr/sbin/lw-guard)
{ [ -n "$poll" ] && [ "$poll" -ge 1 ] && [ "$poll" -le 10 ]; } || lw_fail "the countdown polls every '$poll' s"

# it outlives the session: the shell that ran start is gone, a hang-up does not end it, and it holds neither
# the lock nor the terminal of the session
sh -c "lw-guard start 5 >/dev/null"
countdown_alive || lw_fail "no countdown after start"
read -r cid cpid </tmp/lw-guard.run
kill -HUP "$cpid"
sleep 2
countdown_alive || lw_fail "a hang-up ended the countdown"
[ ! -e "/proc/$cpid/fd/9" ] || lw_fail "the countdown holds the lock descriptor"
# each poll reads the state with `<state` on the loop, so fd 0 points at it for a moment: sample until it does not
_in= _i=0
while [ "$_i" -lt 50 ]; do
    _in=$(readlink "/proc/$cpid/fd/0")
    [ "$_in" != /dev/null ] || break
    _i=$((_i + 1))
done
lw_expect_eq "$_in" /dev/null "stdin of the countdown"
lw_expect_eq "$(readlink "/proc/$cpid/fd/1")" /dev/null "stdout of the countdown"
expect_g 0 'lw-guard: armed, 5 min left' status

# R143a: the process is gone: status says so and ok and undo still work
kill "$cpid"
wait_for 3 countdown_gone || lw_fail "the countdown does not stop"
expect_g 0 'lw-guard: armed, but the countdown is not running. Send lw-guard ok or lw-guard undo.' status
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok
expect_g 0 'lw-guard: not armed.' status

# a process of the same name and another id does not count as the countdown
expect_g 0 "$STARTED" start 5
printf 'other.1 %s\n' "$$" >/tmp/lw-guard.run
expect_g 0 'lw-guard: armed, but the countdown is not running. Send lw-guard ok or lw-guard undo.' status
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok

# ok ends the countdown at once, and a deadline that passes after ok restarts nothing
expect_g 0 "$STARTED1" start 1
read -r cid cpid </tmp/lw-guard.run
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok
wait_for 3 countdown_gone || lw_fail "the countdown stays after ok"
tick 100
sleep 3
lw_expect_eq "$(reboots)" 0 "a restart after ok"

# the countdown acts only for its guard and only while it is armed: another id, a phase that is not armed
for edit in 's/^id=.*/id=other.1/' 's/^phase=.*/phase=failed/'; do
    guard_setup
    : >"$T/events"
    expect_g 0 "$STARTED1" start 1
    echo changed >/etc/config/guard-a
    sed -i "$edit" "$GD/state"
    tick 100
    wait_for 5 countdown_gone || lw_fail "the countdown goes on for a guard that is not its own ($edit)"
    lw_expect_eq "$(reboots)" 0 "a restart for a guard that is not the countdown's ($edit)"
    lw_expect_eq "$(cat /etc/config/guard-a)" changed "a file put back for a guard that is not the countdown's ($edit)"
done

# R142b: the lock. A command waits for the holder; two commands never run at once
guard_setup
: >"$T/events"
expect_g 0 "$STARTED" start 5
: >"$T/order"
(
    flock -x 9
    sleep 3
    echo holder >>"$T/order"
) 9>/tmp/lw-guard.lock &
sleep 1
SSH_CONNECTION=$CONN_B run_g ok
echo ok-done >>"$T/order"
lw_expect_eq "$RC:$OUT" '0:lw-guard: changes kept.' "ok after waiting for the lock"
lw_expect_eq "$(tr '\n' ' ' <"$T/order")" 'holder ok-done ' "order of the lock holder and ok"
wait
# a lock held for too long is a refusal that changes nothing
expect_g 0 "$STARTED" start 5
(
    flock -x 9
    sleep 4
) 9>/tmp/lw-guard.lock &
sleep 1
sig=$(cat "$GD/state")
LW_GUARD_LOCK_WAIT=1 SSH_CONNECTION=$CONN_B expect_g 1 'lw-guard: busy, another lw-guard command is running. Try again.' ok
LW_GUARD_LOCK_WAIT=1 expect_g 1 'lw-guard: busy, another lw-guard command is running. Try again.' start 5
lw_expect_eq "$(cat "$GD/state")" "$sig" "the record after a refusal for the lock"
wait
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok

# ok racing the deadline: the countdown has reached it and waits for the lock, ok comes first and wins;
# the countdown looks again under the lock and finds nothing armed
expect_g 0 "$STARTED1" start 1
echo changed >/etc/config/guard-a
(
    flock -x 9
    sleep 4
) 9>/tmp/lw-guard.lock &
sleep 1
tick 100
sleep 2
lw_expect_eq "$(reboots)" 0 "a restart while the lock is held"
rm -f "$GD/state" "$GD/snapshot.tar.gz"
wait
sleep 3
lw_expect_eq "$(reboots)" 0 "a restart for a guard that ended while the countdown waited for the lock"
lw_expect_eq "$(cat /etc/config/guard-a)" changed "a file put back for a guard that ended"
# and the other way round: the countdown has the lock, ok is too late. The stand-in sync holds putting back for
# 3 s after the files are back, still with the lock, so ok is sent while it is in flight: it waits for the lock,
# finds the guard done and keeps nothing
guard_setup
guard_stubs
: >"$T/events"
echo 3 >"$T/sync-hold"
expect_g 0 "$STARTED1" start 1
echo changed >/etc/config/guard-b
tick 100
wait_for 8 sh -c '[ ! -e /etc/config/guard-b ]' || lw_fail "putting back did not begin"
begin=$(date +%s)
SSH_CONNECTION=$CONN_B run_g ok
case $RC:$OUT in 1:'lw-guard: nothing to confirm.' | 1:'lw-guard: too late, the settings are being put back.') ;; *) lw_fail "ok while putting back: $RC $OUT" ;; esac
[ $(($(date +%s) - begin)) -ge 1 ] || lw_fail "ok did not wait for the lock that putting back holds"
[ ! -e /etc/config/guard-b ] || lw_fail "ok kept a change while it was being put back"
lw_expect_eq "$(reboots)" 1 "restarts"
echo ok

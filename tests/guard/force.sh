# R144, R144e: the line of putting back reaches the persistent log before the restart (the guard waits for it,
# for a bounded time); when the router still runs after the restart was asked for, the guard restarts it with
# `reboot -f`.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup

STARTED='lw-guard: armed for 1 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'

# R144e: by the deadline
export LW_GUARD_FORCE_AFTER=2
expect_g 0 "$STARTED" start 1
tick 70
wait_for 10 reboot_seen || lw_fail "no restart at the deadline"
lw_expect_eq "$(cat "$T/events")" 'reboot ' "the first restart is the ordinary one"
wait_for 6 reboot_seen 2 || lw_fail "no restart by force: $(cat "$T/events")"
lw_expect_eq "$(tr '\n' '|' <"$T/events")" 'reboot |reboot -f|' "the restart by force follows the ordinary one"

# by undo, which has returned long before
guard_setup
: >"$T/events"
export LW_GUARD_FORCE_AFTER=2
expect_g 0 "$STARTED" start 1
SSH_CONNECTION=$CONN_B run_g undo
lw_expect_eq "$RC" 0 "undo"
lw_expect_eq "$(cat "$T/events")" 'reboot ' "the ordinary restart of undo"
wait_for 6 reboot_seen 2 || lw_fail "no restart by force after undo"
lw_expect_eq "$(tr '\n' '|' <"$T/events")" 'reboot |reboot -f|' "the restart by force after undo"

# not before the time is up
guard_setup
: >"$T/events"
export LW_GUARD_FORCE_AFTER=3
expect_g 0 "$STARTED" start 1
SSH_CONNECTION=$CONN_B run_g undo
sleep 1
lw_expect_eq "$(reboots)" 1 "a restart by force before its time"

# and not at all when no restart was asked for: putting back that cannot record its state touches nothing
guard_setup
guard_stubs
: >"$T/events"
export LW_GUARD_FORCE_AFTER=2
expect_g 0 "$STARTED" start 1
echo 0 >"$T/mv-calls"
echo 1 >"$T/mv-fail-from"
SSH_CONNECTION=$CONN_B expect_g 1 'lw-guard: cannot record the state on flash, no restart' undo
sleep 4
lw_expect_eq "$(reboots)" 0 "a restart (by force too) that was never asked for"
rm -f "$T/mv-fail-from"

# the line is in the persistent log before the restart: the guard waits for it (here the writer is slow)
guard_setup
: >"$T/events"
export LW_GUARD_FORCE_AFTER=3600 LW_GUARD_LOG_FILE=$T/persist.log LW_GUARD_LOG_WAIT=6
: >"$T/persist.log"
expect_g 0 "$STARTED" start 1
(
    sleep 2
    echo 'daemon.notice lw-guard: settings put back by hand' >>"$T/persist.log"
) &
SSH_CONNECTION=$CONN_B run_g undo
lw_expect_eq "$RC" 0 "undo with a slow log"
grep -q 'lw-guard: settings put back by hand' "$T/persist.log" || lw_fail "undo returned before the line was in the persistent log"
lw_expect_eq "$(reboots)" 1 "restarts"
wait
# a line of an earlier putting back, the same text, is in the log already: it is no answer, the guard waits for
# its own (here the writer is slow)
guard_setup
: >"$T/events"
export LW_GUARD_FORCE_AFTER=3600 LW_GUARD_LOG_FILE=$T/persist.log LW_GUARD_LOG_WAIT=6
echo 'daemon.notice lw-guard: settings put back by hand' >"$T/persist.log"
expect_g 0 "$STARTED" start 1
(
    sleep 2
    echo 'daemon.notice lw-guard: settings put back by hand' >>"$T/persist.log"
) &
begin=$(date +%s)
SSH_CONNECTION=$CONN_B run_g undo
lw_expect_eq "$RC" 0 "undo with an old line of the same text in the log"
lw_expect_eq "$(grep -c 'lw-guard: settings put back by hand' "$T/persist.log")" 2 "lines in the log when undo returned"
[ $(($(date +%s) - begin)) -ge 2 ] || lw_fail "undo did not wait for its own line"
wait
# the wait is bounded: a log that never gets the line does not hold the restart
guard_setup
: >"$T/events"
export LW_GUARD_FORCE_AFTER=3600 LW_GUARD_LOG_FILE=$T/persist.log LW_GUARD_LOG_WAIT=2
: >"$T/persist.log"
expect_g 0 "$STARTED" start 1
begin=$(date +%s)
SSH_CONNECTION=$CONN_B run_g undo
lw_expect_eq "$RC" 0 "undo with a log that never gets the line"
lw_expect_eq "$(reboots)" 1 "restarts with a log that never gets the line"
[ $(($(date +%s) - begin)) -le 6 ] || lw_fail "the wait for the log took too long"
echo ok

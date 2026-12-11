# R144d, D472: a putting back that a power cut interrupted after it began is finished at the next boot, once, from
# the untouched snapshot, and the router restarts; a boot that finds it begun a second time records the failed
# state and does not restart. The cut is the stand-in cmp, which kills the guard in the middle of the writing.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup
guard_stubs

STARTED='lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'
echo a >/etc/config/guard-a
echo b >/etc/config/guard-b
echo c >/etc/config/guard-c
expect_g 0 "$STARTED" start 5
etc_sig >"$T/sig.start"
echo changed >/etc/config/guard-a
echo added >/etc/config/guard-added
rm /etc/config/guard-b
echo changed >/etc/config/guard-c

# the cut: the 3rd comparison of a file kills every process of the guard
echo 3 >"$T/die-at"
SSH_CONNECTION=$CONN_B run_g undo
lw_expect_eq "$(reboots)" 0 "a restart from a putting back that was cut off"
lw_expect_eq "$(state_get phase)" putting-back "phase after the cut"
lw_expect_eq "$(state_get puts)" 1 "attempts after the cut"
[ -f "$GD/snapshot.tar.gz" ] || lw_fail "the snapshot went before putting back was done"
etc_sig >"$T/sig.cut"
! cmp -s "$T/sig.start" "$T/sig.cut" || lw_fail "the cut came before anything was written; the test proves nothing"
# R142: while it is begun, ok is too late
SSH_CONNECTION=$CONN_B expect_g 1 'lw-guard: too late, the settings are being put back.' ok

# the next boot finishes it once and restarts
rm -f "$T/die-at" "$T/cmp-calls"
boot_sim 12
/etc/init.d/lw-guard start || :
lw_expect_eq "$(reboots)" 1 "restarts after the boot that finished putting back"
etc_sig >"$T/sig.end"
cmp -s "$T/sig.start" "$T/sig.end" || lw_fail "/etc is not as it was at the start of the guard"
[ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] || lw_fail "files of the guard stay: $(ls "$GD")"
lw_expect_eq "$(sed -n 's/^cause=//p' /etc/lw-link.restart)" guard "cause of the restart"
expect_g 0 'lw-guard: not armed.' status

# cut off twice: the boot that finds it begun a second time records the failure and does not restart
guard_setup
: >"$T/events"
expect_g 0 "$STARTED" start 5
echo changed >/etc/config/guard-a
echo changed >/etc/config/guard-c
echo 2 >"$T/die-at"
SSH_CONNECTION=$CONN_B run_g undo
lw_expect_eq "$(state_get puts)" 1 "attempts after the first cut"
boot_sim 12
rm -f "$T/cmp-calls"
echo 2 >"$T/die-at"
/etc/init.d/lw-guard start || :
lw_expect_eq "$(reboots)" 0 "a restart from a boot that was cut off again"
lw_expect_eq "$(state_get phase)" putting-back "phase after the second cut"
lw_expect_eq "$(state_get puts)" 2 "attempts after the second cut"
boot_sim 12
rm -f "$T/die-at" "$T/cmp-calls"
/etc/init.d/lw-guard start || :
lw_expect_eq "$(reboots)" 0 "a restart from the boot that finds it begun twice"
lw_expect_eq "$(state_get phase)" failed "phase after two attempts"
expect_g 0 'lw-guard: putting back failed: putting back was interrupted twice. lw-guard undo tries again.' status
syslog_has 'lw-guard: putting back failed: putting back was interrupted twice' || lw_fail "no log line: $(cat "$T/syslog")"
[ -f "$GD/snapshot.tar.gz" ] || lw_fail "the snapshot is not kept"
# and it does not try again at the next boot
boot_sim 12
/etc/init.d/lw-guard start || :
lw_expect_eq "$(reboots)" 0 "a restart at a boot after the failure"
# undo tries again, from the same snapshot
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
lw_expect_eq "$(reboots)" 1 "restarts after undo"
lw_expect_eq "$(cat /etc/config/guard-a)" a "the settings after undo"
expect_g 0 'lw-guard: not armed.' status

# the record that putting back is done cannot be written: the files are back, but the router does not restart
# (R144d), the snapshot stays, and the next boot finishes the job once and restarts
guard_setup
: >"$T/events"
echo a >/etc/config/guard-a
expect_g 0 "$STARTED" start 5
etc_sig >"$T/sig.start"
echo changed >/etc/config/guard-a
echo added >/etc/config/guard-added
echo 2 >"$T/mv-fail-from"
SSH_CONNECTION=$CONN_B expect_g 1 'lw-guard: cannot record the state on flash, no restart' undo
lw_expect_eq "$(reboots)" 0 "a restart although the done record cannot be written"
[ ! -e /etc/lw-link.restart ] || lw_fail "a cause is recorded for a restart that does not come"
[ -f "$GD/snapshot.tar.gz" ] || lw_fail "the snapshot went before the done record"
lw_expect_eq "$(state_get phase)" putting-back "phase when the done record failed"
syslog_has 'lw-guard: cannot record the state on flash, no restart' || lw_fail "no log line: $(cat "$T/syslog")"
rm -f "$T/mv-fail-from" "$T/mv-calls"
boot_sim 12
/etc/init.d/lw-guard start || :
lw_expect_eq "$(reboots)" 1 "restarts at the boot that finishes it"
etc_sig >"$T/sig.end"
cmp -s "$T/sig.start" "$T/sig.end" || lw_fail "/etc is not as it was at the start of the guard"
[ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] || lw_fail "files of the guard stay: $(ls "$GD")"
echo ok

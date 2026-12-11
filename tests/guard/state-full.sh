# R144d, R141c, D472: a flash that takes no writes (here a full file system for /root/lw-guard) never makes a loop
# of restarts: putting back that cannot record that it has begun touches nothing and does not restart; neither
# does the countdown try again nor a boot; a start that cannot write the snapshot refuses and deletes it.
# smallfs: 480
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
GD=/smallfs/guard
export LW_GUARD_DIR=$GD
guard_setup
STARTED='lw-guard: armed for 1 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'

# fill: the file system takes no more writes
fill() { dd if=/dev/zero of=/smallfs/fill bs=1k 2>/dev/null || :; }
unfill() { rm -f /smallfs/fill; }

# a snapshot that does not fit: refused, nothing left
fill
run_g start 1
lw_expect_eq "$RC" 1 "start on a full file system"
case $OUT in 'lw-guard: the snapshot failed: '*'. Nothing armed.') ;; *) lw_fail "start on a full file system: $OUT" ;; esac
[ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] && [ ! -e "$GD/snapshot.tar.gz.tmp" ] || lw_fail "a failed start left files: $(ls "$GD")"
expect_g 0 'lw-guard: not armed.' status
unfill

# the countdown reaches the deadline with a full file system: nothing is written, nothing restarts, it does not retry
expect_g 0 "$STARTED" start 1
echo changed >/etc/config/guard-added
etc_inodes >"$T/ino.before"
fill
tick 70
sleep 4
lw_expect_eq "$(reboots)" 0 "a restart although the state cannot be recorded"
etc_inodes >"$T/ino.after"
cmp -s "$T/ino.before" "$T/ino.after" || lw_fail "/etc was touched although the state cannot be recorded"
[ -e /etc/config/guard-added ] || lw_fail "a file was removed although the state cannot be recorded"
syslog_has 'lw-guard: cannot record the state on flash, no restart' || lw_fail "no log line: $(cat "$T/syslog")"
lw_expect_eq "$(grep -c 'cannot record the state on flash, no restart' "$T/syslog")" 1 "the countdown tried again"
countdown_gone || lw_fail "the countdown keeps trying"
[ ! -e /etc/lw-link.restart ] || lw_fail "a cause is recorded for a restart that does not come"
lw_expect_eq "$(state_get phase)" armed "phase"
# undo says so too
SSH_CONNECTION=$CONN_B expect_g 1 'lw-guard: cannot record the state on flash, no restart' undo
lw_expect_eq "$(reboots)" 0 "a restart from undo that cannot record"

# the boots that follow: arming again cannot be recorded, so nothing starts and nothing is put back at any
# of them. No restart, no loop, /etc untouched
boot_sim 12
/etc/init.d/lw-guard start
boot_sim 12
/etc/init.d/lw-guard start
boot_sim 12
/etc/init.d/lw-guard start
lw_expect_eq "$(reboots)" 0 "restarts from boots that cannot record"
etc_inodes >"$T/ino.after"
cmp -s "$T/ino.before" "$T/ino.after" || lw_fail "/etc was touched by a boot that cannot record"
[ -e /etc/config/guard-added ] || lw_fail "a boot removed a file although it cannot record"

# space again: ok keeps the change, the guard is gone
unfill
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok
[ ! -e "$GD/state" ] || lw_fail "the record stays after ok"
echo ok

# R145, R145a, R144d: the init script checks once at each boot, before the network: the first boot after `start`
# arms again for the full minutes from that boot, the second puts back at once; a guard of another image is
# dropped; nothing armed, nothing runs. The init script starts after the log and before the network.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup

STARTED='lw-guard: armed for 10 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'
INIT=/etc/init.d/lw-guard

# order: after log (12), before network (20); the image enables it at the first start
start_of() { sed -n 's/^START=\([0-9]*\)$/\1/p' "$1" | head -n 1; }
g=$(start_of "$INIT")
l=$(start_of /etc/init.d/log)
n=$(start_of /etc/init.d/network)
{ [ -n "$g" ] && [ -n "$l" ] && [ -n "$n" ] && [ "$g" -gt "$l" ] && [ "$g" -lt "$n" ]; } ||
    lw_fail "the init script starts at $g, the log at $l and the network at $n"
lw_expect_grep /fw/src/files/etc/uci-defaults/zz-lw-config 'lw-firstboot lw-guard '
# with nothing armed the check ends at once and does not even start the script
: >"$T/syslog"
$INIT start
lw_expect_eq "$(cat "$T/syslog")" "" "log lines of a check with nothing armed"
lw_expect_eq "$(reboots)" 0 "restarts of a check with nothing armed"

echo a >/etc/config/guard-a
expect_g 0 "$STARTED" start
sig=$(etc_sig)
echo changed >/etc/config/guard-a
echo added >/etc/config/guard-added
tick 240

# the first boot after start: armed again for the full time from this boot, a new countdown
boot_sim 12
$INIT start
lw_expect_eq "$(reboots)" 0 "restarts at the first boot"
syslog_has 'lw-guard: armed again after a restart, 10 min' || lw_fail "no log line: $(cat "$T/syslog")"
lw_expect_eq "$(state_get boot)" boot-1 "boot of the record"
lw_expect_eq "$(state_get deadline)" 612 "deadline from the new boot"
expect_g 0 'lw-guard: armed, 10 min left' status
countdown_alive || lw_fail "no countdown after the first boot"
lw_expect_eq "$(cat /etc/config/guard-a)" changed "the change after the first boot"
# a second look at the same boot changes nothing (the init script run by hand)
$INIT start
lw_expect_eq "$(state_get deadline)" 612 "deadline after a second check in the same boot"
lw_expect_eq "$(reboots)" 0 "restarts after a second check in the same boot"
# the change is confirmed after the restart
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok
[ ! -e "$GD/state" ] || lw_fail "the record stays after ok"
wait_for 3 countdown_gone || lw_fail "the countdown of the new boot stays after ok"

# R145 scenario: armed, restarted after 4 min, armed again; restarted again before ok: put back at once
guard_setup
: >"$T/events"
uci -q set lonewrt.notify=notify
uci -q set lonewrt.notify.token='123456789:TESTtoken'
uci -q set lonewrt.notify.chat=-100123
uci -q commit lonewrt
echo a >/etc/config/guard-a
expect_g 0 "$STARTED" start
sig=$(etc_sig)
echo changed >/etc/config/guard-a
echo added >/etc/config/guard-added
tick 240
boot_sim 12
$INIT start
lw_expect_eq "$(reboots)" 0 "restarts at the first boot"
tick 100
boot_sim 12
$INIT start
lw_expect_eq "$(reboots)" 1 "restarts at the second boot"
syslog_has 'lw-guard: settings put back, the router restarted twice before ok' || lw_fail "no log line: $(cat "$T/syslog")"
lw_expect_eq "$(etc_sig)" "$sig" "/etc after the second boot"
[ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] || lw_fail "files stay: $(ls "$GD")"
lw_expect_eq "$(sed -n 's/^cause=//p' /etc/lw-link.restart)" guard "cause of the restart"
lw_expect_eq "$(sed -n 's/^kind=//p' "$GD/mark")" boot "mark of the bot's message"
expect_g 0 'lw-guard: not armed.' status
uci -q delete lonewrt.notify
uci -q commit lonewrt

# R145a: a guard armed by another image is dropped, nothing touched, no restart
guard_setup
: >"$T/events"
echo a >/etc/config/guard-a
expect_g 0 "$STARTED" start
echo changed >/etc/config/guard-a
printf 'version=0.13.0\nprofile=test\n' >/etc/lw-build
etc_inodes >"$T/ino.before"
boot_sim 12
$INIT start
lw_expect_eq "$(reboots)" 0 "restarts of a guard of another image"
syslog_has 'lw-guard: a guard of another image was dropped' || lw_fail "no log line: $(cat "$T/syslog")"
[ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] || lw_fail "files of the other image's guard stay"
etc_inodes >"$T/ino.after"
cmp -s "$T/ino.before" "$T/ino.after" || lw_fail "a guard of another image changed /etc"
expect_g 0 'lw-guard: not armed.' status
countdown_gone || lw_fail "a countdown of another image's guard"

# a failed putting back is left alone at boot; a finished one's leftovers are cleaned
guard_setup
: >"$T/events"
expect_g 0 "$STARTED" start
sed -i -e 's/^phase=.*/phase=failed/' -e 's/^error=.*/error=cannot write \/etc\/x/' "$GD/state"
boot_sim 12
$INIT start
lw_expect_eq "$(reboots)" 0 "restarts at a boot with a failed putting back"
lw_expect_eq "$(state_get phase)" failed "phase at a boot with a failed putting back"
[ -f "$GD/snapshot.tar.gz" ] || lw_fail "the kept snapshot went at boot"
countdown_gone || lw_fail "a countdown for a failed putting back"
sed -i 's/^phase=.*/phase=complete/' "$GD/state"
boot_sim 12
$INIT start
[ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] || lw_fail "the leftovers of a finished putting back stay"
lw_expect_eq "$(reboots)" 0 "restarts for a finished putting back"
echo ok

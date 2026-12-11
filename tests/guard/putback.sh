# R144, R144a, R144b, R144e, R145: the deadline passes without `ok`: files added are gone, files changed or
# removed are back, unchanged files are not written, what the image keeps on its own stays, the restart is
# asked for once and the cause is `guard`; the clock of the wall does not move the deadline.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup

mkdir -p /etc/dropbear
echo ssh-key >/etc/dropbear/authorized_keys
chmod 0600 /etc/dropbear/authorized_keys
echo 'one two' >"/etc/a file with spaces"
chmod 0640 "/etc/a file with spaces"
echo ' leading' >/etc/config/lonewrt-test
chmod 0600 /etc/config/lonewrt-test
ln -s /etc/hosts /etc/linktest
mkdir -p /etc/emptydir
net_before=$(md5sum </etc/config/network)
UNCHANGED="/etc/passwd /etc/group /etc/linktest /etc/init.d/lw-quality /etc/config/dropbear /etc/config/firewall"
# shellcheck disable=SC2086  # the list is words
inodes_of $UNCHANGED >"$T/inodes.before"
expect_g 0 'lw-guard: armed for 1 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start 1

# the change: add, change, remove, a new month of the presence recorder, a change of the bot's own settings
echo 'config foo' >/etc/config/foo
mkdir -p /etc/newdir/deeper
echo x >/etc/newdir/deeper/file
echo 'config changed' >>/etc/config/network
echo changed >"/etc/a file with spaces"
chmod 0666 "/etc/a file with spaces"
rm /etc/dropbear/authorized_keys
rm -r /etc/emptydir
ln -sf /etc/passwd /etc/linktest.new
echo february >/etc/lw-presence/202602.gz
echo 'option presence 1' >>/etc/config/lw_state
echo changed >/etc/lw-notify/seen
rm -f /etc/init.d/lw-linkwatch
echo '#!/bin/sh' >/etc/init.d/lw-newscript
echo -n >/etc/config/lonewrt-test

# R144a: the clock of the wall moves a year; nothing happens before the uptime reaches the deadline
echo 1760000000 >"$T/wall"
tick 30
sleep 3
lw_expect_eq "$(reboots)" 0 "a restart before the deadline (the wall clock moved)"
expect_g 0 'lw-guard: armed, 1 min left' status
tick 40
wait_for 12 reboot_seen || lw_fail "no restart after the deadline"
sleep 1
lw_expect_eq "$(reboots)" 1 "restarts asked for"

# what the change did is undone, what the image keeps stays
[ ! -e /etc/config/foo ] && [ ! -e /etc/newdir ] && [ ! -e /etc/linktest.new ] && [ ! -e /etc/init.d/lw-newscript ] ||
    lw_fail "a file the change added is still there"
lw_expect_eq "$(md5sum </etc/config/network)" "$net_before" "changed file"
lw_expect_eq "$(cat "/etc/a file with spaces")" 'one two' "file with a space"
lw_expect_eq "$(ls -ldn "/etc/a file with spaces" | awk '{print $1}')" -rw-r----- "mode of a file put back"
lw_expect_eq "$(cat /etc/dropbear/authorized_keys)" ssh-key "removed file"
lw_expect_eq "$(ls -ldn /etc/dropbear/authorized_keys | awk '{print $1}')" -rw------- "mode of a removed file"
[ -d /etc/emptydir ] || lw_fail "a removed empty directory is not back"
[ -x /etc/init.d/lw-linkwatch ] || lw_fail "a removed init script of the image is not back"
lw_expect_eq "$(cat /etc/config/lonewrt-test)" ' leading' "emptied file"
lw_expect_eq "$(cat /etc/lw-presence/202602.gz)" february "a new presence month stays (R141a)"
lw_expect_grep /etc/config/lw_state 'option presence 1'
lw_expect_eq "$(cat /etc/lw-notify/seen)" changed "the bot's own state stays"
# shellcheck disable=SC2086
inodes_of $UNCHANGED >"$T/inodes.after"
cmp -s "$T/inodes.before" "$T/inodes.after" || {
    cat "$T/inodes.before" "$T/inodes.after" >&2
    lw_fail "a file that did not differ was written again"
}
lw_expect_eq "$(find /etc -name '.lw-guard*' | wc -l | tr -d ' ')" 0 "temp files left in /etc"

# nothing is armed, the snapshot and the staging copy are gone, the cause is recorded and the line is in the log
expect_g 0 'lw-guard: not armed.' status
[ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] || lw_fail "the guard's files stay: $(ls "$GD")"
[ ! -e /tmp/lw-guard-stage ] || lw_fail "the staging directory stays"
lw_expect_eq "$(sed -n 's/^cause=//p' /etc/lw-link.restart)" guard "cause of the restart"
syslog_has 'lw-guard: settings put back, not confirmed within 1 min' || lw_fail "no log line: $(cat "$T/syslog")"
grep -q 'daemon.notice lw-guard: settings put back' "$T/syslog.prio" || lw_fail "the log line is not at notice level, tag lw-guard"
[ ! -e "$GD/mark" ] || lw_fail "an image without the bot wrote a mark"
# nobody can confirm it now
SSH_CONNECTION=$CONN_B expect_g 1 'lw-guard: nothing to confirm.' ok
# the process of the countdown is gone
wait_for 5 countdown_gone || lw_fail "the countdown process stays after putting back"

# R144b: the start that follows is a start by the guard, as the shutdown hook and the boot code of the image see it
sh -c '. /usr/lib/lw/common.sh; . /usr/lib/lw/link-records.sh; lw_link_handoff'
echo boot-1 >"$T/boot_id"
lw_reboot_sim 10
sh -c '. /usr/lib/lw/common.sh; . /usr/lib/lw/link-records.sh; lw_link_boot'
lw_expect_eq "$(cat /tmp/lw-link.boot)" guard "cause of the boot that follows"

# R146: an image with the bot leaves the mark of its message, with the minutes and the boot that put back
guard_setup
: >"$T/events"
guard_bot_on
expect_g 0 'lw-guard: armed for 2 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start 2
tick 130
wait_for 12 reboot_seen || lw_fail "no restart after the deadline"
sleep 1
lw_expect_eq "$(sed -n 's/^kind=//p' "$GD/mark")|$(sed -n 's/^min=//p' "$GD/mark")|$(sed -n 's/^boot=//p' "$GD/mark")" "deadline|2|boot-0" "mark of the bot's message"
# a later start keeps it (R146)
expect_g 0 'lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start 5
[ -f "$GD/mark" ] || lw_fail "start deleted the mark"
echo ok

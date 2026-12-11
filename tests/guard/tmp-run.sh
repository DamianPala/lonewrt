# The script runs from a file in /tmp with only LW_GUARD_DIR changed, on the image's own /usr/lib/lw/*.sh: the
# way to try it on a router that has an older image (release 0.12.3) before the guard is in one. Start, the
# countdown and putting back work with the state in /tmp, and nothing under /root is written.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup
cp /usr/sbin/lw-guard /tmp/lw-guard-try
chmod 755 /tmp/lw-guard-try
export LW_GUARD_DIR=/tmp/lwg-state
GD=/tmp/lwg-state
rm -rf /root/lw-guard
echo before >/etc/config/guard-a
mkdir -p /tmp/lwg-state
/tmp/lw-guard-try start 1 >"$T/out" 2>&1 || lw_fail "start: $(cat "$T/out")"
lw_expect_eq "$(cat "$T/out")" 'lw-guard: armed for 1 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' "start from /tmp"
[ -f /tmp/lwg-state/state ] && [ -f /tmp/lwg-state/snapshot.tar.gz ] || lw_fail "no state in /tmp/lwg-state"
[ ! -e /root/lw-guard ] || lw_fail "something was written under /root"
# the countdown is the script from /tmp, and the snapshot does not hold the state directory
countdown_alive || lw_fail "no countdown"
lw_expect_eq "$(tar -tzf /tmp/lwg-state/snapshot.tar.gz | grep '^tmp/')" tmp/lwg-state/manifest "what the snapshot holds of /tmp"
echo after >/etc/config/guard-a
echo added >/etc/config/guard-added
tick 70
wait_for 12 reboot_seen || lw_fail "no restart after the deadline"
sleep 1
lw_expect_eq "$(cat /etc/config/guard-a)" before "the file put back"
[ ! -e /etc/config/guard-added ] || lw_fail "the added file stays"
[ ! -e /root/lw-guard ] || lw_fail "something was written under /root at putting back"
# ok and undo from /tmp too
/tmp/lw-guard-try start 5 >/dev/null
SSH_CONNECTION=$CONN_B /tmp/lw-guard-try ok >/dev/null
[ ! -e /tmp/lwg-state/state ] || lw_fail "the record stays after ok"
echo ok

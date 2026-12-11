# R148b/D476: a real SMS publishes its hold, then waits for a live ladder to finish.
. /fw/tests/lib.sh
. /fw/tests/notify/helpers.inc
notify_setup 7.50
admins_set +48000000001
remote_on
passes 3
sh -c '
    : >"$LW_TEST/cycle-ready"
    while [ ! -f /etc/lw-data/off ]; do /bin/sleep 1; done
    /bin/sleep 2
    echo cycle-ended >>"$LW_TEST/events"
' wwan-recover &
cycle=$!
trap 'kill "$cycle" 2>/dev/null || :; wait "$cycle" 2>/dev/null || :' EXIT
while [ ! -e "$T/cycle-ready" ]; do /bin/sleep 1; done
ln -s "$cycle:$cycle:1000" /tmp/wwan-recover.lock
: >"$T/events"
sms_cmd +48000000001 'data off'
wait "$cycle"
lw_expect_eq "$(head -n 2 "$T/events")" 'cycle-ended
ifdown wwan' 'SMS waits before ifdown'
rm -f /tmp/wwan-recover.lock

# The bound uses the real lock predicate; only the sleep boundary is accelerated.
sh -c ': >"$LW_TEST/cycle-ready2"; while [ ! -e "$LW_TEST/cycle-release" ]; do /bin/sleep 1; done' wwan-recover &
cycle=$!
while [ ! -e "$T/cycle-ready2" ]; do /bin/sleep 1; done
ln -s "$cycle:$cycle:1000" /tmp/wwan-recover.lock
rc=0
sh -c '
    NT_RUN=/tmp/lw-notify
    . /usr/lib/lw/common.sh
    . /usr/lib/lw/remote.sh
    sleep() { echo "$1" >>"$LW_TEST/data-waits"; }
    rs_data_wait
' || rc=$?
lw_expect_eq "$rc" 1 'wait gives up'
lw_expect_eq "$(wc -l <"$T/data-waits" | tr -d ' ')" 40 '40 waits'
lw_expect_eq "$(grep -cx 1 "$T/data-waits")" 40 'each wait takes one second'
: >"$T/cycle-release"
wait "$cycle"
rm -f /tmp/wwan-recover.lock
trap - EXIT
echo ok

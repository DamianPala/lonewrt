# R124b, R34a: what waited for the internet goes out when a backup network works, as it does when wwan
# comes up: the hotplug of the backup interface `lwbackup` gives the queue an immediate send attempt once
# the join has completed (the marker hotplug-active, B2) and the network is not being left. A join that
# is still on trial, a network being left and other events do nothing. The pass of the service sends
# the queue too while a backup network is in use, with no check of cellular in between.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''
passes 2

RUN=/var/run/lw-wifi-backup
hook() { ACTION=$1 INTERFACE=$2 sh /etc/hotplug.d/iface/95-lw-notify; }
# wait_sent N: at most 10 s for N messages
wait_sent() {
    _i=0
    while [ "$(sent)" -lt "$1" ] && [ "$_i" -lt 10 ]; do
        sleep 1
        _i=$((_i + 1))
    done
}

echo down >"$G/net"
sms_in 0 +38200000001 '11/07/26 12:00:00' 'waits for the backup network'
passes 3
expect_sent 0
lw_expect_eq "$(find /etc/lw-notify/queue -type f | wc -l)" 1 "one queued message"
echo up >"$G/net"

# the join is on trial: the hook does nothing
mkdir -p "$RUN"
calls=$(wc -l <"$G/calls")
hook ifup lwbackup
sleep 1
lw_expect_eq "$(wc -l <"$G/calls")" "$calls" "API calls on a trial join"
# the network is being left
: >"$RUN/hotplug-active"
: >"$RUN/withdrawing"
hook ifup lwbackup
sleep 1
lw_expect_eq "$(wc -l <"$G/calls")" "$calls" "API calls while the network is being left"
# the event of another interface or another action
rm -f "$RUN/withdrawing"
hook ifdown lwbackup
hook ifup lan
sleep 1
lw_expect_eq "$(wc -l <"$G/calls")" "$calls" "API calls after other events"
expect_sent 0

# the join has completed: the queue goes out at once, in the background
t0=$(date +%s)
hook ifup lwbackup
[ "$(elapsed_since "$t0")" -le 1 ] || lw_fail "the hook did not return at once"
wait_sent 1
expect_sent 1
expect_last 'waits for the backup network'

# the pass of the service also sends it, with a backup network in use and cellular silent
echo down >"$G/net"
sms_in 1 +38200000002 '11/07/26 12:05:00' 'second, sent by a pass'
passes 2
expect_sent 1
printf 'time=%s\nresult=offline\nnetwork=LTE\nradio=unknown\nbackup=43616665\nbackup_since=%s\ndown_since=%s\ndown_ntp=1\n' \
    "$(cat "$T/wall")" "$(cat "$T/wall")" "$(cat "$T/wall")" >/tmp/lw-link.status
echo up >"$G/net"
passes 3
# the message waiting and the one about the backup network (R127), nothing else
expect_sent 3
lw_expect_eq "$(grep -l 'second, sent by a pass' "$G"/sent/*.text | wc -l | tr -d ' ')" 1 "the waiting message"
lw_expect_eq "$(grep -l 'Internet via backup Wi-Fi' "$G"/sent/*.text | wc -l | tr -d ' ')" 1 "the backup message"
echo ok

# R104u: a Tailscale message that is queued but whose mark could not be written (a full overlay in the
# service) is queued once, not at every pass, and not again after it was sent; the mark is tried
# again after an hour, and when it goes through the event is done. A later round of the same event
# (the service lists it as due again) is queued again.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
export LW_NOTIFY_TS_MARK_BACKOFF=3600
notify_setup ''
ts_on
ts_state added
passes 2

ts_due added
touch "$T/ts/mark_fail"
# the message goes out at the first pass, and the service cannot mark it
pass
expect_sent 1
case $(last_text) in *'added'* | *'Added'* | *'is on Tailscale'*) ;; *) lw_fail "not the added message: $(last_text)" ;; esac
lw_expect_eq "$(ts_marked)" "" "nothing is marked while the write fails"
# 100 passes of 15 s: still the one message
i=0
while [ "$i" -lt 100 ]; do
    lw_uptime_add 14
    pass
    i=$((i + 1))
done
expect_sent 1
lw_expect_eq "$(find /etc/lw-notify/queue -type f 2>/dev/null | wc -l | tr -d ' ')" 0 "the queue"
lw_expect_eq "$(wc -l <"$T/ts/mark_fail_calls" | tr -d ' ')" 1 "tries of the mark in the wait"

# an hour later the mark is tried again; with room it goes through and ends the event
rm -f "$T/ts/mark_fail"
lw_uptime_add 3600
pass
lw_expect_eq "$(ts_marked)" "added" "the mark after the wait"
expect_sent 1
ts_due
passes 5
expect_sent 1

# a later round of the event is a new message
ts_due added
pass
expect_sent 2
lw_expect_eq "$(ts_marked)" "added
added" "the second round is marked"

# a failed mark of an event the service no longer lists is forgotten: its next round is queued
touch "$T/ts/mark_fail"
ts_due added
pass
expect_sent 3
ts_due
pass
rm -f "$T/ts/mark_fail"
ts_due added
pass
expect_sent 4
echo ok

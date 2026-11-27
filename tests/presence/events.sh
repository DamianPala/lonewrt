# The alert events (SPEC R85 to R85d as revised): detected live while samples come in, with the Home
# set of the last full class computation (every other device is a guest), facts frozen, one stable
# key each, a queue on flash that survives a restart, only while the matching switch is 1, none in the
# first 3 days, the 22:00 to 06:00 hold until 09:00 with its cancellation.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

sw() {
    uci set lw_state.settings.alert_arrived="$1"
    uci set lw_state.settings.alert_empty="$2"
    uci commit lw_state
}
events() { cat /etc/lw-presence/events 2>/dev/null | cut -f1,2,4- || :; }
# the first slot of the history, then three quiet days: the plans start with a short TV-only stretch
# on day 0 and go on at day 4, so the first three days of recording are over
FIRST=5908020

pr_setup
sw 1 1
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 1 08:00 1 14:00
on $TV 1 08:00 1 14:00
on $GA:a 1 10:00 1 12:00
up 4 08:00 4 18:00
on $TV:a 4 08:00 4 18:00
on $GA:a 4 10:00 4 14:00
on $GL 4 10:00 4 14:00
EOF
# 4 10:00 is slot 5909292, 13:55 the last guest sample 5909339; nothing from the guest on day 1 (R85d)
lw_expect_eq "$(events)" "$FIRST-a-5909292	arrived	pending	1772787600	2	00:11:22:00:00:01
$FIRST-e-5909339	empty	pending	1772801700	0" "the arrival and the leaving, nothing on day 1"
# the created time of the arrival is when the third sample after the first came in (10:15 plus a minute)
lw_expect_eq "$(cut -f3 /etc/lw-presence/events | head -n 1)" 1772788560 "the arrival's creation time"
lw_expect_eq "$(lw-presence events | wc -l | tr -d ' ')" 2 "two events wait in the queue"

# marked as sent: no longer pending, not queued again
lw-presence event-sent "$FIRST-a-5909292"
lw_expect_eq "$(lw-presence events | cut -f1,2)" "$FIRST-e-5909339	empty" "one event left after a send"
lw_expect_eq "$(grep -c "$FIRST-a-5909292.*sent" /etc/lw-presence/events)" 1 "the sent event is kept, marked"

# a restart in the middle of an event: the queue stays, nothing is made twice (the key is the same)
lw-presence flush
rm -r /tmp/lw-presence
pr_ap wlan0 "$TV:100"
pr_at 4 14 30
lw-presence sample
pr_at 4 14 35
lw-presence sample
lw_expect_eq "$(grep -c . /etc/lw-presence/events)" 2 "no event twice after a restart"
lw_expect_eq "$(lw-presence events | cut -f1)" "$FIRST-e-5909339" "the queue after the restart"

# a switch that is off makes no event, and none is made later for what happened meanwhile (R85b)
pr_setup
sw 0 1
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 08:00 4 18:00
on $TV 4 08:00 4 18:00
on $GA:a 4 10:00 4 14:00
EOF
lw_expect_eq "$(events | cut -f2)" "empty" "only the leaving while the arrival switch is off"
pr_setup
sw 0 0
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 08:00 4 18:00
on $TV 4 08:00 4 18:00
on $GA:a 4 10:00 4 14:00
EOF
[ ! -s /etc/lw-presence/events ] || lw_fail "events with both switches off: $(cat /etc/lw-presence/events)"
sw 1 1
pr_load <<EOF
up 4 18:00 4 20:00
on $TV 4 18:00 4 20:00
EOF
[ ! -s /etc/lw-presence/events ] || lw_fail "an old leaving reported after the switch came on: $(cat /etc/lw-presence/events)"

# the night hold (R85b): a last phone that leaves at 22:55 is reported at 09:00 the next day, as
# "held"; a phone that comes back before 09:00 cancels it, and the later leaving is the event
pr_setup
sw 1 1
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 5 20:00 6 12:00
on $TV 5 20:00 6 12:00
on $GB:a 5 20:00 5 23:00
EOF
lw_expect_eq "$(events)" "$FIRST-e-5909735	empty	pending	1772920500	1" "a night leaving is held to 09:00"
lw_expect_eq "$(cut -f3 /etc/lw-presence/events)" 1772956860 "and created at 09:01"

pr_setup
sw 1 1
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 5 20:00 6 12:00
on $TV 5 20:00 6 12:00
on $GB:a 5 20:00 5 23:00
on $GB:a 6 03:00 6 04:00
EOF
lw_expect_eq "$(events)" "$FIRST-e-5909795	empty	pending	1772938500	1" "the leaving after the phone came back at night is the event"
lw_expect_eq "$(grep -c . /etc/lw-presence/events)" 1 "no event for the cancelled leaving"

# R85b: the hold ends at the first sample at or after 09:00. With the 09:00 sample missing, a guest
# who is there at the 09:05 sample cancels the report as one at 09:00 would; none there, it is sent
pr_setup
sw 1 1
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 5 20:00 6 09:00
on $TV 5 20:00 6 09:00
on $GB:a 5 20:00 5 23:00
up 6 09:05 6 12:00
on $TV 6 09:05 6 12:00
on $GB:a 6 09:05 6 09:20
EOF
[ ! -s /etc/lw-presence/events ] || lw_fail "a guest at the first sample after 09:00 did not cancel the held report: $(events)"
pr_setup
sw 1 1
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 5 20:00 6 09:00
on $TV 5 20:00 6 09:00
on $GB:a 5 20:00 5 23:00
up 6 09:05 6 12:00
on $TV 6 09:05 6 12:00
EOF
lw_expect_eq "$(events)" "$FIRST-e-5909735	empty	pending	1772920500	1" "no guest at the first sample after 09:00: the held report is sent"

# R85b, R85i: the hold ends at the first sample after 09:00 even when that is at noon, with no guest in
# it, and the hour of R85i counts from that sample: the alert goes out then. A report that is only
# detected more than 1 h after that sample (the switch was off, a replay) still expires
pr_setup
sw 1 1
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 5 20:00 6 09:00
on $TV 5 20:00 6 09:00
on $GB:a 5 20:00 5 23:00
up 6 12:00 6 12:05
on $TV 6 12:00 6 12:05
EOF
lw_expect_eq "$(events)" "$FIRST-e-5909735	empty	pending	1772920500	1" "the first sample after 09:00 is at noon: the held report is sent"
pr_setup
sw 1 0
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 5 20:00 6 09:00
on $TV 5 20:00 6 09:00
on $GB:a 5 20:00 5 23:00
up 6 12:00 6 12:05
on $TV 6 12:00 6 12:05
EOF
sw 1 1
pr_load <<EOF
up 6 13:30 6 13:35
on $TV 6 13:30 6 13:35
EOF
[ ! -s /etc/lw-presence/events ] || lw_fail "a report detected 90 min after the hold ended was sent: $(events)"

# the Home set the live check uses (every device not in it is a guest) is the class table of the cache:
# made at the first event pass, at a class setting change and when the history on flash changes (the
# 6-hour write); a setting written behind its back is picked up by the next pass (its key changes)
tab() { grep '^K' /tmp/lw-presence/cache/k | cut -d' ' -f1-4 | sort | tr '\n' ';'; }
pr_setup
sw 1 1
pr_load_ram <<PLAN
up 0 00:00 0 01:00
on $TV 0 00:00 0 01:00
PLAN
[ -f /tmp/lw-presence/cache/k ] || lw_fail "no class table after the first event pass"
lw_expect_eq "$(tab)" "" "nothing on flash yet: an empty table"
lw-presence flush
lw_expect_eq "$(tab)" "" "a write alone changes the table of no pass or read"
pr_load_ram <<PLAN
up 0 01:00 0 02:00
on $TV 0 01:00 0 02:00
PLAN
lw_expect_eq "$(tab)" "K $TV g a;" "the next pass: the TV with no evidence is a guest"
lw-presence class "$TV" home
lw_expect_eq "$(tab)" "K $TV h h;" "the table after a class setting change"
echo "$GL home" >>/etc/lw-presence/classes
pr_load_ram <<PLAN
up 0 02:00 0 05:00
on $TV 0 02:00 0 05:00
on $GL 0 02:00 0 05:00
PLAN
lw_expect_eq "$(tab)" "K $TV h h;" "a device that is not on flash yet is not in the table"
lw-presence flush
pr_load_ram <<PLAN
up 0 05:00 0 06:00
on $TV 0 05:00 0 06:00
on $GL 0 05:00 0 06:00
PLAN
lw_expect_eq "$(tab)" "K $TV h h;K $GL h h;" "both after the write that put them on flash, the setting written by hand too"

# R85: no event is detected while the image has no Telegram keys
pr_setup
sw 1 1
uci delete lonewrt.notify.token
uci commit lonewrt
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 08:00 4 18:00
on $TV 4 08:00 4 18:00
on $GA:a 4 10:00 4 14:00
EOF
[ ! -s /etc/lw-presence/events ] || lw_fail "events without Telegram keys: $(cat /etc/lw-presence/events)"
uci set lonewrt.notify.token=111111:made-up-token
uci commit lonewrt

# the queue (R85c): a pending event is kept whatever its age, a sent one goes after 3 days; over 50
# pending the oldest go with one syslog line
pr_setup
mkdir -p /etc/lw-presence
{
    printf 'old-pending\tarrived\t1000\tpending\t1000\t1\t-\n'
    printf 'old-sent\tarrived\t1000\tsent\t1000\t1\t-\n'
    printf 'new-sent\tempty\t%s\tsent\t1\t0\n' "$((PR_E0 + 60))"
} >/etc/lw-presence/events
pr_load <<EOF
up 0 00:00 0 00:10
on $TV 0 00:00 0 00:10
EOF
lw_expect_eq "$(cut -f1 /etc/lw-presence/events | tr '\n' ' ')" "old-pending new-sent " "an old pending event stays, an old sent one goes"
rm /etc/lw-presence/events
i=1
while [ $i -le 50 ]; do
    printf 'p%s\tarrived\t%s\tpending\t1\t1\t-\n' "$i" "$((PR_E0 + i))" >>/etc/lw-presence/events
    i=$((i + 1))
done
sw 1 1
lw-presence class "$TV" home
: >"$T/syslog"
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 08:00 4 18:00
on $TV 4 08:00 4 18:00
on $GA:a 4 10:00 4 14:00
EOF
lw_expect_eq "$(grep -c pending /etc/lw-presence/events)" 50 "50 events wait at most"
lw_expect_eq "$(grep -c -e '^p1	' -e '^p2	' /etc/lw-presence/events)" 0 "the two oldest went for the two new ones"
lw_expect_eq "$(grep -c '^p3	' /etc/lw-presence/events)" 1 "the third stays"
lw_expect_eq "$(grep -c -e '-a-' -e '-e-' /etc/lw-presence/events)" 2 "the new events are in"
lw_expect_eq "$(grep -c 'alerts waiting' "$T/syslog")" 2 "one syslog line each time events were dropped (the arrival, the leaving)"

# an arrival needs phones that were not there in the 12 h before (R85a), and no other guest device:
# the same phone back after 3 h is no new arrival, and a second phone joining a guest is none either
pr_setup
sw 1 1
lw-presence class "$TV" home
pr_load <<PLAN
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 07:00 4 20:00
on $TV 4 07:00 4 20:00
on $GA:a 4 08:00 4 09:00
on $GA:a 4 12:00 4 13:00
on $GB:a 4 16:00 4 18:00
on $GC:a 4 16:30 4 18:00
PLAN
lw_expect_eq "$(grep -c arrived /etc/lw-presence/events)" 2 "an arrival for the first phone, and for the new one at 16:00 (not for the one back after 3 h, nor for the second phone)"
lw_expect_eq "$(grep arrived /etc/lw-presence/events | cut -f5 | tr '\n' ' ')" "$(($(pr_s 4 8 0) * 300)) $(($(pr_s 4 16 0) * 300)) " "the arrivals' times"
# a stay shorter than the 15 minutes of an arrival makes no arrival and no leaving
pr_setup
sw 1 1
lw-presence class "$TV" home
pr_load <<PLAN
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 07:00 4 12:00
on $TV 4 07:00 4 12:00
on $GA:a 4 08:00 4 08:10
PLAN
[ ! -s /etc/lw-presence/events ] || lw_fail "events for a 10 minute passer-by: $(cat /etc/lw-presence/events)"

# a day out during a stay: one "Flat empty again" at the leaving, and no arrival when the same phone
# comes back 4 h later (it was there in the 12 h before, R85a)
pr_setup
sw 1 1
lw-presence class "$TV" home
pr_load <<PLAN
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 07:00 4 20:00
on $TV 4 07:00 4 20:00
on $GA:a 4 08:00 4 12:00
on $GA:a 4 16:00 4 20:00
PLAN
lw_expect_eq "$(cut -f2 /etc/lw-presence/events | tr '\n' ' ')" "arrived empty " "the arrival, the leaving, nothing when it came back"

# no event for a transition in the first 3 days, also when its night hold ends after them: the phone
# arrives at 20:00 on the third day, leaves at 23:00, and the 09:00 report would be on the fourth
pr_setup
sw 1 1
lw-presence class "$TV" home
pr_load <<PLAN
up 0 00:00 3 12:00
on $TV 0 00:00 3 12:00
on $GA:a 2 20:00 2 23:00
PLAN
[ ! -s /etc/lw-presence/events ] || lw_fail "an event for a transition in the first 3 days: $(cat /etc/lw-presence/events)"

# no event from a class setting change: the TV is a guest to the router when it appears on the fifth
# day and the arrival is reported; set to Home, it is no guest, so its leaving is no departure
pr_setup
sw 1 1
pr_load <<PLAN
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 07:00 4 09:30
on $TV 4 08:00 4 09:30
PLAN
lw_expect_eq "$(cut -f2 /etc/lw-presence/events | tr '\n' ' ')" "arrived " "the TV's arrival"
lw-presence class "$TV" home
pr_load <<PLAN
up 4 09:30 4 14:00
on $TV 4 09:30 4 11:00
PLAN
lw_expect_eq "$(cut -f2 /etc/lw-presence/events | tr '\n' ' ')" "arrived " "no leaving after the TV was set to Home"

# R79b: a setting wins at once, also for a device that is not in the class table yet (it came after
# the last write): the laptop set to Home before it is noticed gives no arrival
pr_setup
sw 1 1
lw-presence class "$TV" home
pr_load <<PLAN
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 07:00 4 08:00
on $TV 4 07:00 4 08:00
PLAN
lw-presence class "$GL" home
pr_load_ram <<PLAN
up 4 08:00 4 09:00
on $TV 4 08:00 4 09:00
on $GL 4 08:05 4 09:00
PLAN
[ ! -s /etc/lw-presence/events ] || lw_fail "an event for a device set to Home after the table: $(events)"

# R85k: a sample that was not taken neither ends nor resets the 15 min of an arrival or the 30 min of
# a leaving; the wait counts clock time over the samples there are, and the event comes at the first
# sample after the wait with the condition still true. day4 reads the `up` lines of day 4 on stdin:
# the TV is home and active all day, a guest's phone and laptop are there from 10:00 to 14:00 (the
# last guest sample is 13:55, slot 5909339)
day4() {
    pr_setup
    sw 1 1
    lw-presence class "$TV" home
    {
        cat <<PLAN
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
on $TV:a 4 08:00 4 18:00
on $GA:a 4 10:00 4 14:00
on $GL 4 10:00 4 14:00
PLAN
        cat
    } | pr_load
}
BOTH="$FIRST-a-5909292	arrived	pending	1772787600	2	00:11:22:00:00:01
$FIRST-e-5909339	empty	pending	1772801700	0"
created() { grep "^$FIRST-$1-" /etc/lw-presence/events | cut -f3; }

# one sample missing inside the 15 min of the arrival (10:10), and one inside the 30 min of the leaving
# (14:10)
day4 <<PLAN
up 4 08:00 4 10:10
up 4 10:15 4 14:10
up 4 14:15 4 18:00
PLAN
lw_expect_eq "$(events)" "$BOTH" "one missing sample in each wait"
lw_expect_eq "$(created a)" 1772788560 "the arrival at the sample of 10:15 as before"
lw_expect_eq "$(created e)" 1772803560 "the leaving at the sample of 14:25 as before"
# the sample that ends the wait is the missing one: the event comes at the next sample (10:20, 14:30)
day4 <<PLAN
up 4 08:00 4 10:15
up 4 10:20 4 14:25
up 4 14:30 4 18:00
PLAN
lw_expect_eq "$(events)" "$BOTH" "the sample that ends each wait missing"
lw_expect_eq "$(created a)" 1772788860 "the arrival at the first sample after the wait"
lw_expect_eq "$(created e)" 1772803860 "the leaving at the first sample after the wait"
# several in a row, the second guest sample among them
day4 <<PLAN
up 4 08:00 4 10:05
up 4 10:20 4 14:05
up 4 14:30 4 18:00
PLAN
lw_expect_eq "$(events)" "$BOTH" "several missing samples in each wait"
# the sample right before the first guest sample missing (09:55): the flat is known to be empty from
# the sample before it, so the arrival still comes; a sample without a guest more than 12 h before
# (K_NEW) does not show that the phones are new, so after such a break there is no arrival
day4 <<PLAN
up 4 08:00 4 09:55
up 4 10:00 4 18:00
PLAN
lw_expect_eq "$(events)" "$BOTH" "the sample right before the arrival missing"
day4 <<PLAN
up 4 10:00 4 18:00
PLAN
lw_expect_eq "$(events | cut -f2 | tr '\n' ' ')" "empty " "no arrival after a break of more than 12 h"
# the sample that ends the arrival's wait missing and a third new phone at the next one (10:20): the
# facts are those of the sample at which the arrival comes (R85f), so three phones
day4 <<PLAN
up 4 08:00 4 10:15
up 4 10:20 4 18:00
on $GB 4 10:20 4 14:00
PLAN
lw_expect_eq "$(events | head -n 1 | cut -f5)" 3 "the phones of the sample that ends the wait"

# a break of more than an hour after the wait ended gives no event for it (R85i): the router was off
# from 10:10 to 11:30 and from 14:05 to 15:45
day4 <<PLAN
up 4 08:00 4 10:10
up 4 11:30 4 14:05
up 4 15:45 4 18:00
PLAN
lw_expect_eq "$(events | cut -f2 | tr '\n' ' ')" "" "no event for a wait that ended in a break of more than an hour"
# the same with the break after the wait began only: the arrival is late, the leaving is not
day4 <<PLAN
up 4 08:00 4 10:10
up 4 11:30 4 18:00
PLAN
lw_expect_eq "$(events | cut -f2 | tr '\n' ' ')" "empty " "no late arrival, the leaving after a stay across the break"

# a phone that passes after the leaving, within the 30 min, cancels it (it is a guest sample), and a
# short guest run gives no leaving of its own (R85b)
day4 <<PLAN
up 4 08:00 4 18:00
on $GB 4 14:10 4 14:15
PLAN
lw_expect_eq "$(events | cut -f2 | tr '\n' ' ')" "arrived " "a passer-by after the leaving"

# a restart in the middle of a wait, one sample lost to it: the history is written at the clean stop,
# the sample of the minute of the restart is not taken, and the wait goes on after it; each event
# comes once with the facts of the first sample (day 4 up to the stop is the first part)
body() {
    cat <<PLAN
on $TV:a 4 08:00 4 18:00
on $GA:a 4 10:00 4 14:00
on $GL 4 10:00 4 14:00
PLAN
}
restart_at() {
    pr_setup
    sw 1 1
    lw-presence class "$TV" home
    {
        printf 'up 0 00:00 0 02:00\non %s 0 00:00 0 02:00\n' "$TV"
        body
        echo "up 4 08:00 4 $1"
    } | pr_load
    rm -r /tmp/lw-presence
    { body; echo "up 4 $2 4 18:00"; } | pr_load_ram
}
restart_at 10:10 10:15
lw_expect_eq "$(events)" "$BOTH" "a restart 5 min into the arrival's wait, the sample of 10:10 lost"
lw_expect_eq "$(grep -c . /etc/lw-presence/events)" 2 "each event once after that restart"
restart_at 14:10 14:15
lw_expect_eq "$(events)" "$BOTH" "a restart 15 min into the leaving's wait, the sample of 14:10 lost"
lw_expect_eq "$(grep -c . /etc/lw-presence/events)" 2 "each event once after that restart too"
# the restart takes more than an hour: the wait ended in it, so no event for it (R85i)
restart_at 10:10 11:30
lw_expect_eq "$(events | cut -f2 | tr '\n' ' ')" "empty " "no arrival when the restart lasted past the hour after its wait"

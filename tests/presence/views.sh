# The query views (SPEC R80 to R82a, R83d, R86d, R87a to R87f): the hour levels of R80, the day states
# of R82, the no-data hours merged (R82a), the day rows of R80a, the state now, the night counts.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

colon() { echo "$1" | sed 's/../&:/g; s/:$//'; }

# R82 scenario: no power from the 4th 22:00 to the 6th 07:30 (day 2 22:00 to day 4 07:30), no guest:
# the 5th has stripes, the 4th and the 6th are empty, the no-data hours are one run
pr_setup
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 2 22:00
up 4 07:30 8 00:00
on $TV 0 00:00 2 22:00
on $TV 4 07:30 8 00:00
EOF
pr_at 8 0 0
cal=$(pr_q calendar 2026-03)
pr_expect_has "$cal" '^D	2026-03-04	empty$' "day with the last evening hours missing"
pr_expect_has "$cal" '^D	2026-03-05	nodata$' "the day with no sample"
pr_expect_has "$cal" '^D	2026-03-06	empty$' "the day with the morning missing"
lw_expect_eq "$(pr_q gaps)" "G	2026-03-04 22	2026-03-06 06	33" "the no-data hours are one run, 22 to the end of 06"
lw_expect_eq "$(pr_q gaps 2026-03-05)" "G	2026-03-05 00	2026-03-05 23	24" "limited to a day"
lw_expect_eq "$(pr_q gaps 2026-03-05 2026-03-06)" "G	2026-03-05 00	2026-03-06 06	31" "limited to two days"
lw_expect_eq "$(pr_q gaps 2026-03-07)" "" "no gap on a day with samples"
# a day with exactly half of its samples is not no data (R82: more than half missing)
pr_setup
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 12:00
up 1 00:00 2 00:00
on $TV 0 00:00 0 12:00
on $TV 1 00:00 2 00:00
EOF
pr_at 2 0 0
pr_expect_has "$(pr_q calendar 2026-03)" '^D	2026-03-02	empty$' "exactly half missing"
pr_setup
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 11:55
up 1 00:00 2 00:00
on $TV 0 00:00 0 11:55
EOF
pr_at 2 0 0
pr_expect_has "$(pr_q calendar 2026-03)" '^D	2026-03-02	nodata$' "one sample over half missing"
# today counts the samples due so far (R82)
pr_setup
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 06:00
on $TV 0 00:00 0 06:00
EOF
pr_at 0 6 0
pr_expect_has "$(pr_q calendar 2026-03)" '^D	2026-03-02	empty$' "today: all the due samples are there"
pr_expect_has "$(pr_q calendar 2026-03)" '^D	2026-03-03	future$' "a day to come"
pr_expect_has "$(pr_q calendar 2026-04)" '^M	2026-04	0	0	0	2026-03	-$' "a month without samples, its neighbour"

# the hour levels of R80 on day 4 (2026-03-06): quiet, 1 to 3 / 4 to 6 / 7 to 9 / 10 to 12 active
# samples, empty, no data; hours after the current one have no colour (R80b)
pr_setup
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 4 05:00
up 4 06:00 4 20:00
on $TV 0 00:00 4 05:00
on $TV 4 06:00 4 20:00
on $GA 4 10:00 4 11:00
on $TV:a 4 11:00 4 11:15
on $TV:a 4 12:00 4 12:20
on $TV:a 4 13:00 4 13:35
on $TV:a 4 14:00 4 14:50
on $TV:a 4 15:00 4 16:00
EOF
pr_at 4 19 0
row=$(pr_q hours 1 | sed -n '/^H/p')
lw_expect_eq "$row" "H	2026-03-06	eeeeeneeeeq12344eeee----" "hour levels"
lw_expect_eq "$(pr_q hours 1 | sed -n '/^W/p')" "W	2026-03-06	2026-03-06" "the range of the hour grid"

# the day view (R86d, R80a): the flat row, then the devices of that day, guests first and each group
# by active samples; names: the owner's name before the DHCP name before the unknown one
pr_setup
mkdir -p /etc/lw-notify
printf '%s\t%s\n' "$(colon "$GB")" "Anna's phone" >/etc/lw-notify/devnames
printf '1900000000 %s 192.168.1.20 tvroom *\n1900000000 %s 192.168.1.21 * *\n' "$(colon "$TV")" "$(colon "$GA")" >/tmp/dhcp.leases
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
on $TV:a 5 20:00 5 21:00
on $GA 5 09:00 6 12:00
on $GB:a 5 10:00 5 12:00
on $GB 5 12:00 5 14:00
on $GL:a 5 11:00 5 12:00
EOF
pr_at 8 0 0
day=$(pr_q day 2026-03-07)
lw_expect_eq "$day" "Y	2026-03-07	stay	2026-03-07 09:00	2026-03-08 11:55	stay	0
R	flat	-	eeeeeeeeeq44qqqqqqqq4qqq	0	
R	$(colon "$GB")	guest	eeeeeeeeee44qqeeeeeeeeee	24	Anna's phone
R	$(colon "$GL")	guest	eeeeeeeeeee4eeeeeeeeeeee	12	Unknown device (…00:01)
R	$(colon "$GA")	guest	eeeeeeeeeqqqqqqqqqqqqqqq	0	Unknown device (…00:01)
R	$(colon "$TV")	home	eeeeeeeeeeeeeeeeeeee4eee	12	tvroom" "the day view: flat row, guests by activity, then home; names"
day=$(pr_q day 2026-03-08)
lw_expect_eq "$(echo "$day" | head -n 1)" "Y	2026-03-08	stay	2026-03-07 09:00	2026-03-08 11:55	stay	1" "phones in the hour from 03:00"
lw_expect_eq "$(echo "$day" | sed -n 2p)" "R	flat	-	qqqqqqqqqqqqeeeeeeeeeeee	0	" "the flat row of the last day"
lw_expect_eq "$(pr_q day 2026-03-09 | head -n 1)" "Y	2026-03-09	empty				0" "an empty day"
rc=0
pr_q day tomorrow 2>/dev/null || rc=$?
lw_expect_eq "$rc" 2 "a bad day"
rc=0
pr_q frobnicate 2>/dev/null || rc=$?
lw_expect_eq "$rc" 2 "an unknown view"

# the state now (R87a): someone (since the arrival, phones, the home device that is active), empty
# (since the last guest sample), no data (the newest sample is older than 15 min)
pr_setup
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 3 00:00
on $TV 0 00:00 3 00:00
on $GA:a 2 08:00 3 00:00
on $GB 2 09:00 3 00:00
on $TV:a 2 20:00 3 00:00
EOF
pr_at 2 23 55
lw_expect_eq "$(pr_q now)" "N	someone	$(($(pr_s 2 8 0) * 300))	2026-03-04 08:00	2	$(($(pr_s 2 23 55) * 300))
A	$(colon "$TV")	Unknown device (…00:01)" "someone is there"
pr_now $((PR_E0 + 3 * 86400 - 300 + 900))
lw_expect_eq "$(pr_q now | head -n 1 | cut -f1-2)" "N	someone" "a newest sample 15 min old is still the state"
pr_now $((PR_E0 + 3 * 86400 - 300 + 901))
lw_expect_eq "$(pr_q now | cut -f1-2)" "N	nodata" "older than 15 min"
pr_setup
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 3 00:00
on $TV 0 00:00 3 00:00
on $GA:a 2 08:00 2 12:00
EOF
pr_at 2 23 55
lw_expect_eq "$(pr_q now | head -n 1)" "N	empty	$(($(pr_s 2 11 55) * 300))	2026-03-04 11:55	0	$(($(pr_s 2 23 55) * 300))" "empty since the end of the last guest sample"
pr_setup
lw_expect_eq "$(pr_q now | head -n 1 | cut -f1-2)" "N	nodata" "no history at all"

# the night counts of the last 12 months, and the busiest one (R87a)
pr_setup
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 10 00:00
on $TV 0 00:00 10 00:00
on $GA:a 3 10:00 6 10:00
EOF
pr_at 10 0 0
nights=$(pr_q nights)
lw_expect_eq "$(echo "$nights" | grep -c '^M')" 12 "twelve months"
lw_expect_eq "$(echo "$nights" | sed -n 1p)" "M	2025-04	0	0	0" "the oldest month listed"
lw_expect_eq "$(echo "$nights" | sed -n 12p)" "M	2026-03	3	1	1" "the month of the stay"
lw_expect_eq "$(echo "$nights" | sed -n 13p)" "B	2026-03	3" "the busiest month"

# the day the clock goes forward (2026-03-29, 23 h): its 276 samples are a whole day, the hour that
# does not exist has no colour, and no hour of it is a gap (R82, R82a)
pr_setup
lw-presence class "$TV" home
pr_load <<EOF
up 26 00:00 28 12:00
on $TV 26 00:00 28 12:00
EOF
pr_at 28 11 55
lw_expect_eq "$(pr_q hours 3 | sed -n '/^H	2026-03-29/p')" "H	2026-03-29	ee-eeeeeeeeeeeeeeeeeeeee" "the hour row of a 23-hour day"
pr_expect_has "$(pr_q calendar 2026-03)" '^D	2026-03-29	empty$' "the short day is not no data"
lw_expect_eq "$(pr_q gaps)" "" "no gap on the short day"

# the 25-hour day (2026-10-25, the clock goes back at 03:00): its 300 samples are a whole day, the hour
# that happens twice is one hour of the row, and no hour of it is a gap (R82, R82a)
pr_setup
lw-presence class "$TV" home
OCT0=5975976   # 2026-10-24 00:00 CEST
pr_range "$OCT0" $((OCT0 + 875)) "$TV:p" | pr_feed
lw-presence flush
pr_now $(((OCT0 + 876) * 300 + 60))
pr_expect_has "$(pr_q calendar 2026-10)" '^D	2026-10-25	empty$' "the long day is not no data"
lw_expect_eq "$(pr_q hours 3 | sed -n '/^H	2026-10-25/p')" "H	2026-10-25	eeeeeeeeeeeeeeeeeeeeeeee" "the hour row of a 25-hour day"
lw_expect_eq "$(pr_q gaps)" "" "no gap on the long day"
lw_expect_eq "$(pr_q day 2026-10-25 | sed -n 2p)" "R	flat	-	eeeeeeeeeeeeeeeeeeeeeeee	0	" "the flat row of the long day"
lw_expect_eq "$(lw-presence status | tail -n 1 | cut -f4)" 876 "all 876 samples are valid"

# the arguments of every view are checked: a usage line on stderr and exit 2
pr_setup
bad() {
    rc=0
    err=$(lw-presence query "$@" 2>&1 >/dev/null) || rc=$?
    lw_expect_eq "$rc" 2 "bad arguments: $*"
    pr_expect_has "$err" '^(usage: lw-presence query |lw-presence: unknown view)' "the usage line for: $*"
}
bad calendar abc
bad calendar 2026-13
bad calendar 2026-00
bad calendar 2026-3
bad calendar 2026-03 0
bad calendar 2026-03 25
bad calendar 2026-03 x
bad calendar "" 3
bad calendar 2026-03 2 3
bad stays abc
bad stays 2026-13
bad stays 5 6
bad hours 0
bad hours 367
bad hours abc
bad hours 1 2
bad gaps 2026-3-1
bad gaps abc
bad gaps 2026-03-01 abc
bad gaps "" 2026-03-01
bad day
bad day 2026-03-32
bad day 2026-13-01
bad day 2026-03-01 x
bad now x
bad nights x
bad status x
bad classes x
bad classes 1 2
bad csv
bad csv stays
bad multi
bad multi day:2026-03-01
bad multi csv:stays
bad multi calendar:abc
bad multi calendar:2026-03:0
bad multi frobnicate
bad multi now x
# and the ones that are fine
for ok in "calendar" "calendar 2026-12 24" "stays" "stays 0" "stays 2026-02" "hours 366" "gaps" "gaps 2026-03-01" "gaps 2026-03-01 2026-03-31" \
    "day 2026-03-01" "now" "nights" "status" "classes" "classes 0"; do
    # shellcheck disable=SC2086
    lw-presence query $ok >/dev/null || lw_fail "query $ok was refused"
done
lw-presence query multi now calendar:2026-03:2 gaps >/dev/null || lw_fail "a multi read was refused"

# Stays, short visits and day states (SPEC R80 to R82, R81a, R81b; D241, D246): the scenarios of the
# owner's review, written as plans of made-up devices (tests/presence/helpers.inc, pr_plan).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

# 2026-03-07 is day 5, 2026-03-08 day 6, 2026-03-09 day 7; the TV is a home device from the start
stays() { pr_q stays | cut -f2-6; }
class_of() { pr_q classes | awk -F'\t' -v m="$1" '$2 == m { print $6 }'; }

# a stay through an airplane-mode night: the phone is gone from 22:00 to 08:00, the laptop never
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
on $GA:a 5 10:00 5 22:00
on $GA:a 6 08:00 6 18:00
EOF
pr_at 8 0 0
lw_expect_eq "$(stays)" "stay	2026-03-07 10:00	2026-03-08 17:55	1	1" "stay with a night without the phone"

# a new MAC address after a night without phones: still the same stay (D241)
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
on $GA:a 5 10:00 5 22:00
on $GB:a 6 08:00 6 18:00
EOF
pr_at 8 0 0
lw_expect_eq "$(stays)" "stay	2026-03-07 10:00	2026-03-08 17:55	1	1" "a new phone after the night"

# the same with a gap of more than 12 h: two short visits, newest first
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
on $GA:a 5 10:00 5 12:00
on $GB:a 6 08:00 6 18:00
EOF
pr_at 8 0 0
lw_expect_eq "$(stays)" "visit	2026-03-08 08:00	2026-03-08 17:55	0	1
visit	2026-03-07 10:00	2026-03-07 11:55	0	1" "a gap over 12 h separates two visits"

# a same-day change of guests (R81a): the second phone is new and 5 h after the first, no 03:00 between
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
on $GA:a 5 10:00 5 11:00
on $GB:a 5 16:00 5 19:00
EOF
pr_at 8 0 0
lw_expect_eq "$(stays)" "visit	2026-03-07 16:00	2026-03-07 18:55	0	1
visit	2026-03-07 10:00	2026-03-07 10:55	0	1" "a same-day change of guests"

# a gap under 3 h is no change of guests whoever comes back
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
on $GA:a 5 10:00 5 11:00
on $GB:a 5 13:00 5 15:00
EOF
pr_at 8 0 0
lw_expect_eq "$(stays)" "visit	2026-03-07 10:00	2026-03-07 14:55	0	1" "a gap under 3 h"

# a gap over 3 h with the same phone coming back is the same visit
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
on $GA:a 5 10:00 5 11:00
on $GA:a 5 16:00 5 19:00
EOF
pr_at 8 0 0
lw_expect_eq "$(stays)" "visit	2026-03-07 10:00	2026-03-07 18:55	0	1" "the same phone after a long gap"

# a cleaner's one hour: a short visit, no stay, no night; the day is a visit day
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
on $CLEAN:a 5 10:00 5 11:00
EOF
pr_at 8 0 0
lw_expect_eq "$(stays)" "visit	2026-03-07 10:00	2026-03-07 10:55	0	1" "the cleaner's hour"
pr_expect_has "$(pr_q calendar 2026-03)" '^D	2026-03-07	visit$' "the cleaner's day state"
pr_expect_has "$(pr_q calendar 2026-03)" '^D	2026-03-06	empty$' "a day before"
pr_expect_has "$(pr_q calendar 2026-03)" '^M	2026-03	0	0	1	-	-$' "the month with no nights"

# the router off for a day: that day is no data (R82), the hours are a gap (R82a), neither is empty
pr_setup
pr_load <<EOF
up 0 00:00 4 00:00
up 5 00:00 8 00:00
on $TV 0 00:00 4 00:00
on $TV 5 00:00 8 00:00
EOF
pr_at 8 0 0
pr_expect_has "$(pr_q calendar 2026-03)" '^D	2026-03-06	nodata$' "the router-off day"
pr_expect_has "$(pr_q calendar 2026-03)" '^D	2026-03-05	empty$' "the day before it"
lw_expect_eq "$(pr_q gaps)" "G	2026-03-06 00	2026-03-06 23	24" "the gap of the day"
lw_expect_eq "$(pr_q hours 5 | sed -n '/^H	2026-03-06/p')" "H	2026-03-06	nnnnnnnnnnnnnnnnnnnnnnnn" "hour levels of the day"

# a stay across a night with the router off stays one stay (no sample is no evidence of leaving, D266)
pr_setup
pr_load <<EOF
up 0 00:00 5 23:00
up 6 07:00 8 00:00
on $TV 0 00:00 5 23:00
on $TV 6 07:00 8 00:00
on $GL 5 10:00 5 23:00
on $GL 6 07:00 6 12:00
EOF
pr_at 8 0 0
lw_expect_eq "$(stays)" "stay	2026-03-07 10:00	2026-03-08 11:55	1	1" "a stay across a gap"

# the month-long solo guest: a laptop with a factory address and phones with random ones (rotating);
# the laptop stays a guest (a reference device is there every day), and the whole month is one stay
pr_setup
{
    cat <<EOF
up 0 00:00 37 00:00
on $TV 0 00:00 37 00:00
on $GL 5 10:00 36 12:00
on $GA:a 5 10:00 12 08:00
on $GB:a 12 08:00 20 08:00
on $GC:a 20 08:00 36 12:00
EOF
} | pr_load
pr_at 37 0 0
lw_expect_eq "$(class_of "$(echo "$GL" | sed 's/../&:/g; s/:$//')")" guest "the laptop is a guest"
lw_expect_eq "$(class_of 00:11:22:00:00:01)" home "the TV is home"
lw_expect_eq "$(stays)" "stay	2026-03-07 10:00	2026-04-07 12:55	31	2" "the month-long guest (the slots run on, the zone changed its clock on 03-29)"
pr_expect_has "$(pr_q calendar 2026-03)" '^M	2026-03	24	1	1	-	2026-04$' "march nights"
pr_expect_has "$(pr_q calendar 2026-04)" '^M	2026-04	7	1	1	2026-03	-$' "april nights"

# the daylight-saving change (the last Sunday of March has 23 h): a stay across it counts its 03:00
pr_setup
pr_load <<EOF
up 0 00:00 28 00:00
on $TV 0 00:00 28 00:00
on $GA:a 25 18:00 27 12:00
EOF
pr_at 28 0 0
lw_expect_eq "$(stays)" "stay	2026-03-27 18:00	2026-03-29 12:55	2	1" "a stay across the change of clock (two 03:00, the day of 23 h has one)"

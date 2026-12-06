# Device classes (SPEC R79, R79b, R79c as revised by the owner's home-device rule): the default is
# guest, a home device needs evidence, the settings override, the classes view's columns.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

colon() { echo "$1" | sed 's/../&:/g; s/:$//'; }
# class_of MAC: the class column of the classes view
class_of() { pr_q classes 0 | awk -F'\t' -v m="$(colon "$1")" '$2 == m { print $6 }'; }

# the TV from the first sample, no guest in the first three days: home; the laptop is a guest
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
on $GL 5 10:00 6 10:00
EOF
pr_at 8 0 0
lw_expect_eq "$(class_of "$TV")" home "the TV before recording"
lw_expect_eq "$(class_of "$GL")" guest "a factory-address laptop of a guest"

# the columns of the view: mac name link setting class first last now always days, the class Auto
# gives and the setting the table was made with (R83j), the name without the owner's and the owner's name, empty here (R117)
line=$(pr_q classes 0 | awk -F'\t' -v m="$(colon "$TV")" '$2 == m')
lw_expect_eq "$line" "V	$(colon "$TV")	Unknown device (…00:01)	wifi	auto	home	$PR_E0	$((PR_E0 + 8 * 86400 - 300))	1	1	8	home	a	Unknown device (…00:01)	" \
    "the columns of the classes view"

# the TV with a guest from the first day on, and no empty stretch: a guest (no evidence of home)
pr_setup
pr_load <<EOF
up 0 00:00 12 00:00
on $TV 0 00:00 12 00:00
on $GA:a 0 00:00 12 00:00
EOF
pr_at 12 0 0
lw_expect_eq "$(class_of "$TV")" guest "a TV that was never alone"

# the TV installed while bookings follow each other: still a guest
pr_setup
pr_load <<EOF
up 0 00:00 21 00:00
on $TV 8 00:00 21 00:00
on $GA:a 5 10:00 13 10:00
on $GB:a 13 09:00 20 10:00
EOF
pr_at 21 0 0
lw_expect_eq "$(class_of "$TV")" guest "a TV installed during back-to-back bookings"

# the TV between two guest periods, with an empty stretch of 3 whole days or more next to a
# guest period on each side: home
pr_setup
pr_load <<EOF
up 0 00:00 12 00:00
on $TV 0 00:00 12 00:00
on $GA:a 0 00:00 3 00:00
on $GB:a 9 00:00 11 00:00
EOF
pr_at 12 0 0
lw_expect_eq "$(class_of "$TV")" home "a TV seen alone between two guest periods"

# with the second guest period missing the evidence is not complete
pr_setup
pr_load <<EOF
up 0 00:00 12 00:00
on $TV 0 00:00 12 00:00
on $GA:a 0 00:00 3 00:00
EOF
pr_at 12 0 0
lw_expect_eq "$(class_of "$TV")" guest "a TV with only one guest period next to its empty stretch"

# a device with a random address is a guest on Auto whatever it does (reference device)
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $GA 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
EOF
pr_at 8 0 0
lw_expect_eq "$(class_of "$GA")" guest "a random-address device that is always there"
# and the TV, with a reference device in its first three days, is no home device either
lw_expect_eq "$(class_of "$TV")" guest "no home evidence beside a reference device"

# a device that is there half of each day (its seen days) is a guest even when its first sample is the first one
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
on $HUB 0 00:00 0 12:00
on $HUB 1 00:00 1 12:00
on $HUB 2 00:00 2 12:00
on $HUB 3 00:00 3 12:00
on $HUB 4 00:00 4 12:00
on $HUB 5 00:00 5 12:00
EOF
pr_at 8 0 0
lw_expect_eq "$(class_of "$HUB")" guest "present half of the time"

# the settings (R79b): Home and Guest override, Auto goes back; written to flash only on a change
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
on $GL 5 10:00 6 10:00
EOF
pr_at 8 0 0
lw-presence class "$GL" home
lw_expect_eq "$(class_of "$GL")" home "the laptop set to Home"
lw-presence class "$(colon "$TV")" guest
lw_expect_eq "$(class_of "$TV")" guest "the TV set to Guest (a MAC with colons is accepted)"
lw_expect_eq "$(sort /etc/lw-presence/classes)" "$TV guest
$GL home" "the settings file"
pr_expect_has "$(pr_q classes 0)" "^V	$(colon "$TV")	.*	wifi	guest	guest	" "the setting column"
before=$(ls -l --full-time /etc/lw-presence/classes 2>/dev/null || ls -l /etc/lw-presence/classes)
sleep 1   # the listing shows whole seconds: a rewrite in the same second would pass unseen
lw-presence class "$GL" home
lw_expect_eq "$(ls -l --full-time /etc/lw-presence/classes 2>/dev/null || ls -l /etc/lw-presence/classes)" "$before" \
    "the same setting again leaves the file"
lw-presence class "$GL" auto
lw-presence class "$TV" auto
[ ! -e /etc/lw-presence/classes ] || lw_fail "the settings file stays with nothing in it: $(cat /etc/lw-presence/classes)"
lw_expect_eq "$(class_of "$TV")" home "the TV back on Auto"
lw_expect_eq "$(class_of "$GL")" guest "the laptop back on Auto"

# bad calls
rc=0
lw-presence class zz home 2>/dev/null || rc=$?
lw_expect_eq "$rc" 2 "a bad MAC"
rc=0
lw-presence class "$GL" maybe 2>/dev/null || rc=$?
lw_expect_eq "$rc" 2 "a bad class"

# --- the scenarios of R79 to R79c ---------------------------------------------------------------
cal() { pr_q calendar "$1"; }

# the TV from the first sample, read on day 1: a guest, the flat is "someone there" and the stay goes
# on; read on day 4, with nothing else seen: home, and those days are empty
pr_setup
pr_load <<EOF
up 0 00:00 1 00:00
on $TV 0 00:00 1 00:00
EOF
pr_at 1 0 0
lw_expect_eq "$(class_of "$TV")" guest "day 1: no evidence yet"
pr_expect_has "$(cal 2026-03)" '^D	2026-03-02	stay$' "day 1: someone there"
pr_expect_has "$(pr_q stays)" "^S	stay	2026-03-02 00:00		1	1	" "day 1: a stay that goes on"
pr_load <<EOF
up 1 00:00 4 00:00
on $TV 1 00:00 4 00:00
EOF
pr_at 4 0 0
lw_expect_eq "$(class_of "$TV")" home "day 4: three quiet days from the first sample"
pr_expect_has "$(cal 2026-03)" '^D	2026-03-02	empty$' "day 4: the first day is empty"
lw_expect_eq "$(pr_q stays)" "" "day 4: no stay"

# the TV installed while bookings follow each other, then 3 whole days alone and new guests: home from
# then on, and the days it was alone turn from "someone there" to empty
pr_setup
pr_load <<EOF
up 0 00:00 21 12:00
on $TV 8 00:00 21 12:00
on $GA:a 5 10:00 12 10:00
on $GB:a 12 09:00 18 10:00
EOF
pr_at 21 12 0
lw_expect_eq "$(class_of "$TV")" guest "alone for 2 days, still a guest"
pr_expect_has "$(cal 2026-03)" '^D	2026-03-21	stay$' "its alone day is a stay"
pr_load <<EOF
up 21 12:00 26 00:00
on $TV 21 12:00 26 00:00
on $GC:a 22 10:00 25 10:00
EOF
pr_at 26 0 0
lw_expect_eq "$(class_of "$TV")" home "new guests after 3 whole days alone"
pr_expect_has "$(cal 2026-03)" '^D	2026-03-21	empty$' "the alone day is empty now"
pr_expect_has "$(cal 2026-03)" '^D	2026-03-24	stay$' "the new guests' day is a stay"

# a guest's laptop alone at the start of recording: home (the known miss), then set to Guest: the stay is back
pr_setup
pr_load <<EOF
up 0 00:00 4 00:00
on $GL 0 00:00 4 00:00
EOF
pr_at 4 0 0
lw_expect_eq "$(class_of "$GL")" home "a laptop alone from the first sample"
pr_expect_has "$(cal 2026-03)" '^D	2026-03-03	empty$' "no stay while it is home"
lw-presence class "$GL" guest
lw_expect_eq "$(class_of "$GL")" guest "set to Guest"
pr_expect_has "$(cal 2026-03)" '^D	2026-03-03	stay$' "the stay is back"
lw_expect_eq "$(pr_q stays | wc -l | tr -d ' ')" 1 "one stay"

# a TV away for 10 days stays home: only the days it was seen count
pr_setup
pr_load <<EOF
up 0 00:00 19 00:00
on $TV 0 00:00 8 00:00
on $TV 18 00:00 19 00:00
EOF
pr_at 19 0 0
lw_expect_eq "$(class_of "$TV")" home "a TV that was away for 10 days"

# a TV that is home only by the observation of the start of recording turns guest once that month
# is deleted (the 365 days); the cap never deletes the current month
pr_setup
pr_load <<EOF
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
EOF
pr_at 8 0 0
lw_expect_eq "$(class_of "$TV")" home "home by the first days"
pr_at 404 0 0
pr_load <<EOF
up 400 00:00 404 00:00
on $TV 400 00:00 404 00:00
EOF
[ ! -e /etc/lw-presence/202603.gz ] || lw_fail "setup: the first month is still there"
lw_expect_eq "$(class_of "$TV")" guest "the first days are gone: no evidence left"

# a day with too few samples inside a run: 3 whole days alone between two guest periods are home
# evidence only when each has 90 % of its samples; one hour missing is fine, three are not
pr_setup
pr_load <<EOF
up 0 00:00 5 00:00
up 5 01:00 12 00:00
on $TV 0 00:00 12 00:00
on $GA:a 0 00:00 3 00:00
on $GB:a 9 00:00 11 00:00
EOF
pr_at 12 0 0
lw_expect_eq "$(class_of "$TV")" home "one hour of a day missing (8 %)"
pr_setup
pr_load <<EOF
up 0 00:00 5 00:00
up 5 03:00 7 00:00
up 7 03:00 12 00:00
on $TV 0 00:00 12 00:00
on $GA:a 0 00:00 3 00:00
on $GB:a 9 00:00 11 00:00
EOF
pr_at 12 0 0
lw_expect_eq "$(class_of "$TV")" guest "three hours of two days missing: no run of 3 whole days"

# a clock change inside the run (2026-03-29 has 23 hours): its days are whole days
pr_setup
pr_load <<EOF
up 0 00:00 33 00:00
on $TV 0 00:00 33 00:00
on $GA:a 0 00:00 26 00:00
on $GB:a 29 00:00 31 00:00
EOF
pr_at 33 0 0
lw_expect_eq "$(class_of "$TV")" home "3 whole days alone with a short day among them"

# R79b: a setting wins at once, also for a device that came after the last write (not in the table)
pr_setup
pr_load <<EOF2
up 0 00:00 8 00:00
on $TV 0 00:00 8 00:00
EOF2
pr_load_ram <<EOF2
up 8 00:00 8 02:00
on $GL 8 00:00 8 02:00
EOF2
pr_at 8 1 55
lw-presence class "$GL" home
pr_expect_has "$(pr_q classes 0)" "^V	$(colon "$GL")	.*	wifi	home	home	" "a setting on a device after the table"

# R79b: two calls of `class` at the same time never lose a setting: the read, change and rename of the
# file is under a lock. Twelve at once, each for another device
pr_setup
lw-presence class "$HUB" home
n=1
while [ $n -le 12 ]; do
    lw-presence class "$(printf '00aa00%06d' $n)" home &
    n=$((n + 1))
done
wait
lw_expect_eq "$(grep -c ' home$' /etc/lw-presence/classes)" 13 "twelve settings made at once and the earlier one are all stored"
# the same device set by two calls at once ends with one line
lw-presence class "$TV" home &
lw-presence class "$TV" guest &
wait
lw_expect_eq "$(grep -c "^$TV " /etc/lw-presence/classes)" 1 "one line for a device set twice at once"

# a writer waits for the lock a bounded time (LW_PRESENCE_CLASS_WAIT, 10 s by default), then exits
# non-zero with one line and writes nothing; once the lock is free it writes
pr_setup
lw-presence class "$HUB" home
export LW_PRESENCE_CLASS_WAIT=1
( flock -x 5; sleep 4 ) 5>/tmp/lw-presence/class.lock &
sleep 1
rc=0
out=$(lw-presence class "$TV" home 2>&1) || rc=$?
lw_expect_eq "$rc" 1 "a class call that cannot get the lock exits 1"
lw_expect_eq "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" 1 "with one line"
lw_expect_eq "$(grep -c "^$TV " /etc/lw-presence/classes)" 0 "and writes nothing"
wait
export LW_PRESENCE_CLASS_WAIT=6
( flock -x 5; sleep 2 ) 5>/tmp/lw-presence/class.lock &
sleep 1
lw-presence class "$TV" home || lw_fail "a class call that waited for the lock failed"
lw_expect_eq "$(grep -c "^$TV home" /etc/lw-presence/classes)" 1 "a class call that waits for the lock writes its setting"
wait
unset LW_PRESENCE_CLASS_WAIT

# R84c: `off` takes the class lock, so a change that waits for it cannot bring the settings back after
# the delete: the lock is held, `off` and a `class` wait for it, and nothing of presence is left
pr_setup
lw-presence on
lw-presence class "$HUB" home
( flock -x 5; sleep 3 ) 5>/tmp/lw-presence/class.lock &
sleep 1
lw-presence off &
lw-presence class "$TV" home 2>/dev/null &
wait
lw_expect_eq "$(uci -q get lw_state.settings.presence)" 0 "presence is off"
[ ! -e /etc/lw-presence ] || lw_fail "the data stand after off: $(ls /etc/lw-presence)"

# R136a, R136d, R136f: while a USSD walk holds the link repair (the file /var/run/lw-ussd/hold, `END TAIL` on
# the uptime clock, common.sh), and for the 2 min of its tail, the family check of wwan_soft makes no check
# and feeds the silence timer: wwan is not restarted for the break the walk causes, and the silence counts
# from the end of that time. A hold that is over (a walk that was killed), far ahead, damaged or a link
# holds nothing.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/watchcat/helpers.inc
. /fw/tests/watchcat/helpers.inc

HOLD=/var/run/lw-ussd/hold
hold_raw() {
    mkdir -p /var/run/lw-ussd
    printf '%s\n' "$1" >"$HOLD"
}

# the world of r14f-start-wait.sh: a silent IPv4 link, the clock at 1000, the checks 60 s apart taking 10 s
# each when they get no answer, the timer (120 s) running out in the check that ends at 1140
world() {
    wc_setup
    rm -rf /var/run/lw-ussd
    wc_clock 1000
}

# control: no hold, the restart at 1140
world
wc_run hook 1250
lw_expect_eq "$(wc_ifups)" 1140 "no hold: restart of wwan"

# a hold from 1000 to 1300, its tail to 1420: no check and no restart until the tail is over (R136a); the
# silence timer is fed up to the last round of the tail, so the restart comes a full period of the timer
# after that (R136f), never before the hold's end plus the period
world
hold_raw "1300 1420"
wc_run hook 1700
first=$(wc_ifups | head -n 1)
[ -n "$first" ] || lw_fail "R136f: wwan is never restarted after the hold, in $(wc_now) s"
[ "$first" -ge 1420 ] || lw_fail "R136a: wwan restarted at $first, inside the hold and its tail"
lw_expect_eq "$(awk '$1 < 1420' "$WCP" | wc -l | tr -d ' ')" 0 "R136a: pings inside the hold and its tail"
[ "$first" -ge $((1300 + 120)) ] || lw_fail "R136f: restart at $first, less than the timer's period after the hold's end"
[ "$first" -le 1560 ] || lw_fail "R136f: restart at $first, long after the silence started to count"

# the tail alone: the hold ended at 1000, its tail runs to 1120; the check at 1060 is not made and the
# timer is fed, so the restart that was due at 1140 comes after the tail by a full period (the last feed
# is the round of 1060 plus 60 s)
world
hold_raw "1000 1120"
wc_run hook 1400
first=$(wc_ifups | head -n 1)
[ -n "$first" ] && [ "$first" -gt 1140 ] || lw_fail "tail: restart at '$first', the break should be fed up to 1120"
lw_expect_eq "$(awk '$1 < 1120' "$WCP" | wc -l | tr -d ' ')" 0 "tail: pings inside the tail"

# what is no hold: the restart at 1140 as without a file
none() {
    world
    eval "$1"
    wc_run hook 1250
    lw_expect_eq "$(wc_ifups)" 1140 "no hold: $DESC"
}
DESC='a deadline that is over (a walk that was killed)'
none 'hold_raw "800 920"'
DESC='a deadline far ahead'
none 'hold_raw "5000 5120"'
DESC='a deadline too long for the shell'
none 'hold_raw "123456789012345678901234567890 123456789012345678901234567899"'
DESC='a tail before the deadline'
none 'hold_raw "1300 1200"'
DESC='a tail far past the deadline'
none 'hold_raw "1300 2000"'
DESC='text'
none 'hold_raw junk'
DESC='one number'
none 'hold_raw 1300'
DESC='a leading zero'
none 'hold_raw "01300 1420"'
DESC='an empty file'
none 'hold_raw ""'
DESC='a link in place of the file'
link_file() {
    mkdir -p /var/run/lw-ussd /tmp/elsewhere
    echo "1300 1420" >/tmp/elsewhere/hold
    ln -s /tmp/elsewhere/hold "$HOLD"
}
none link_file
DESC='a link in place of the directory'
link_dir() {
    mkdir -p /var/run /tmp/elsewhere-dir
    echo "1300 1420" >/tmp/elsewhere-dir/hold
    ln -s /tmp/elsewhere-dir /var/run/lw-ussd
}
none link_dir
# the control of the cases above: the same text in a good file holds the restart back
world
hold_raw "1300 1420"
wc_run hook 1250
lw_expect_eq "$(wc_ifups)" "" "a good hold holds the restart back"

# an entry that is not wwan_soft never loads the family file (R14b), so it keeps the stock behaviour
world
hold_raw "1300 1420"
wc_run stock 1250
lw_expect_eq "$(wc_ifups)" 1140 "the stock worker ignores the hold"
world
mkdir -p /etc/lw-data
echo off >/etc/lw-data/off
wc_run hook 1700
lw_expect_eq "$(wc_ifups)" '' 'R148b no watchcat restart'
rm -f /etc/lw-data/off
echo ok

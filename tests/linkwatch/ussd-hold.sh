# R136a, R136f: while a USSD walk holds the link repair (the file /var/run/lw-ussd/hold, `END TAIL` on the
# uptime clock, common.sh) the session watcher asks the modem nothing and restarts nothing, also with a
# session that is lost; it leaves no pause behind, so the first pass after the hold acts at once on the
# state it finds. Its tail is not its business: it honours the hold only. A hold that is over, far ahead,
# damaged or a link holds nothing.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/linkwatch/helpers.inc
. /fw/tests/linkwatch/helpers.inc
ifups() { grep -c '^ifup wwan$' "$EVENTS" || true; }

HOLD=/var/run/lw-ussd/hold
hold_raw() {
    mkdir -p /var/run/lw-ussd
    printf '%s\n' "$1" >"$HOLD"
}

# a lost session that nothing restores (start-network never works): the pass at once reads it, tries
# 20 s and escalates with one `ifup wwan` (R49d, tests/linkwatch/escalate.sh)
world() {
    lk_setup
    rm -rf /var/run/lw-ussd
    lk_lost
    echo '"Call failed"' >"$T/uqmi/q-start"
}

# control: no hold, the escalation
world
lw-linkwatch once
lw_expect_eq "$(ifups)" 1 "no hold: ifup wwan"

# R136a: the hold covers the passes; nothing is asked of the modem, nothing restarted, nothing logged
world
hold_raw "1300 1420"
lw-linkwatch once
lw-linkwatch once
lk_expect_quiet "during the hold"
[ ! -e /var/run/lw-linkwatch/pause_until ] || lw_fail "R136f: the hold left a pause behind"
# R136f: the hold is over at 1300 (its tail is not the watcher's business): the next pass acts at once
lw_uptime_set 1300
lw-linkwatch once
lw_expect_eq "$(ifups)" 1 "R136f: ifup wwan at the first pass after the hold"
# the same, inside the tail
world
hold_raw "1300 1420"
lw-linkwatch once
lk_expect_quiet "during the hold, again"
lw_uptime_set 1350
lw-linkwatch once
lw_expect_eq "$(ifups)" 1 "R136f: the watcher acts inside the tail of the hold"

# what is no hold: the escalation at the first pass
none() {
    world
    eval "$1"
    lw-linkwatch once
    lw_expect_eq "$(ifups)" 1 "no hold: $DESC"
}
DESC='a deadline that is over (a walk that was killed)'
none 'hold_raw "800 920"'
DESC='a deadline far ahead'
none 'hold_raw "5000 5120"'
DESC='a deadline just over 7 min ahead'
none 'hold_raw "1421 1541"'
DESC='a deadline too long for the shell'
none 'hold_raw "123456789012345678901234567890 123456789012345678901234567899"'
DESC='a tail before the deadline'
none 'hold_raw "1300 1200"'
DESC='text'
none 'hold_raw junk'
DESC='one number'
none 'hold_raw 1300'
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
world
mkdir -p /etc/lw-data
echo off >/etc/lw-data/off
lw-linkwatch once
lk_expect_quiet 'R148b data off'
rm -f /etc/lw-data/off
echo ok

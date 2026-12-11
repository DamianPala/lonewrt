# R136a, R136f: LTE quality sends no band change while a USSD walk holds the link repair (the file
# /var/run/lw-ussd/hold, `END TAIL` on the uptime clock, common.sh): neither the candidate that excludes a
# band nor the return to the baseline. Both go out at the first verdict or pass after the hold, and the
# record of the exclusion is as it would be without it. Quality honours the hold, not its tail. A hold
# that is over, far ahead, damaged or a link holds nothing.
. /fw/tests/quality/auto.inc

HOLD=/var/run/lw-ussd/hold
hold_raw() {
    mkdir -p /var/run/lw-ussd
    printf '%s\n' "$1" >"$HOLD"
}
# first_set / last_set: the second of the first / last write of a mask in this world
first_set() { awk '{print $1}' "$T/sets" | head -n 1; }
last_set() { awk '{print $1}' "$T/sets" | tail -n 1; }

# the world of auto-band-one.sh: mask 80005, the candidate removes its least significant bit (80004) and
# the return to the baseline writes 80005 again
world() {
    rm -rf "$Q" /var/run/lw-ussd "$T/tick-hook" "$T/mask-reads"
    uci set lonewrt.modem.bands=1,3,20
    uci set lonewrt.modem.quality_skip=1,3,20
    echo 80005 >"$T/mask"
    echo '41 60001 1' >"$T/cell"
    lw_uptime_set 1000
    : >"$T/sets"
    : >"$T/at-calls"
    : >"$T/syslog"
}

# control: no hold, the candidate at 1100 and the return to the baseline at the end of its check
world
auto_run 1300
candidate_at=$(first_set)
baseline_at=$(last_set)
lw_expect_eq "$candidate_at" 1100 "no hold: candidate"
[ "$baseline_at" != "$candidate_at" ] && [ "$baseline_at" -lt 1300 ] || lw_fail "no hold: the return to the baseline at $baseline_at"
no_record
mask_is 80005

# R136a: a hold that ends at 1400 (its tail at 1520) from the start: no write at all before 1400, the
# candidate right after it (not after the tail), the record as without a hold
world
hold_raw "1400 1520"
auto_run 1450
lw_expect_eq "$(wc -l <"$T/sets")" 1 "R136a: one write by 1450"
lw_expect_eq "$(first_set)" 1400 "R136a: the candidate at the end of the hold"
has_record
mask_is 80004
grep -qF 'exclusion started' "$T/syslog" || lw_fail "R136a: no exclusion started"

# R136a: the hold starts after the candidate (at 1120) and covers the end of its check: the return to the
# baseline waits for the end of the hold (1300), the exclusion stays as it is meanwhile, and goes then
world
cat >"$T/tick-hook" <<'HOOK'
if [ "$now" -ge 1120 ] && [ ! -e /var/run/lw-ussd/hold ]; then
    mkdir -p /var/run/lw-ussd
    echo '1300 1420' >/var/run/lw-ussd/hold
fi
HOOK
auto_run 1290
lw_expect_eq "$(wc -l <"$T/sets")" 1 "R136a: no return to the baseline in the hold"
has_record
mask_is 80004
auto_run 1400
lw_expect_eq "$(first_set)" 1100 "R136f: candidate"
[ "$(last_set)" -ge 1300 ] || lw_fail "R136f: the return to the baseline at $(last_set), in the hold"
[ "$(last_set)" -lt 1420 ] || lw_fail "R136f: the return to the baseline waited for the tail: $(last_set)"
mask_is 80005
no_record

# what is no hold: the candidate at 1100 as without a file
none() {
    world
    eval "$1"
    auto_run 1150
    lw_expect_eq "$(first_set)" 1100 "no hold: $DESC"
}
DESC='a deadline that is over (a walk that was killed)'
none 'hold_raw "800 920"'
DESC='a deadline far ahead'
none 'hold_raw "5000 5120"'
DESC='a tail before the deadline'
none 'hold_raw "1300 1200"'
DESC='text'
none 'hold_raw junk'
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
auto_run 1450
lw_expect_eq "$(wc -l <"$T/sets")" 0 'R148b no band writes'
rm -f /etc/lw-data/off
echo ok

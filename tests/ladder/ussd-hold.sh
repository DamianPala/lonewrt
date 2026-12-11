# R136a, R136d, R136f, R136i, R38b: the hold of the link repair while a USSD walk runs, as the recovery
# ladder sees it. The hold is the file /var/run/lw-ussd/hold, `END TAIL` on the uptime clock (common.sh,
# lw_ussd_hold_set): while it holds, and for the 2 min of its tail, a cycle of wwan-recover is skipped before
# a lock, a probe or a write, so it starts no restart, counts toward no limit, probe or run of cycles and
# does not break one. A hold that is over (also the one of a walk that was killed), far ahead, damaged or
# a link holds nothing. The ladder also leaves a flag (restart-warn) one cycle before a restart the limit
# does not hold back, once per restart, and sends nothing itself.
# shellcheck disable=SC2016  # the cases are strings for eval, expanded after the world is made
# shellcheck source=tests/ladder/ladder.inc
. /fw/tests/ladder/ladder.inc

HOLD=/var/run/lw-ussd/hold
WARN=/var/run/lw-ussd/restart-warn
now() { cut -d. -f1 "$T/uptime"; }

# hold_raw TEXT: the hold file with exactly this text (not through the helper)
hold_raw() {
    mkdir -p /var/run/lw-ussd
    printf '%s\n' "$1" >"$HOLD"
}
# hold_for END_IN: a hold file whose end is END_IN seconds from now and whose tail is 120 s after it
hold_for() { hold_raw "$(($(now) + $1)) $(($(now) + $1 + 120))"; }
skipped() { grep -c 'wwan-recover: cycle skipped' "$T/syslog" || true; }

# fresh [CYCLES] [REBOOTS]: an EDGE failure well past the grace, a link with no network at all, the
# ladder at CYCLES (default 17) with the second threshold 18, so the next failed cycle restarts
fresh() {
    rm -rf /var/run/lw-ussd /etc/lw-link.outage "$T/at"/*
    : >"$T/syslog"
    : >"$T/events"
    : >"$T/reboot-runs"
    : >/root/openwrt.log
    boot_sim 1000
    run=0
    lw_net down down
    lw_dns down down
    uci set network.wwan.modes=all
    uci commit network
    /usr/sbin/lw-fallback edge
    state_set "cycles=${1:-17}" "reboots=${2:-1}" class=hang passive=0 uptime=700
    : >"$T/events"
}

# --- the plain case, no hold file: the restart comes at the 18th cycle (the control of all below)
fresh
runs 1
lw_expect_eq "$(reboot_runs)" 1 "no hold: the restart"
lw_expect_eq "$(skipped)" 0 "no hold: nothing skipped"
[ ! -e /var/run/lw-ussd/hold ] || lw_fail "the ladder wrote a hold file"

# --- R136a: a failure in EDGE with a restart due; the hold covers the cycles at 1000 and 1300 (end 1420,
# tail 1540), so no restart comes then and nothing is counted; the cycle at 1600 is after both
fresh
hold_for 420 420
runs 2
lw_expect_eq "$(reboot_runs)" "" "R136a: no restart while the hold holds"
lw_expect_eq "$(skipped)" 2 "R136a: both cycles of the hold skipped"
lw_expect_eq "$(state_get cycles)" 17 "R136a: the skipped cycles count toward nothing"
lw_expect_eq "$(state_get reboots)" 1 "R136a: reboots"
lw_expect_eq "$(grep -c 'wwan-recover: ' "$T/syslog")" 2 "R136a: a skipped cycle writes one line and nothing else"
lw_expect_eq "$(mode_now)" edge "R136a: the mode is not touched"
[ ! -s "$T/events" ] || lw_fail "R136a: events during the hold: $(cat "$T/events")"
# R136d: nobody cleared the hold (the walk was killed); its deadline and its tail are over at 1600 and the
# cycle acts on the state it finds, the restart that was due
runs 1
lw_expect_eq "$(reboot_runs)" 3 "R136d: the restart after a hold that nobody cleared"
check_format

# --- R136f: the cycles of a hold do not break a run of cycles, and counting goes on from where it stood:
# from 15 the cycles after the hold are the 16th and 17th, the 18th restarts
fresh 15
hold_for 420 420
runs 2
lw_expect_eq "$(state_get cycles)" 15 "R136f: cycles during the hold"
runs 2
lw_expect_eq "$(state_get cycles)" 17 "R136f: counting goes on after the hold"
lw_expect_eq "$(reboot_runs)" "" "R136f: no restart one cycle early"
runs 1
lw_expect_eq "$(reboot_runs)" 5 "R136f: the restart at the third cycle after the hold"

# --- the tail (R136c): the hold is cleared at 1000 (the walk ended), its tail runs to 1120. A cycle at
# 1100 is skipped, one at 1130 is not
fresh
hold_raw "1000 1120"
lw_uptime_set 1100
runs 1
lw_expect_eq "$(reboot_runs)" "" "tail: no restart in the 2 min after the hold"
lw_expect_eq "$(skipped)" 1 "tail: the cycle is skipped"
fresh
hold_raw "1000 1120"
lw_uptime_set 1130
runs 1
lw_expect_eq "$(reboot_runs)" 1 "tail: the restart after the tail"
# the helpers write the same file: set, then clear
fresh
(
    # shellcheck source=src/files/usr/lib/lw/common.sh
    . /usr/lib/lw/common.sh
    lw_ussd_hold_set || exit 1
    [ "$(cat "$HOLD")" = "1420 1420" ] || exit 2
    lw_ussd_hold || exit 3
    # R136d: a hold that runs out at its deadline has no tail
    lw_uptime_set 1421
    ! lw_ussd_hold_tail || exit 15
    lw_uptime_set 1200
    lw_ussd_hold_clear || exit 4
    [ "$(cat "$HOLD")" = "1200 1320" ] || exit 5
    ! lw_ussd_hold || exit 6
    lw_ussd_hold_tail || exit 7
    lw_uptime_set 1320
    ! lw_ussd_hold_tail || exit 8
    lw_uptime_set 1000
    lw_ussd_hold_set 90 || exit 9
    [ "$(cat "$HOLD")" = "1090 1090" ] || exit 10
    lw_ussd_hold_set 9999 || exit 11
    [ "$(cat "$HOLD")" = "1420 1420" ] || exit 12
    lw_ussd_hold_set 0 && exit 13
    lw_ussd_hold_set x && exit 14
    exit 0
) || lw_fail "the hold helpers of common.sh, exit $?"
# R136d: a hold set and never cleared (the walk was killed) has no tail, so the cycle 10 s after its
# deadline acts; a hold the walk cleared keeps the cycle 10 s into its tail skipped
fresh
(. /usr/lib/lw/common.sh && lw_ussd_hold_set) || lw_fail "R136d: the hold not set"
lw_uptime_set 1430
runs 1
lw_expect_eq "$(reboot_runs)" 1 "R136d: no tail after a hold that ran out"
fresh
(. /usr/lib/lw/common.sh && lw_ussd_hold_set && lw_uptime_set 1300 && lw_ussd_hold_clear) ||
    lw_fail "tail: the hold not set and cleared"
lw_uptime_set 1310
runs 1
lw_expect_eq "$(reboot_runs)" "" "tail: a cleared hold keeps its tail"
lw_expect_eq "$(skipped)" 1 "tail: the cycle in the tail of a cleared hold is skipped"

# --- what is no hold: the restart comes at the first cycle
none() {
    fresh
    eval "$1"
    runs 1
    lw_expect_eq "$(reboot_runs)" 1 "no hold: $DESC"
    lw_expect_eq "$(skipped)" 0 "no hold, nothing skipped: $DESC"
}
DESC='a deadline that is over'
none 'hold_raw "800 920"'
DESC='a deadline far in the future (more than 7 min ahead)'
none 'hold_raw "$(($(now) + 1000)) $(($(now) + 1120))"'
DESC='a deadline just over 7 min ahead'
none 'hold_raw "$(($(now) + 421)) $(($(now) + 541))"'
DESC='a deadline too long for the shell'
none 'hold_raw "123456789012345678901234567890 123456789012345678901234567899"'
DESC='a tail far past the deadline'
none 'hold_raw "$(($(now) + 100)) $(($(now) + 1000))"'
DESC='a tail before the deadline'
none 'hold_raw "$(($(now) + 100)) $(($(now) + 50))"'
DESC='text'
none 'hold_raw "junk"'
DESC='one number'
none 'hold_raw "$(($(now) + 100))"'
DESC='three numbers'
none 'hold_raw "$(($(now) + 100)) $(($(now) + 200)) 1"'
DESC='a leading zero'
none 'hold_raw "0$(($(now) + 100)) $(($(now) + 220))"'
DESC='a negative number'
none 'hold_raw "-$(($(now) + 100)) $(($(now) + 220))"'
DESC='an empty file'
none 'hold_raw ""'
DESC='two lines'
two_lines() { hold_raw "$(($(now) + 100)) $(($(now) + 220))
$(($(now) + 100)) $(($(now) + 220))"; }
none two_lines
DESC='a line with no end of line'
none_nonl() { mkdir -p /var/run/lw-ussd; printf '%s %s' $(($(now) + 100)) $(($(now) + 220)) >"$HOLD"; }
none none_nonl
DESC='a link in place of the file'
link_file() {
    mkdir -p /var/run/lw-ussd
    echo "$(($(now) + 100)) $(($(now) + 220))" >/tmp/elsewhere-hold
    ln -s /tmp/elsewhere-hold "$HOLD"
}
none link_file
DESC='a link in place of the directory'
link_dir() {
    mkdir -p /var/run
    mkdir -p /tmp/elsewhere-dir
    echo "$(($(now) + 100)) $(($(now) + 220))" >/tmp/elsewhere-dir/hold
    ln -s /tmp/elsewhere-dir /var/run/lw-ussd
}
none link_dir
rm -rf /tmp/elsewhere-hold /tmp/elsewhere-dir
DESC='a directory in place of the file'
dir_file() { mkdir -p "$HOLD"; }
none dir_file
# the same hold in a good file holds (the control of the cases above)
fresh
hold_for 100 100
runs 1
lw_expect_eq "$(reboot_runs)" "" "a good hold holds"

# --- R136i: the flag one cycle before a restart, once per restart (the key is the restart count)
fresh 15
runs 1
[ ! -e "$WARN" ] || lw_fail "R136i: a flag at the 16th cycle, two before the restart"
runs 1
[ -f "$WARN" ] || lw_fail "R136i: no flag at the cycle before the restart"
lw_expect_eq "$(cut -d' ' -f1 "$WARN")" 1 "R136i: the key is the restart count"
lw_expect_eq "$(wc -l <"$WARN")" 1 "R136i: one line"
lw_expect_eq "$(grep -c 'sms_tool.*send' "$T/at-calls" 2>/dev/null || true)" 0 "R136i: the ladder sends nothing"
# the same cycle once more (a state that was not saved): the flag is left as it is
saved=$(cat "$WARN")
state_set cycles=16 reboots=1 class=hang passive=0 uptime=700
lw_uptime_add 60
runs 1
lw_expect_eq "$(cat "$WARN")" "$saved" "R136i: once per restart, not written again"
# the restart itself: the router goes down (the sandbox's reboot wipes /tmp, the flag lives in RAM)
runs 1
lw_expect_eq "$(reboot_runs)" 4 "R136i: the restart comes the cycle after the flag"
# another restart has another key (third threshold 42)
fresh 40 2
runs 1
lw_expect_eq "$(cut -d' ' -f1 "$WARN")" 2 "R136i: the key of the third restart"
# a failure that ends takes its flag with it
fresh 16 1
runs 1
[ -f "$WARN" ] || lw_fail "R136i: no flag to end"
/usr/sbin/lw-fallback lte
lw_net up up
lw_dns up up
runs 1
[ ! -e "$WARN" ] || lw_fail "R136i: the flag stays after the failure ended"

# no flag where the restart is held back: online LTE in automatic mode (R22b)
fresh 17 1
lw_net down up
lw_dns down down
echo '+COPS: 0,0,"Test, Operator",7' >"$T/at/AT_COPS_"
runs 3
[ ! -e "$WARN" ] || lw_fail "R136i: a flag where online LTE holds the restart"
lw_expect_eq "$(reboot_runs)" "" "R136i: online LTE holds the restart"
# no flag in passive mode after the limit
fresh 300 6
state_set cycles=300 reboots=6 class=hang passive=1 uptime=700
runs 2
[ ! -e "$WARN" ] || lw_fail "R136i: a flag in passive mode"
# the first restart (threshold 6) has the key 0
fresh 4 0
runs 1
[ -f "$WARN" ] || lw_fail "R136i: no flag before the first restart"
lw_expect_eq "$(cut -d' ' -f1 "$WARN")" 0 "R136i: the key of the first restart"
# no flag from a held cycle: nothing runs
fresh 16
hold_for 420 420
runs 1
[ ! -e "$WARN" ] || lw_fail "R136i: a held cycle wrote the flag"
check_format
# R148b, D476: publish off while a real cycle is inside its reboot snapshot.
fresh
mkdir -p /etc/lw-data /tmp/data-bin
cat >/tmp/data-bin/ip <<'IP'
#!/bin/sh
if [ "$*" = '-4 addr show wwan0' ]; then
    : >"$LW_TEST/data-cycle-ready"
    while [ ! -f /etc/lw-data/off ]; do sleep 1; done
fi
exec /fw/tests/stubs/ip "$@"
IP
chmod +x /tmp/data-bin/ip
PATH=/tmp/data-bin:$PATH "$WR" >"$T/data-cycle-out" 2>&1 &
cycle_pid=$!
tries=0
while [ ! -e "$T/data-cycle-ready" ] && kill -0 "$cycle_pid" 2>/dev/null; do
    tries=$((tries + 1))
    [ "$tries" -lt 15 ] || lw_fail 'cycle never reached snapshot'
    sleep 1
done
[ -e "$T/data-cycle-ready" ] || lw_fail 'cycle ended before snapshot'
echo off >/etc/lw-data/off
wait "$cycle_pid" || lw_fail 'in-flight cycle failed'
lw_expect_no_grep "$T/events" '^reboot'
rm -f /etc/lw-data/off
fresh
mkdir -p /etc/lw-data "$T/bk"
: >"$T/bk/calls"
echo off >/etc/lw-data/off
echo 0 >"$T/bk/try-rc"
runs 1
lw_expect_eq "$(state_get cycles)" 17 'R148b counters frozen'
[ ! -s "$T/bk/calls" ] || ! grep -q ' try ' "$T/bk/calls" || lw_fail 'backup on first cycle'
runs 1
if ! grep -q ' try ' "$T/bk/calls"; then
    cat "$T/syslog" "$T/out" "$T/bk/calls"
    cat /var/run/lw-data-cycles
    lw_fail 'no backup try in second cycle'
fi
lw_expect_eq "$(reboot_runs)" '' 'R148b no restart'
lw_expect_grep "$T/syslog" 'data off by SMS'
# R148a: reset under the lock also discards a late save by a pre-off cycle.
mv /etc/lw-data/off /etc/lw-data/reset
state_set cycles=99 reboots=6 class=hang passive=1 uptime=1000
sh -c '. /usr/lib/lw/common.sh; lw_ussd_hold_clear'
runs 1
[ ! -e "$STATE" ] || lw_fail 'R148a old cycle resurrected failure'
[ ! -e /etc/lw-data/reset ] || lw_fail 'R148a reset not consumed'
rm -f /etc/lw-data/off
echo ok

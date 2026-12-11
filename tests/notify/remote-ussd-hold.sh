# D476, R136a, R136b (the ladder part), R136d: the hold and the order at a walk's start, and what it
# leaves when it is cut short. The hold is set before the wait for the ladder's cycle and the first
# `ifdown` follows it; a cycle that outlasts the wait gives `router busy` and touches nothing; a wwan
# that does not go down gives no step; with the scaled limits the hold ends within its bound at the
# worst case; a stop of the service kills the worker and a hard kill leaves the hold to run out, while
# the pass that finds the worker gone gives the mode back (the cut walks are tests/notify/remote-ussd-cut.sh).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/ussd.inc
. /fw/tests/notify/ussd.inc

# a slow menu: 5 levels of 2 s each, so a walk of 5 steps takes 10 s
menu s120h '1 15 2' <<'EOF'
Slow level 0
1 Down
EOF
for p in s120h_1 s120h_1_1 s120h_1_1_1; do
    menu "$p" '1 15 2' <<'EOF'
Slow level
1 Down
EOF
done
menu s120h_1_1_1_1 '0 15 2' <<'EOF'
Slow end
EOF
SLOW5='ussd *120# 1 1 1 1'
begins() { grep -c '^begin' "$U/log" 2>/dev/null || :; }
walking() { [ -e "$W/walk" ]; }

# --- D476, R136a, R136b: the hold first, then the wait for the ladder, then ifdown, then wwan down
FAKE_LADDER() {
    # a running ladder cycle: its lock names a process whose command line holds wwan-recover
    sh -c "sleep $1; : wwan-recover" &
    LAD=$!
    ln -s "$LAD:$LAD:1000" /tmp/wwan-recover.lock
}
fresh
FAKE_LADDER 4
mark
from "$A1" 'ussd *100#'
sleep 1
lw_expect_eq "$(hold_is)" held "the hold is set while the ladder's cycle still runs"
lw_expect_eq "$(grep -c '^ifdown' "$T/events")" 0 "no ifdown while a cycle of the ladder runs"
lw_expect_eq "$(steps_sent)" "" "no step while a cycle of the ladder runs"
walk_wait
rm -f /tmp/wwan-recover.lock
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Main menu" "the walk went on after the cycle ended"
grep -q 'begin \*100# t=[0-9]* wwan=down hold=1' "$U/log" || lw_fail "the first step came with wwan up or with no hold"
# a cycle that does not end within the wait: router busy, nothing touched, no tail
fresh
ussd "$A1" 'ussd *100# 1'
# the first walk's marks out of the way (its path stays)
: >"$T/events"
rm -f "$T/modem/zsnt-sets" "$FWD"
rm -rf /var/run/lw-ussd
FAKE_LADDER 12
mark
ussd "$A1" 'ussd 2'
lw_expect_eq "$(text_n 1)" "$N: router busy, send the ussd again in a few minutes." "a ladder cycle that runs past the wait"
lw_expect_eq "$(zsets)" "" "the mode was not touched"
lw_expect_eq "$(cat "$T/events")" "" "wwan was not touched"
lw_expect_eq "$(hold_is)" none "the hold is gone, no tail: the repair never stood still"
! grep -q '^wnum=' "$FWD" 2>/dev/null || lw_fail "a window stays for a walk that did not run"
wait "$LAD" 2>/dev/null || :
rm -f /tmp/wwan-recover.lock
mark
ussd "$A1" 'ussd 2'
lw_expect_eq "$(text_n 1)" "$N: Your bonus is 5 units. [end]
Next time in one SMS: ussd *100# 1 2" "the path stayed for the ussd sent again"
# a wwan that does not go down (a pass of the watcher began before the hold): no step, the first step fails
fresh
: >"$U/ifdown-stuck"
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1)" "$N: USSD stopped at step 1: the internet link would not stop." "wwan stays up"
lw_expect_eq "$(steps_sent)" "" "no step with wwan up"
lw_expect_eq "$(zsets)" "" "the mode was not touched"
is_up || lw_fail "wwan is down"
lw_expect_eq "$(hold_is)" none "no hold after a walk that moved nothing"
rm -f "$U/ifdown-stuck"

# --- R136a, D476: the hold ends within its bound at the scaled worst case
# wait 11 of 12 s, steps of 3 s until the cap of 21 s, a return that lags: the clear is before the end of the hold
export LW_UPTIME_FILE=/proc/uptime LW_USSD_HOLD=42 LW_USSD_HOLD_MAX=42 LW_USSD_WAIT=12 LW_USSD_CAP=21 \
    LW_USSD_STEP=4
menu s121h '1 15 3' <<'EOF'
Level 0
1 Down
EOF
p=s121h
_i=1
while [ "$_i" -le 7 ]; do
    p=${p}_1
    menu "$p" '1 15 3' <<'EOF'
Level
1 Down
EOF
    _i=$((_i + 1))
done
fresh
echo 3 >"$T/modem/zsnt-lag"
FAKE_LADDER 11
mark
from "$A1" 'ussd *121# 1 1 1 1 1 1 1'
sleep 1
END0=$(cut -d' ' -f1 "$HOLD")
walk_wait
rm -f /tmp/wwan-recover.lock
END1=$(cut -d' ' -f1 "$HOLD")
lw_expect_eq "$(text_n 1)" "$N: USSD stopped at step $(($(grep -c '^begin' "$U/log") + 1)): no answer in time." \
    "the cap ends the walk, no step begins after it"
[ "$(grep -c '^begin' "$U/log")" -ge 5 ] || lw_fail "the walk stopped long before the cap"
[ "$END1" -le "$END0" ] || lw_fail "the hold ended at $END1, after its end $END0"
lw_expect_eq "$(hold_is)" tail "the mode was back within the hold"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "the mode is back"
export LW_UPTIME_FILE=/lwtest/uptime
unset LW_USSD_HOLD LW_USSD_HOLD_MAX
export LW_USSD_WAIT=6 LW_USSD_CAP=30

# --- R135, R136d: a stop of the service kills the worker, the record stays; a hard kill leaves the hold to run out
fresh
from "$A1" "$SLOW5"
sh -c '. /usr/lib/lw/common.sh; . /usr/lib/lw/lang.sh; . /usr/lib/lw/notify.sh; . /usr/lib/lw/remote.sh; nt_config || :; rs_ukill'
sleep 1
no_orphans
walking || lw_fail "the record is gone with the worker: the pass that finds it gone must do that"
pass
walking && lw_fail "the record of a worker that is gone stays"
lw_expect_grep "$T/syslog" 'lw-sms: remote: ussd from \.\.\.001 .*cut short at step'
lw_expect_eq "$(hold_is)" held "the hold is left to run out: no tail"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "the pass that found the worker gone gave the mode back (R136d)"
lw_uptime_add 430
lw_expect_eq "$(hold_is)" none "the hold has run out"
mark
from "$A1" status
case $(text_n 1) in *busy*) lw_fail "busy after a cut-short walk" ;; esac
# kill -9 of the whole group, as a crash would
fresh
from "$A1" "$SLOW5"
_pid=$(sed -n 's/^pid=//p' "$W/walk")
kill -9 "-$_pid"
# a step in flight has its own group and ends at its own limit (4 s here, 25 s on the router)
sleep 5
no_orphans
pass
walking && lw_fail "the record stays after a kill -9"
lw_expect_eq "$(hold_is)" held "kill -9: the hold stays until its deadline"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "kill -9: the pass gave the mode back (R136d)"
echo ok

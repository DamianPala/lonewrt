# R136d, R136g, R137, R133c: a walk cut short before the mode is back. Whatever ends the worker (a kill -9,
# a crash, the stop of the service), the modem is left in the mode it had before the walk, wwan is up
# again if it was, and the hold of the link repair is left to run out with no tail; the admin is told
# once the service runs again, `USSD cut short at step <n>, check the balance before you send it again.`,
# and no step is sent a second time. The phases of the worker's state file (hold, wait, down, switch,
# walk, return) are each tested from the state the worker leaves; the kills are real in wait, walk and
# return (the service itself is tests/notify/remote-ussd-cut-service.sh). The record on flash that
# tells a restart of the router about a walk (R136g) is checked at the walk's start and end. All on the
# stand-in modem; the limits of the spec are scaled by LW_USSD_*.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/ussd.inc
. /fw/tests/notify/ussd.inc

MARK=/etc/lw-notify/ussd-walk
CUT="check the balance before you send it again."
begins() { grep -c '^begin' "$U/log" 2>/dev/null || :; }
walking() { [ -e "$W/walk" ]; }
# the test SIM has the preset of 29702, whose balance query is short: the ending of R136h
ENDING=' Balance: sms 1466 RACUN.'
cut_text() { printf '%s: USSD cut short at step %s, %s%s' "$N" "$1" "$CUT" "${2-$ENDING}"; }
wwan_gone() {
    echo '{"up": true, "pending": false, "autostart": true}' >"$T/ifstatus/wwan.json.up"
    echo '{"up": false, "pending": false, "autostart": false}' >"$T/ifstatus/wwan.json"
}
hold_on() { sh -c '. /usr/lib/lw/common.sh; lw_ussd_hold_set 420'; }
ifups() { grep -c '^ifup wwan' "$T/events" || :; }
# slow menu of 5 levels, 2 s each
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
# a menu whose answer is slow only at the end: the return lags (zsnt-lag), so the worker is in its return a while
# wait_state KEY VALUE [SECONDS]: the worker's state file has KEY=VALUE
wait_state() {
    _ws=0
    until grep -q "^$1=$2\$" "$W/w/state" 2>/dev/null; do
        [ "$_ws" -lt "${3:-20}" ] || lw_fail "the worker never reached $1=$2"
        sleep 1
        _ws=$((_ws + 1))
    done
}
state_get() { sed -n "s/^$1=//p" "$W/w/state" | head -n 1; }

# --- R136g: the record on flash exists while a walk runs and not after it (the one write at the start, the
# one removal at the end); a walk that did not run leaves none
fresh
rm -f "$MARK"
from "$A1" "$SLOW5"
walking || lw_fail "no walk"
[ -f "$MARK" ] || lw_fail "no record of the walk on flash"
lw_expect_eq "$(cat "$MARK")" "admin=$A1
steps=5" "the record names the admin number and the steps"
walk_wait
[ ! -e "$MARK" ] || lw_fail "the record stays after the walk"
fresh
: >"$U/no2g"
from "$A1" 'ussd *100#'
walk_wait
[ ! -e "$MARK" ] || lw_fail "the record stays after a walk that stopped at step 1"
rm -f "$U/no2g"

# --- R136d, R136g: a worker that is gone in each phase of its state file
# synth PHASE STEP MODE: the record of a walk in RAM whose worker is gone (a pid that does not exist), the state
# file as the worker left it in PHASE, the modem as the worker left it, the hold set, the record on flash
synth() {
    fresh
    mkdir -p "$W/w/old"
    printf 'admin=%s\naction=code\nsteps=3\npid=999999\n' "$A1" >"$W/walk"
    printf '%s\n' "$A1" >"$W/w/admin"
    printf '*100#\n1\n2\n' >"$W/w/steps"
    case $1 in
        hold) printf 'wpid=999998\nphase=hold\n' ;;
        wait) printf 'wpid=999998\nphase=wait\n' ;;
        down) printf 'wpid=999998\nt0=5\nphase=down\nwwan=up\n' ;;
        *) printf 'wpid=999998\nt0=5\nwwan=up\nmode=%s\ncharset=IRA\nswitched=1\nphase=%s\nstep=%s\n' "$3" "$1" "$2" ;;
    esac >"$W/w/state"
    case $1 in
        hold | wait) ;;
        down) wwan_gone ;;
        *)
            wwan_gone
            echo 1,0,0 >"$T/modem/zsnt"
            echo GSM >"$T/modem/cscs"
            ;;
    esac
    hold_on
    mkdir -p /etc/lw-notify
    printf 'admin=%s\nsteps=3\n' "$A1" >"$MARK"
    mark
}
# check_cut PHASE STEP MODE SETS IFUPS: the pass that finds the worker gone
check_cut() {
    synth "$1" "$2" "$3"
    pass
    lw_expect_eq "$(text_n 1)" "$(cut_text "$2")" "$1: the admin is told"
    expect_new 1 "$1: one SMS"
    lw_expect_eq "$(to_n 1)" 48000000001 "$1: to the admin number of the walk"
    walking && lw_fail "$1: the record of the walk stays"
    [ ! -e "$MARK" ] || lw_fail "$1: the record on flash stays"
    lw_expect_eq "$(cat "$T/modem/zsnt")" "$3,0,0" "$1: the mode of before the walk"
    lw_expect_eq "$(zsets)" "$4" "$1: the mode written"
    lw_expect_eq "$(cat "$T/modem/cscs" 2>/dev/null || echo IRA)" "$5" "$1: the character set of before the walk"
    lw_expect_eq "$(ifups)" "$6" "$1: wwan up again"
    lw_expect_eq "$(hold_is)" held "$1: the hold is left to run out, no tail"
    lw_expect_eq "$(steps_sent)" "" "$1: no step was sent"
    lw_expect_eq "$(used)" 1 "$1: the SMS is counted"
    passes 2
    expect_new 1 "$1: nothing more is sent"
    lw_expect_eq "$(steps_sent)" "" "$1: still no step"
}
# phase STEP MODE sets cscs ifups
echo 6,0,0 >"$T/modem/zsnt"
check_cut hold 1 6 "" IRA 0
echo 6,0,0 >"$T/modem/zsnt"
check_cut wait 1 6 "" IRA 0
# a wwan that was up and was taken down (ifdown may have run): up again, the mode was never touched
synth down 1 6
echo 6,0,0 >"$T/modem/zsnt"
echo IRA >"$T/modem/cscs"
pass
lw_expect_eq "$(text_n 1)" "$(cut_text 1)" "down: the admin is told"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "down: the mode was never moved"
lw_expect_eq "$(zsets)" "" "down: the mode was not written"
lw_expect_eq "$(ifups)" 1 "down: wwan up again"
lw_expect_eq "$(hold_is)" held "down: the hold is left to run out"
for ph in switch walk return; do
    check_cut "$ph" 2 6 '6,0,0' IRA 1
done
# from the automatic mode (EDGE fallback): back to it
check_cut walk 3 0 '0,0,0' IRA 1
# a wwan that was down before the walk stays down
synth walk 2 6
sed -i 's/^wwan=up/wwan=down/' "$W/w/state"
wwan_down
pass
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "wwan down: the mode is back"
lw_expect_eq "$(ifups)" 0 "wwan that was down stays down"

# a mode that does not come back in the recovery's time: the entry, the start state of R11 (from LTE-only), the
# automatic mode again (from automatic mode), wwan up all the same, the admin told
synth walk 2 6
echo 100 >"$T/modem/zsnt-ignore"
pass
lw_expect_grep "$T/syslog" 'lw-sms: modem mode not restored after USSD'
lw_expect_grep "$T/syslog" "lw-modem-mode: mode '1,0,0', setting LTE-only (6,0,0)"
lw_expect_eq "$(text_n 1)" "$(cut_text 2)" "mode not restored: the admin is told"
lw_expect_eq "$(ifups)" 1 "mode not restored: wwan up all the same"
lw_expect_grep "$T/syslog" 'lw-sms: remote: ussd from .*cut short at step 2, mode not restored'
walking && lw_fail "mode not restored: the record stays"
synth walk 2 0
echo 100 >"$T/modem/zsnt-ignore"
pass
lw_expect_grep "$T/syslog" 'lw-sms: modem mode not restored after USSD'
lw_expect_eq "$(zsets | awk '{print $NF}')" 0,0,0 "from automatic mode: automatic mode again (R22)"
rm -f "$T/modem/zsnt-ignore"

# no ending where the SIM has no preset (R136h); none past the 30 of R137
echo 999980000000123 >"$T/modem/imsi"
rm -f /tmp/lw-notify/mccmnc /tmp/lw-notify/mccmnc_try
fresh
passes 3
synth walk 2 6
pass
lw_expect_eq "$(text_n 1)" "$(cut_text 2 '')" "no ending for a SIM with no preset"
echo 297020000000123 >"$T/modem/imsi"
rm -f /tmp/lw-notify/mccmnc /tmp/lw-notify/mccmnc_try
passes 3
synth walk 2 6
n=0
: >"$RS"
while [ "$n" -lt 30 ]; do
    echo "$(cat "$T/wall") o" >>"$RS"
    n=$((n + 1))
done
mark
pass
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "30 SMS today: the mode is back all the same"
expect_new 0 "30 SMS today: no reply (R137)"
walking && lw_fail "30 SMS today: the record stays"
[ ! -e "$MARK" ] || lw_fail "30 SMS today: the record on flash stays"
# the ending of R136h needs the SIM's preset, which a service learns in its first passes: the notice waits for
# it, and goes without the ending when it never comes (3 s here, 2 min on the router)
export LW_USSD_CUT_WAIT=3
echo ERROR >"$T/at/AT_CIMI"
rm -f /tmp/lw-notify/mccmnc /tmp/lw-notify/mccmnc_try
synth walk 2 6
pass
expect_new 0 "no preset yet: the notice waits"
[ -s /etc/lw-notify/ussd-cut ] || lw_fail "the owed notice is not on flash while it waits"
lw_expect_eq "$(cat /etc/lw-notify/ussd-cut)" "$A1 2" "the owed notice: the admin number and the step"
passes 4
expect_new 1 "no preset after the wait: the notice goes without the ending"
lw_expect_eq "$(text_n 1)" "$(cut_text 2 '')" "the notice without the ending"
[ ! -e /etc/lw-notify/ussd-cut ] || lw_fail "the owed notice stays after it was sent"
rm -f "$T/at/AT_CIMI"
rm -f /tmp/lw-notify/mccmnc /tmp/lw-notify/mccmnc_try
synth walk 2 6
pass
lw_expect_eq "$(text_n 1)" "$(cut_text 2)" "the preset is known at the first pass: the ending"
unset LW_USSD_CUT_WAIT

# --- R136d: real kills. kill -9 of the worker's group in the wait of R136b
fresh
sh -c 'sleep 25; : wwan-recover' &
LAD=$!
ln -s "$LAD:$LAD:1000" /tmp/wwan-recover.lock
mark
from "$A1" 'ussd *100#'
wait_state phase wait
kill -9 "-$(sed -n 's/^pid=//p' "$W/walk")"
sleep 1
pass
walking && lw_fail "wait: the record stays after a kill -9"
lw_expect_eq "$(text_n 1)" "$(cut_text 1)" "wait: the admin is told, step 1"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "wait: the mode was never moved"
lw_expect_eq "$(cat "$T/events")" "" "wait: wwan was never touched"
lw_expect_eq "$(hold_is)" held "wait: the hold is left to run out"
lw_expect_eq "$(steps_sent)" "" "wait: no step"
kill "$LAD" 2>/dev/null || :
wait "$LAD" 2>/dev/null || :
rm -f /tmp/wwan-recover.lock

# in the walk: a step may be in flight (its own group, it ends at its limit); the steps already sent
# are not sent again
fresh
mark
from "$A1" "$SLOW5"
wait_state phase walk
sleep 3
kill -9 "-$(sed -n 's/^pid=//p' "$W/walk")"
STEPN=$(state_get step)
sleep 5
B0=$(begins)
[ "$B0" -ge 1 ] || lw_fail "no step began before the kill"
[ "$B0" -lt 5 ] || lw_fail "the walk was over before the kill"
lw_expect_eq "$(cat "$T/modem/zsnt")" 1,0,0 "walk: the mode is in 2G until the service gives it back"
no_orphans
pass
walking && lw_fail "walk: the record stays after a kill -9"
lw_expect_eq "$(text_n 1)" "$(cut_text "$STEPN")" "walk: the step the worker had begun"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "walk: the mode is back"
is_up || lw_fail "walk: wwan is down"
lw_expect_eq "$(ifups)" 1 "walk: wwan up again, once"
lw_expect_eq "$(hold_is)" held "walk: the hold is left to run out, no tail"
lw_expect_eq "$(cat "$T/modem/cscs")" IRA "walk: the character set is back"
passes 3
lw_expect_eq "$(begins)" "$B0" "walk: no step is sent again"
expect_new 1 "walk: one SMS and no more"
lw_uptime_add 430
lw_expect_eq "$(hold_is)" none "walk: the hold ran out; the repair acts again"

# in the return: the mode lags (4 reads); the reply of the walk was left and goes out, and no cut text
# follows: the admin has the walk's result (main session, S4c)
fresh
echo 4 >"$T/modem/zsnt-lag"
mark
from "$A1" 'ussd *101#'
wait_state phase return
kill -9 "-$(sed -n 's/^pid=//p' "$W/walk")"
sleep 1
no_orphans
pass
walking && lw_fail "return: the record stays after a kill -9"
lw_expect_eq "$(text_n 1)" "$N: Simple answer [end]" "return: the reply the worker left goes out"
expect_new 1 "return: the reply only, no cut text after it"
[ ! -e "$MARK" ] || lw_fail "return: the record on flash stays after the reply went out"
[ ! -s /etc/lw-notify/ussd-cut ] || lw_fail "return: a notice is owed after the reply went out"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "return: the mode is back"
lw_expect_eq "$(hold_is)" held "return: the hold was not cleared by a walk that did not give the mode back itself"
is_up || lw_fail "return: wwan is down"
lw_expect_eq "$(begins)" 1 "return: no step is sent again"
rm -f "$T/modem/zsnt-lag" "$T/modem/zsnt-lagleft"

# a worker that crashes (not killed by a signal of ours): the shell ends with an error in the walk
fresh
mark
from "$A1" "$SLOW5"
wait_state phase walk
_w=$(sed -n 's/^wpid=//p' "$W/w/state")
kill -9 "$_w"
sleep 5
no_orphans
STEPN=$(state_get step)
pass
walking && lw_fail "crash: the record stays"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "crash: the mode is back"
lw_expect_eq "$(text_n 1)" "$(cut_text "$STEPN")" "crash: the admin is told"

# the worker is alive but the process of the record is not (only `timeout` was killed): the pass ends the
# worker and its group first, so nothing drives the modem next to the recovery
fresh
mark
from "$A1" "$SLOW5"
wait_state phase walk
kill -9 "$(sed -n 's/^pid=//p' "$W/walk")"
sleep 1
_w=$(sed -n 's/^wpid=//p' "$W/w/state")
[ -d "/proc/$_w" ] || lw_fail "the worker ended with its timeout: the case is void"
pass
sleep 1
[ ! -d "/proc/$_w" ] || lw_fail "the worker of a walk cut short is left running"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "orphaned worker: the mode is back"
B0=$(begins)
sleep 5
lw_expect_eq "$(begins)" "$B0" "orphaned worker: no step after the recovery"
no_orphans
echo ok

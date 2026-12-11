# R136d, R136g: the service itself ends a walk that was cut short. A kill -9 or a stop (TERM) of the
# service while its worker walks: the next start ends the worker, gives the modem its mode and wwan back
# and tells the admin before its first pass sends anything else; a restart of the router, which leaves
# only the record on flash: the start tells the admin, the last step of the path being the step that
# may have gone out, and sends no step. A record of a number that is no admin tells nobody. The cut walks
# of the state file's phases are tests/notify/remote-ussd-cut.sh. All on the stand-in modem.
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

# --- R136d, R136g: the service. The clock is the real one for a live service
export LW_NOTIFY_CLOCK=/proc/uptime LW_NOTIFY_POLL=1 LW_NOTIFY_LONGPOLL=1
svc_start() {
    lw-notify run </dev/null >/dev/null 2>&1 &
    svc=$!
}
svc_stop() {
    kill "$svc" 2>/dev/null || :
    _i=0
    while kill -0 "$svc" 2>/dev/null && [ "$_i" -lt 10 ]; do
        sleep 1
        _i=$((_i + 1))
    done
}
gone_in() { # SECONDS: the walk's record is gone
    _g=0
    while [ -e "$W/walk" ] && [ "$_g" -lt "$1" ]; do
        sleep 1
        _g=$((_g + 1))
    done
    walking && lw_fail "the record of the walk is still there after $1 s"
    return 0
}

# kill -9 of the service while its worker walks: the worker is in a session of its own and goes on
# until the new service ends it at its start; the modem and wwan come back before the first pass
for how in 9 TERM; do
    fresh
    mark
    svc_start
    sleep 3
    sms_put "$A1" "$SLOW5" "$(smsc_ts -5)"
    wait_state phase walk 25
    sleep 2
    kill "-$how" "$svc"
    _i=0
    while kill -0 "$svc" 2>/dev/null && [ "$_i" -lt 10 ]; do sleep 1; _i=$((_i + 1)); done
    STEP=$(state_get step)
    B0=$(begins)
    svc_start
    gone_in 25
    sleep 2
    B1=$(begins)
    lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "service $how: the mode is back"
    lw_expect_eq "$(ifups)" 1 "service $how: wwan up again"
    is_up || lw_fail "service $how: wwan is down"
    lw_expect_eq "$(hold_is)" held "service $how: the hold is left to run out"
    [ ! -e "$MARK" ] || lw_fail "service $how: the record on flash stays"
    expect_new 1 "service $how: the admin is told once"
    case $(text_n 1) in
        "$N: USSD cut short at step "[1-5]", $CUT$ENDING") ;;
        *) lw_fail "service $how: text: $(text_n 1)" ;;
    esac
    [ "$(text_n 1 | sed 's/^.*step \([0-9]*\),.*$/\1/')" -ge "$STEP" ] || lw_fail "service $how: the step is not the one the worker was at"
    sleep 4
    [ "$B1" -le $((B0 + 1)) ] || lw_fail "service $how: a step went out after the restart began"
    lw_expect_eq "$(begins)" "$B1" "service $how: no step is sent again after the recovery"
    expect_new 1 "service $how: nothing more"
    svc_stop
    no_orphans
done

# a restart of the router: the record in RAM is gone, the one on flash stays; the start tells the admin and
# sends no step (the seen list on flash keeps the ussd from running again)
fresh
mark
svc_start
sleep 3
sms_put "$A1" "$SLOW5" "$(smsc_ts -5)"
wait_state phase walk 25
kill -9 "$svc"
kill -9 "-$(sed -n 's/^pid=//p' "$W/walk")"
sleep 5
B0=$(begins)
[ -f "$MARK" ] || lw_fail "the record on flash is gone before the restart"
rm -rf /tmp/lw-notify /var/run/lw-ussd
svc_start
_g=0
while [ "$(sms_out)" -le "$M" ] && [ "$_g" -lt 20 ]; do sleep 1; _g=$((_g + 1)); done
sleep 2
expect_new 1 "router restart: the admin is told once"
lw_expect_eq "$(text_n 1)" "$(cut_text 5)" "router restart: the last step of the path, which may have gone out"
[ ! -e "$MARK" ] || lw_fail "router restart: the record on flash stays"
walking && lw_fail "router restart: a record in RAM"
lw_expect_eq "$(begins)" "$B0" "router restart: no step is sent again"
sleep 4
expect_new 1 "router restart: nothing more"
svc_stop
# a record of a number that is no admin any more tells nobody
fresh
mark
printf 'admin=+48000000077\nsteps=2\n' >"$MARK"
svc_start
sleep 4
expect_new 0 "a record of a number that is no admin"
[ ! -e "$MARK" ] || lw_fail "the record of a stranger stays"
svc_stop
export LW_NOTIFY_CLOCK="$T/uptime"
echo ok

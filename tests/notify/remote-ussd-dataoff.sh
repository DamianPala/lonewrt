# R148b, R136, R136a, R136d, R135e, R148a, D476: a walk while data is off, and `data on` / `data off` during
# a walk. While data is off (R148) the walk never brings wwan up: not at its end, not after a return that did
# not hold, not in the recovery of a walk cut short, whatever netifd says about wwan at its start (up, or
# down with the autostart that a setup that fails leaves). A `data off` or `data on` that arrives during a
# walk is a command like the rest: it runs nothing and gets the busy reply (R135e), so the modem mode, wwan and
# the hold of the walk stay as the walk has them, and the state of data is the one the walk started with.
# All on the stand-in modem (tests/stubs/sms_tool); the limits of the spec are scaled by LW_USSD_*.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/ussd.inc
. /fw/tests/notify/ussd.inc

DOFF=/var/run/lw-data-off
DDIR=/etc/lw-data
ifups() { grep -c '^ifup wwan' "$T/events" || :; }
ifdowns() { grep -c '^ifdown wwan' "$T/events" || :; }
walking() { [ -e "$W/walk" ]; }
data_off_now() { sh -c '. /usr/lib/lw/common.sh; lw_data_off'; }
set_off() { mkdir -p /var/run && : >"$DOFF"; }
set_on() { rm -f "$DOFF"; rm -rf "$DDIR"; }
wwan_retrying() { echo '{"up": false, "pending": false, "autostart": true}' >"$T/ifstatus/wwan.json"; }
wwan_gone() {
    echo '{"up": true, "pending": false, "autostart": true}' >"$T/ifstatus/wwan.json.up"
    echo '{"up": false, "pending": false, "autostart": false}' >"$T/ifstatus/wwan.json"
}
hold_on() { sh -c '. /usr/lib/lw/common.sh; lw_ussd_hold_set 420'; }

# --- R136a, R148b: wwan read as up at the start of the walk, data off: no ifup at the end
fresh
set_off
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Main menu" "the walk runs while data is off"
lw_expect_eq "$(steps_sent)" '*100#' "the step went"
lw_expect_eq "$(zsets)" '1,0,0 6,0,0' "mode there and back"
lw_expect_eq "$(ifdowns)" 1 "ifdown still runs"
lw_expect_eq "$(ifups)" 0 "wwan up at the walk's start, data off: no ifup at its end (R148b)"
lw_expect_eq "$(hold_is)" tail "the walk gave the mode back: the tail of R136f"
data_off_now || lw_fail "the walk ended the data-off state"
# ... also for an interface netifd would set up again (autostart, the setup that fails): the case where
# the walk reads wwan as up although ifdown is what data off did
fresh
set_off
wwan_retrying
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Main menu" "the walk runs between two retries, data off"
lw_expect_eq "$(grep -c '^ifup' "$T/events")" 0 "no ifup after a walk with data off and autostart on"
# a wwan that was down: as before, nothing
fresh
set_off
wwan_down
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(grep -c '^ifup' "$T/events")" 0 "wwan was down, data off: no ifup"
# data on again (the flag gone): the same walk brings wwan up, as R136c says
set_on
fresh
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(ifups)" 1 "data on: wwan up again after the walk (R136c)"

# --- R136, R148b: a return that did not hold: the start state or automatic mode, but no ifup while data is off
fresh
set_off
echo 100 >"$T/modem/zsnt-ignore"
mark
ussd "$A1" 'ussd *100#'
lw_expect_grep "$T/syslog" 'lw-sms: modem mode not restored after USSD'
lw_expect_grep "$T/syslog" "lw-modem-mode: mode '1,0,0', setting LTE-only (6,0,0)"
lw_expect_eq "$(ifups)" 0 "start state after a failed return, data off: no ifup"
fresh
set_off
echo 0,0,0 >"$T/modem/zsnt"
echo 100 >"$T/modem/zsnt-ignore"
mark
ussd "$A1" 'ussd *100#'
lw_expect_grep "$T/syslog" 'lw-sms: modem mode not restored after USSD'
lw_expect_eq "$(zsets | awk '{print $NF}')" 0,0,0 "from automatic mode: automatic mode again (R22)"
lw_expect_eq "$(ifups)" 0 "automatic mode again after a failed return, data off: no ifup"
# the same failure with data on brings wwan up (the test of the rule above is not an always-green one)
set_on
fresh
echo 100 >"$T/modem/zsnt-ignore"
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(ifups)" 1 "failed return, data on: wwan up again"

# --- R136, R148b: a walk that ended before it moved the mode (no 2G, hold, wait) leaves wwan down while data is off
fresh
set_off
: >"$U/no2g"
mark
ussd "$A1" 'ussd *100#'
rm -f "$U/no2g"
lw_expect_eq "$(text_n 1)" "$N: USSD stopped at step 1: no 2G network." "no 2G network, data off"
lw_expect_eq "$(ifups)" 0 "a walk that stopped at step 1, data off: no ifup"

# --- R136d, R148b: the recovery of a walk cut short: no ifup while data is off, the mode back as ever
# synth PHASE STEP MODE: a record of a walk whose worker is gone (as in remote-ussd-cut.sh)
synth() {
    fresh
    mkdir -p "$W/w/old"
    printf 'admin=%s\naction=code\nsteps=3\npid=999999\n' "$A1" >"$W/walk"
    printf '%s\n' "$A1" >"$W/w/admin"
    printf '*100#\n1\n2\n' >"$W/w/steps"
    case $1 in
        down) printf 'wpid=999998\nt0=5\nphase=down\nwwan=up\n' ;;
        *) printf 'wpid=999998\nt0=5\nwwan=up\nmode=%s\ncharset=IRA\nswitched=1\nphase=%s\nstep=%s\n' "$3" "$1" "$2" ;;
    esac >"$W/w/state"
    wwan_gone
    case $1 in down) ;; *)
        echo 1,0,0 >"$T/modem/zsnt"
        echo GSM >"$T/modem/cscs"
        ;;
    esac
    hold_on
    mark
}
for ph in down switch walk return; do
    synth "$ph" 2 6
    set_off
    pass
    lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "$ph: the mode is back while data is off"
    lw_expect_eq "$(ifups)" 0 "$ph: data off, no ifup in the recovery"
    lw_expect_eq "$(steps_sent)" "" "$ph: no step was sent"
    set_on
done
# the recovery with data on still brings wwan up
synth switch 2 6
pass
lw_expect_eq "$(ifups)" 1 "data on: the recovery brings wwan up (R136d)"

# --- R135e, R148: data off and data on during a walk are busy: the walk's state and the modem stay as they are
SLOW='ussd *120# 1 1 1 1'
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
# data on while data is off, in a walk: the flag stays, no ifup, the hold is the walk's
fresh
set_on
mkdir -p "$DDIR" && printf 'off\n' >"$DDIR/off"
mark
from "$A1" "$SLOW"
walking || lw_fail "no walk"
from "$A2" 'data on'
walking || lw_fail "the walk ended before the data on came (the test is too fast)"
lw_expect_eq "$(text_n 1)" "$N: busy with a USSD menu, send it again in a few minutes." "data on during a walk gets busy"
lw_expect_eq "$(to_n 1)" 48000000002 "the busy reply goes to the sender"
data_off_now || lw_fail "data on during a walk turned data on"
lw_expect_eq "$(hold_is)" held "the hold of the walk stays"
lw_expect_eq "$(ifups)" 0 "no ifup during the walk"
[ ! -e "$DDIR/reset" ] || lw_fail "data on during a walk left a reset mark for the ladder"
lw_expect_grep "$T/syslog" 'lw-sms: remote: command .* refused, a USSD walk runs'
lw_expect_no_grep "$T/syslog" 'lw-sms: remote: data from'
walk_wait
lw_expect_eq "$(text_n 2 | head -n 1)" "$N: Slow end [end]" "the walk ended on the right screen"
lw_expect_eq "$(steps_sent)" '*120# 1 1 1 1' "no step lost or doubled"
lw_expect_eq "$(zsets)" '1,0,0 6,0,0' "the mode was moved once, there and back"
lw_expect_eq "$(ifups)" 0 "the walk's end leaves wwan down, data is still off"
data_off_now || lw_fail "data is on after the walk"
# once the walk is over, data on runs (R148a)
mark
sms_cmd "$A2" 'data on'
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: data on, internet in about 2 min." "data on after the walk"
data_off_now && lw_fail "data on after the walk did not turn data on"
# data off while data is on, in a walk: the flag is not set, no ifdown but the walk's own, wwan up after the walk
set_on
fresh
mark
from "$A1" "$SLOW"
walking || lw_fail "no walk"
from "$A2" 'data off'
walking || lw_fail "the walk ended before the data off came (the test is too fast)"
lw_expect_eq "$(text_n 1)" "$N: busy with a USSD menu, send it again in a few minutes." "data off during a walk gets busy"
data_off_now && lw_fail "data off during a walk turned data off"
[ ! -e "$DDIR/off" ] || lw_fail "data off during a walk wrote the flag"
lw_expect_eq "$(ifdowns)" 1 "only the walk's own ifdown"
lw_expect_eq "$(hold_is)" held "the hold of the walk stays"
walk_wait
lw_expect_eq "$(ifups)" 1 "the walk's end brings wwan up, data is on"
data_off_now && lw_fail "data is off after the walk"
echo ok

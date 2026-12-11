# Setup and helpers of the tests of the USSD walk (tests/notify/remote-ussd*.sh), sourced after
# /fw/tests/lib.sh and helpers.inc. Not a test itself (no .sh suffix). The stand-in modem and its menu
# tree are in tests/stubs/sms_tool (ussd_step); every code, menu and number here is made up.
# shellcheck shell=sh
# shellcheck disable=SC2034  # used by the tests that source this file
export LW_SMSCTL_MAX=1000
notify_setup 7.50
A1=+48000000001
A2=+48000000002
admins_set "$A1,$A2"
remote_on
lw_net up down
N='Home router'
RS=/etc/lw-notify/sms-remote
FWD=/etc/lw-notify/fwd
U=$T/ussd
W=/tmp/lw-notify/ussd
HOLD=/var/run/lw-ussd/hold
# the limits of the spec, scaled: the step 4 s (the tool's own time 3 s), the walk 30 s, the settle
# and the retry window 6 s, the return 6 s, the wait of R136b 6 s
export LW_USSD_SETTLE=6 LW_USSD_RETRY=6 LW_USSD_STEP=4 LW_USSD_CAP=30 LW_USSD_RETURN=6 \
    LW_USSD_WAIT=6 LW_USSD_AT=3 LW_USSD_GAP=1 LW_USSD_DOWN=3 LW_USSD_SCAN=10
passes 3

mkdir -p "$U/menu" "$T/ifstatus"
: >"$U/ifmodel"
wwan_up() { echo '{"up": true, "pending": false}' >"$T/ifstatus/wwan.json"; rm -f "$T/ifstatus/wwan.json.up"; }
wwan_down() { echo '{"up": false, "pending": false}' >"$T/ifstatus/wwan.json"; rm -f "$T/ifstatus/wwan.json.up"; }
is_up() { grep -q '"up": true' "$T/ifstatus/wwan.json"; }

from() { sms_cmd "$1" "$2" "${3-$(smsc_ts -5)}"; }
mark() { M=$(sms_out); }
expect_new() { lw_expect_eq "$(($(sms_out) - M))" "$1" "SMS sent since the mark ($2)"; }
to_n() { sms_to $((M + $1)); }
text_n() { sms_text $((M + $1)); }
used() { if [ -f "$RS" ]; then wc -l <"$RS" | tr -d ' '; else echo 0; fi; }
fresh() {
    rm -f "$RS" "$FWD" "$U/log" "$U/steps" "$U/session" "$U/session-t" "$U/retry" "$U/no2g" \
        "$U/zpas-lag" "$U/zpas-left" "$U/expire" "$T/modem/zsnt-sets" "$T/modem/zsnt-lag" \
        "$T/modem/zsnt-lagleft" "$T/modem/zsnt-ignore" "$T/modem/cscs" "$U/ifdown-stuck" "$W/scan"
    rm -f /tmp/wwan-recover.lock /etc/lw-notify/ussd-walk
    rm -rf /tmp/lw-notify/ussd /var/run/lw-ussd
    echo 6,0,0 >"$T/modem/zsnt"
    wwan_up
    : >"$T/syslog"
    : >"$T/events"
    : >"$T/at-calls"
}

# menu NAME HEADER: a screen of the stand-in's tree, its text on stdin (see ussd_step in the stub)
menu() { printf '%s\n' "$2" >"$U/menu/$1"; cat >>"$U/menu/$1"; }

# walk_wait: passes of the service until the walk's record is gone (the reply is sent, the mode is
# back or not), within 60 s
walk_wait() {
    _w=0
    while [ -e "$W/walk" ] && [ "$_w" -lt 60 ]; do
        pass
        [ ! -e "$W/walk" ] || sleep 1
        _w=$((_w + 1))
    done
    [ ! -e "$W/walk" ] || lw_fail "the walk did not end in 60 passes"
}
# ussd SENDER TEXT: the command comes in, the walk runs to its end
ussd() { from "$1" "$2"; walk_wait; }
steps_sent() { { cat "$U/steps" 2>/dev/null || :; } | tr '\n' ' ' | sed 's/ *$//'; }
zsets() { { cat "$T/modem/zsnt-sets" 2>/dev/null || :; } | tr '\n' ' ' | sed 's/ *$//'; }
# hold_is: held (a hold holds), tail (it ended, its tail runs) or none, as the scripts that read it see it
hold_is() {
    sh -c '. /usr/lib/lw/common.sh; if lw_ussd_hold; then echo held; elif lw_ussd_hold_tail; then echo tail; else echo none; fi'
}

# a made-up menu: *100# is the main menu, 1 a sub menu, 2 an answer, 3 an action that ends
menu s100h '1 15' <<'EOF'
Main menu
1 Balance
2 Data
3 Offers
EOF
menu s100h_1 '1 15' <<'EOF'
Balance
1 Prepaid
2 Bonus
EOF
menu s100h_1_2 '0 15' <<'EOF'
Your bonus is 5 units.
EOF
menu s100h_1_1 '1 15' <<'EOF'
Prepaid
1 Top-up
2 History
EOF
menu s100h_2 '0 15' <<'EOF'
Data left: 10 GB
EOF
menu s100h_3 '1 15' <<'EOF'
Offers
1 Weekly pack
2 Monthly pack
EOF
menu s100h_3_1 '2 15' <<'EOF'
Request accepted.
EOF
menu s101h '0 15' <<'EOF'
Simple answer
EOF


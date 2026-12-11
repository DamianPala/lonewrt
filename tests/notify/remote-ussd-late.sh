# R135e: a command that arrives during a walk gets the busy reply within a pass, also in the time between the
# menu's reply and the walk's end (the mode is not back yet); one that the scans of the walk did not see is read
# at the first pass after the walk and gets its normal reply, not minutes later (the count of the store does not
# decide it: the count of the last read, or the modem's own count, may not show an SMS that came while the
# modem was busy with the walk). On the stand-in modem; every number and text is made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/ussd.inc
. /fw/tests/notify/ussd.inc

# a walk of 3 steps of 2 s: its reply goes out before the mode is back
menu s130h '1 15 2' <<'EOF'
Level 0
1 Down
EOF
menu s130h_1 '1 15 2' <<'EOF'
Level 1
1 Down
EOF
menu s130h_1_1 '0 15 2' <<'EOF'
Level end
EOF
SLOW3='ussd *130# 1 1'
busy_n() { grep -c 'busy with a USSD menu' "$T/sms-sent" || :; }
status_n() { grep -c ': internet OK' "$T/sms-sent" || :; }

# --- R135e: between the menu's reply and the end of the walk (the mode is being given back) a command gets busy
fresh
# the modem keeps answering the old mode for a while after the return is written (R138): the walk's end is late
echo 4 >"$T/modem/zsnt-lag"
from "$A1" "$SLOW3"
_i=0
while [ ! -e "$W/w/sent" ] && [ "$_i" -lt 40 ]; do
    pass
    sleep 1
    _i=$((_i + 1))
done
[ -e "$W/w/sent" ] || lw_fail "the reply of the walk was not sent"
[ ! -e "$W/w/done" ] || lw_fail "the walk ended with its reply (the test is too fast)"
walking() { [ -e "$W/walk" ]; }
walking || lw_fail "no walk record after the reply"
sms_put "$A1" status
pass
lw_expect_eq "$(busy_n)" 1 "a status after the menu's reply, before the walk's end, gets busy at once"
lw_expect_eq "$(status_n)" 0 "no normal status reply during the walk"
walk_wait
rm -f "$T/modem/zsnt-lag"

# --- R135e: an SMS the scans of the walk did not read, and that the modem's count does not show, is read at the
# first pass after the walk. The scans fail while the walk runs (the stand-in modem answers nothing to a read), the
# modem's count stays what it was before the SMS came.
export LW_NOTIFY_POLL=15
fresh
b0=$(busy_n)
from "$A1" "$SLOW3"
n0=$(ls "$T/modem/sms" | wc -l | tr -d ' ')
echo SILENT >"$T/at/RECV"
printf '+CPMS: "ME",%s,100,"ME",%s,100,"SR",0,100\nOK\n' "$n0" "$n0" >"$T/at/AT_CPMS_"
sms_put "$A1" status
walk_wait
rm -f "$T/at/RECV"
lw_expect_eq "$(status_n)" 0 "the status was not read during the walk"
pass
lw_expect_eq "$(status_n)" 1 "the first pass after the walk reads the store and answers the status"
lw_expect_eq "$(busy_n)" "$b0" "no busy reply for a command that came after the scans of the walk"
rm -f "$T/at/AT_CPMS_"
# the pass is no more than one read: nothing is sent twice
passes 3
lw_expect_eq "$(status_n)" 1 "the status is answered once"

echo ok

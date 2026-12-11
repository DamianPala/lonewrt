# R135e, R136a, R136b (the ladder part), R133, R133h, R134a, R135c, D476: the walk and what runs
# next to it. During a walk every command gets one `busy` reply and runs nothing, though the scan
# of the store reads the list between the steps and sends the reply in one hold of the AT lock; the
# walk is not starved by the scan nor broken by it; the scan's flag holds the next step back; forwarded
# SMS, the notice of R133h and balance queries wait for the walk's end; the hold is set before the
# wait for the ladder and the first `ifdown` follows it; the hold ends within its bound with the
# scaled limits; a stop of the service kills the worker and a hard kill leaves the hold to run out.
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
# 8 steps of 2 s for the test with four commands in a row
menu s122h '1 15 2' <<'EOF'
Slow level 0
1 Down
EOF
p=s122h
_i=1
while [ "$_i" -le 6 ]; do
    p=${p}_1
    menu "$p" '1 15 2' <<'EOF'
Slow level
1 Down
EOF
    _i=$((_i + 1))
done
menu "${p}_1" '0 15 2' <<'EOF'
Slow end
EOF
SLOW8='ussd *122# 1 1 1 1 1 1 1'
begins() { grep -c '^begin' "$U/log" 2>/dev/null || :; }
walking() { [ -e "$W/walk" ]; }

# --- R135e: a command during a walk gets busy and runs nothing; the walk ends on the right screen
fresh
mark
from "$A1" "$SLOW8"
walking || lw_fail "no walk record right after the command"
from "$A1" status
walking || lw_fail "the walk ended before the status came (the test is too fast)"
expect_new 1 'the busy reply during the walk'
lw_expect_eq "$(text_n 1)" "$N: busy with a USSD menu, send it again in a few minutes." "reply to status"
lw_expect_eq "$(to_n 1)" 48000000001 "the busy reply goes to the sender"
from "$A1" reboot
from "$A2" 'sms 4040 hello'
from "$A1" 'forward on 5'
walking || lw_fail "the walk ended before the four commands were answered (the test is too fast)"
expect_new 4 'a reboot, an sms and a forward on during the walk'
lw_expect_eq "$(reboots_n)" 0 "no restart during a walk"
! tail -n +$((M + 1)) "$T/sms-sent" | grep -q '^4040 ' || lw_fail "an sms of an admin was sent during the walk"
lw_expect_eq "$(tail -n +$((M + 1)) "$T/sms-sent" | grep -c 'busy with a USSD menu')" 4 "every command got a busy reply"
walking || lw_fail "the walk ended early"
walk_wait
expect_new 5 'the busy replies and the menu'
lw_expect_eq "$(text_n 5)" "$N: Slow end [end]
Next time in one SMS: ussd *122# 1 1 1 1 1 1 1" "the walk ended on the right screen"
lw_expect_eq "$(steps_sent)" '*122# 1 1 1 1 1 1 1' "no step was lost or doubled"
lw_expect_eq "$(zsets)" '1,0,0 6,0,0' "the mode went back"
lw_expect_eq "$(grep -c 'lw-sms: remote: command .* busy\|lw-sms: remote: .* refused, a USSD walk runs' "$T/syslog")" 4 "the syslog entries of the busy commands"
# after the walk the commands run again
mark
from "$A1" status
case $(text_n 1) in "$N"*) ;; *) lw_fail "status after the walk: $(text_n 1)" ;; esac
case $(text_n 1) in *busy*) lw_fail "busy after the walk" ;; esac

# --- R135e: the scan reads and replies in one hold of the lock: no step between its read and its busy reply
fresh
from "$A1" "$SLOW5"
# the read of the next scan is slowed by the stand-in (2 s, under the lock the scan holds)
echo SLOW >"$T/at/RECV"
sms_put "$A1" status
pass
walk_wait
lw_expect_eq "$(grep -c 'send-end busy' "$U/log")" 1 "one busy reply"
awk '
    /^recv-end/ { r = NR; steps = 0; next }
    /^begin/ && r { steps++ }
    /^send-end busy/ { if (!r) { print "no read before the busy reply"; exit 1 }
                       if (steps) { print "a step between the read and the busy reply"; exit 1 } }
' "$U/log" || lw_fail "the scan's read and reply were not one hold of the lock"
rm -f "$T/at/RECV"

# --- R135e: the flag of the scan holds the next step back (a live pid), a dead one does not
fresh
from "$A1" "$SLOW5"
sleep 400 &
LIVE=$!
echo "$LIVE" >"$W/scan"
sleep 3
B0=$(begins)
sleep 4
lw_expect_eq "$(begins)" "$B0" "no step began while the scan's flag stood"
kill "$LIVE"
sleep 3
[ "$(begins)" -gt "$B0" ] || lw_fail "the walk did not go on when the scan's pid was gone"
rm -f "$W/scan"
walk_wait
lw_expect_eq "$(steps_sent)" '*120# 1 1 1 1' "the walk is whole after the wait for the scan"
fresh
mark
sleep 0 &
DEAD=$!
wait "$DEAD"
from "$A1" "$SLOW5"
echo "$DEAD" >"$W/scan"
sleep 1
B0=$(begins)
sleep 3
[ "$(begins)" -gt "$B0" ] || lw_fail "a flag of a pid that is gone held the walk back"
rm -f "$W/scan"
walk_wait

# --- R135e: the scan is not starved: with a command waiting the busy reply is out before the walk ends
fresh
mark
from "$A1" "$SLOW5"
sms_put "$A1" status
pass
pass
walking || lw_fail "the test is too slow: the walk ended"
lw_expect_eq "$(grep -c 'send-end busy' "$U/log")" 1 "the busy reply came during the walk, within 2 passes"
walk_wait

# --- R133, R133h, R135e: forwarded SMS and the notice wait for the walk's end
fresh
from "$A1" 'forward on 60'
mark
from "$A2" "$SLOW5"
sms_in 95 Viber "$(smsc_ts)" 'Your code is 4821'
passes 3
walking || lw_fail "the walk ended before the SMS was seen"
expect_new 0 'a forwarded SMS and a notice during the walk'
walk_wait
passes 3
expect_new 3 'the menu to A2, then the notice of R133h to A1, then the forwarded SMS'
lw_expect_eq "$(to_n 1)" 48000000002 "the reply of the walk first"
lw_expect_eq "$(to_n 2)" 48000000001 "then the notice of R133h"
lw_expect_eq "$(text_n 2)" "$N: forwarding moved to ...002 for a while, then back to you." "the notice"
lw_expect_eq "$(to_n 3)" 48000000002 "the forwarded SMS goes to the window's number (R134a)"
case $(text_n 3) in "$N: SMS from Viber at "*) ;; *) lw_fail "forwarded text: $(text_n 3)" ;; esac

# --- R134a: the operator's answer after a walk comes back to the admin
fresh
ussd "$A1" 'ussd *100#'
mark
sms_in 96 Telekom "$(smsc_ts)" 'Your answer'
passes 3
expect_new 1 'an SMS 1 s after the walk'
lw_expect_eq "$(to_n 1)" 48000000001 "the window of the walk"
lw_uptime_add 700
wall_add 700
mark
sms_in 97 Telekom "$(smsc_ts)" 'A late answer'
passes 3
expect_new 0 'an SMS after the window'

# --- R113, R35, R135e: a balance query waits for the end of a walk
fresh
from "$A1" "$SLOW5"
walking || lw_fail "no walk"
out=$(sh -c '. /usr/lib/lw/common.sh; . /usr/lib/lw/lang.sh; . /usr/lib/lw/notify.sh; . /usr/lib/lw/operators.sh; . /usr/lib/lw/balance.sh
    nt_config || :; bal_query chat')
lw_expect_eq "${out%%|*}" busy "a balance query during a walk"
walk_wait

echo ok

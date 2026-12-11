# R136, R136c, R136e, R138: the mode of the modem and the interface around a walk. The mode goes to 2G
# for the walk and back (from LTE-only and from the automatic mode), is written until read back, and
# a return that never holds gives the syslog entry and the start state (R11) or automatic mode
# (R22), with no tail; wwan that was up is up again (R136c) and wwan that was down stays down; no
# 2G network fails the first step (R136e); a refused first step is retried (R138). All on the
# stand-in modem (tests/stubs/sms_tool); the limits of the spec are scaled by LW_USSD_*.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/ussd.inc
. /fw/tests/notify/ussd.inc
# --- R136e: no 2G network 6 s after the switch: no step, the first step fails, the mode goes back
fresh
: >"$U/no2g"
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1)" "$N: USSD stopped at step 1: no 2G network." "reply with no 2G"
lw_expect_eq "$(steps_sent)" "" "no step without 2G"
lw_expect_eq "$(zsets)" '1,0,0 6,0,0' "mode there and back"
rm -f "$U/no2g"
# a 2G network that comes late (3 s after the switch) is waited for
fresh
echo 2 >"$U/zpas-lag"
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Main menu" "a late 2G network"
lw_expect_eq "$(steps_sent)" '*100#' "the step went after the wait"

# --- R138: the first step is refused for a while after the switch ("retry operation"): retried
fresh
echo 3 >"$U/retry"
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Main menu" "a step refused 3 times"
lw_expect_eq "$(steps_sent)" '*100# *100# *100# *100#' "the first step tried 4 times"
# ... but not for ever: 6 s after the switch
fresh
echo 100 >"$U/retry"
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1)" "$N: USSD stopped at step 1: retry operation." "a step refused through the window"
lw_expect_eq "$(zsets)" '1,0,0 6,0,0' "mode back after a refused step"
# an error on a step but the first is not retried
fresh
menu s109h '1 15' <<'EOF'
Menu
1 A
EOF
menu s109h_1 'ERR retry operation' </dev/null
mark
ussd "$A1" 'ussd *109# 1'
lw_expect_eq "$(steps_sent)" '*109# 1' "the second step is not retried"
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: USSD stopped at step 2: retry operation." "reply, error on step 2"

# --- R136: from the automatic mode (EDGE fallback) and back; R136c: wwan that was down stays down
fresh
echo 0,0,0 >"$T/modem/zsnt"
wwan_down
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(zsets)" '1,0,0 0,0,0' "automatic mode there and back"
lw_expect_eq "$(cat "$T/modem/zsnt")" 0,0,0 "automatic mode after"
lw_expect_eq "$(grep -c '^ifdown wwan' "$T/events")" 1 "ifdown always runs (R136a), also on an interface that reads down"
lw_expect_eq "$(grep -c '^ifup' "$T/events")" 0 "wwan was down, autostart off: no ifup"
is_up && lw_fail "wwan came up for a walk that found it down"
# R136a: a wwan whose setup fails and that netifd retries reads down between two retries, with autostart on;
# the walk stops the retries (ifdown, so no setup during it) and brings the interface back after
fresh
echo '{"up": false, "pending": false, "autostart": true}' >"$T/ifstatus/wwan.json"
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Main menu" "the walk runs between two retries"
lw_expect_eq "$(grep -c '^ifdown wwan' "$T/events")" 1 "ifdown before the walk"
lw_expect_eq "$(grep -c '^ifup wwan' "$T/events")" 1 "ifup after it: netifd will set it up again"
lw_expect_eq "$(grep '^if' "$T/events" | tr '\n' ' ')" 'ifdown wwan ifup wwan ' "ifdown first, ifup after"
lw_expect_grep "$U/log" 'begin \*100# .* wwan=down .* autostart=0'
lw_expect_eq "$(grep -c 'autostart=1' "$U/log")" 0 "no retry of a setup could run during a step"
grep -q '"autostart": *true' "$T/ifstatus/wwan.json" || lw_fail "autostart is not back after the walk"
# the read-back lags (R138: OK, then 1 for a while): written until read back
fresh
echo 3 >"$T/modem/zsnt-lag"
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "mode after a lagging read-back"
lw_expect_eq "$(zsets | sed 's/ 6,0,0 6,0,0 6,0,0 6,0,0/ 6,0,0*/')" '1,0,0 6,0,0*' "the mode written until the read gives it"
lw_expect_eq "$(hold_is)" tail "the hold ended: the mode is back"
lw_expect_no_grep "$T/syslog" 'not restored'
# a return that never holds: the syslog entry, the start state (R11) as at a start, no tail
fresh
echo 100 >"$T/modem/zsnt-ignore"
mark
ussd "$A1" 'ussd *100#'
lw_expect_grep "$T/syslog" 'lw-sms: modem mode not restored after USSD'
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Main menu" "the reply went out before the return ended"
lw_expect_eq "$(hold_is)" held "the hold is left to run out: no tail (R136d)"
lw_expect_grep "$T/syslog" "lw-modem-mode: mode '1,0,0', setting LTE-only (6,0,0)"
lw_expect_grep "$T/syslog" 'lw-sms: remote: ussd from .*mode not restored'
fresh
echo 0,0,0 >"$T/modem/zsnt"
echo 100 >"$T/modem/zsnt-ignore"
ussd "$A1" 'ussd *100#'
lw_expect_grep "$T/syslog" 'lw-sms: modem mode not restored after USSD'
lw_expect_eq "$(zsets | awk '{print $NF}')" 0,0,0 "from automatic mode: set automatic mode again (R22)"

# --- R136, R136a: the start state of a return that did not hold is bounded by the hold (7 min on the router,
# 20 s here, on the real clock): the modem's answer to its first command never comes, each attempt of the
# start routine takes the AT limit (10 s), and the whole of it, three attempts, would run to 30 s and more
export LW_UPTIME_FILE=/proc/uptime LW_USSD_HOLD=20 LW_USSD_HOLD_MAX=20 LW_USSD_AT=10
fresh
echo 100 >"$T/modem/zsnt-ignore"
key=$(printf %s 'AT+CPMS="ME","ME","ME"' | tr -c 'A-Za-z0-9' _)
echo HANG >"$T/at/$key"
mark
from "$A1" 'ussd *100#'
sleep 1
END=$(cut -d' ' -f1 "$HOLD")
# the worker's end, watched without a pass of the service (its scan would wait for the lock the cut command holds)
_w=0
until [ -f "$W/w/done" ] || [ "$_w" -ge 60 ]; do sleep 1; _w=$((_w + 1)); done
NOW=$(cut -d. -f1 /proc/uptime)
[ -f "$W/w/done" ] || lw_fail "the worker did not end in 60 s"
walk_wait
[ "$NOW" -le $((END + 3)) ] || lw_fail "the start state ran $((NOW - END)) s past the end of the hold"
lw_expect_grep "$T/syslog" 'lw-sms: modem mode not restored after USSD'
[ "$(hold_is)" != tail ] || lw_fail "a walk whose mode did not come back left a tail"
rm -f "$T/at/$key"
export LW_UPTIME_FILE=/lwtest/uptime LW_USSD_AT=3
unset LW_USSD_HOLD LW_USSD_HOLD_MAX
echo ok

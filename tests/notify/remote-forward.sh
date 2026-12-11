# R133, R133a, R133c, R133e, R133h: forwarding by SMS. `forward on [minutes]` forwards every new SMS
# of the store (not from an admin, not the shape of a router's reply) to the admin number as
# "<name>: SMS from <sender> at <HH:MM>" and the text on the next line, ASCII or UCS2 (the library
# is tests/notify/remote-text.sh), within 60 s, with or without internet; `forward off` and the end
# of the time stop it; the state is on flash and survives a restart; a failed forward is logged once
# and not repeated. All numbers and texts are made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
export LW_SMSCTL_MAX=1000
notify_setup ''
A1=+48000000001
A2=+48000000002
admins_set "$A1,$A2"
remote_on
lw_net up down
N='Home router'
RS=/etc/lw-notify/sms-remote
FWD=/etc/lw-notify/fwd
# the first scan of a new flash only records the store
passes 3
lw_expect_eq "$(sms_out)" 0 "SMS before anything"

# from SENDER TEXT [TIMESTAMP]: a new SMS arrives and two passes read it; the time is a few seconds old
from() { sms_cmd "$1" "$2" "${3-$(smsc_ts -5)}"; }
mark() { M=$(sms_out); }
expect_new() { lw_expect_eq "$(($(sms_out) - M))" "$1" "SMS sent since the mark ($2)"; }
fresh() { rm -f "$RS" "$FWD"; }
tcmd() {
    _tc=$1
    shift
    sh -c ". /usr/lib/lw/common.sh; . /usr/lib/lw/lang.sh; . /usr/lib/lw/notify.sh; . /usr/lib/lw/reboot.sh; . /usr/lib/lw/smsctl.sh
        . /usr/lib/lw/remote.sh; . /usr/lib/lw/remote-text.sh; . /usr/lib/lw/remote-fwd.sh
        nt_config || :; $_tc" sh "$@"
}
chat_has() { grep -l -- "$1" "$G"/sent/*.text 2>/dev/null | wc -l | tr -d ' '; }

# --- R133a, R133: forward on, the scenario of R133 (an SMS from Viber at 14:05)
mark
from "$A1" 'forward on'
expect_new 1 'forward on'
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding on for 30 min to this number." "reply of forward on"
lw_expect_eq "$(sms_to $((M + 1)))" 48000000001 "number of the reply"
[ -f "$FWD" ] || lw_fail "no state of forwarding on flash"
mark
from Viber 'Your code is 482193' '11/07/26 14:05:00'
expect_new 1 'the forwarded SMS'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000001 "number of the forwarded SMS"
lw_expect_eq "$(sms_text $((M + 1)))" "$N: SMS from Viber at 14:05
Your code is 482193" "text of the forwarded SMS"
lw_expect_eq "$(sms_enc $((M + 1)))" gsm "coding of the forwarded SMS"
lw_expect_eq "$(chat_has 482193)" 1 "the chat gets the SMS as usual"
# not twice
passes 4
expect_new 1 'more passes'
# an SMS of an earlier day shows the time only (R133; the date is for forward last, R133g)
mark
from Viber 'from yesterday' '11/06/26 23:59:00'
lw_expect_eq "$(sms_text $((M + 1)) | head -n 1)" "$N: SMS from Viber at 23:59" "an SMS of an earlier day"
# a number of 9 or more digits shows with +; a text with line breaks and a TAB
mark
from 48123456789 "$(printf 'Line one\r\nLine two\tend')"
expect_new 1 'a number as sender'
lw_expect_eq "$(sms_text $((M + 1)))" "$(printf '%s: SMS from +48123456789 at %s\nLine one\nLine two end' "$N" "$(date -u -d "@$(($(cat "$T/wall") - 7))" +%H:%M)")" \
    "a number, a CRLF and a TAB"
# Cyrillic goes as UCS2, as received (R133f)
mark
from MTS 'Ваш код 4821' '11/07/26 14:05:00'
expect_new 1 'a Cyrillic SMS'
lw_expect_eq "$(sms_text $((M + 1)))" "$N: SMS from MTS at 14:05
Ваш код 4821" "text of the UCS2 SMS"
lw_expect_eq "$(sms_enc $((M + 1)))" ucs2 "coding of the UCS2 SMS"
lw_expect_eq "$(sms_units $((M + 1)))" "$(printf '%s' "$N: SMS from MTS at 14:05
Ваш код 4821" | LC_ALL=C tr -d '\200-\277' | wc -c | tr -d ' ')" "characters of the UCS2 SMS"
# a long one: parts of at most 160 septets (R133d)
mark
from Bank "$(printf 'long %s' "$(printf 'word %.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30)")" '11/07/26 14:06:00'
expect_new 2 'a text of 2 SMS'
[ "$(sms_units $((M + 1)))" -le 160 ] && [ "$(sms_units $((M + 2)))" -le 160 ] || lw_fail "a part over 160 septets"
lw_expect_eq "$(sms_text $((M + 1)) | head -c 6)" '(1/2) ' "mark of part 1"
lw_expect_eq "$(sms_text $((M + 2)) | head -c 6)" '(2/2) ' "mark of part 2"

# --- R133: what is not forwarded: an admin's SMS, and the shape of a router's reply (D437)
mark
from "$A2" 'thanks, got it'
expect_new 1 'an SMS from the other admin'
case $(sms_body $((M + 1))) in "$N commands:"*) ;; *) lw_fail "the other admin's text was forwarded: $(sms_body $((M + 1)))" ;; esac
mark
from Viber "$N: internet OK, 4G good"
from Viber 'Other Box: internet down'
from Viber 'Other Box commands: status, reboot, forward on <min>'
expect_new 0 'the shape of a router reply'
# an SMS from a number that only ends like an admin's is a foreign number: forwarded
mark
from +49000000001 'hello from far'
expect_new 1 'a foreign number'
# a text that asks for forwarding to a number is only a text (D437)
_st=$(cat "$FWD")
mark
from Viber 'forward on +48999000111'
expect_new 1 'a text with forward on'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000001 "forwarded to the admin"
lw_expect_eq "$(cat "$FWD")" "$_st" "the state after a text from outside"
# a long SMS in parts is forwarded once, joined (R34g)
mark
sms_part 70 Viber "$(smsc_ts -5)" 777 1 2 'Hello '
passes 2
expect_new 0 'the first part alone'
sms_part 71 Viber "$(smsc_ts -4)" 777 2 2 'world'
passes 3
expect_new 1 'the joined SMS'
case $(sms_text $((M + 1))) in *'
Hello world') ;; *) lw_fail "the joined text: $(sms_text $((M + 1)))" ;; esac
passes 5
expect_new 1 'more passes after the parts'

# --- R133a: forward off, and the minutes
mark
from "$A1" 'forward off'
expect_new 1 'forward off'
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding off." "reply of forward off"
[ ! -e "$FWD" ] || lw_fail "the state of forwarding is still on flash"
mark
from Viber 'nobody hears'
expect_new 0 'an SMS after forward off'
lw_expect_eq "$(chat_has 'nobody hears')" 1 "the chat still gets it"
mark
from "$A2" 'forward off'
expect_new 1 'forward off when off'
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding off." "forward off when it is off"

# forward on 15: forwards for 15 min, not after 16 (acceptance 23.1)
fresh
mark
from "$A1" 'forward on 15'
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding on for 15 min to this number." "reply of forward on 15"
wall_add 840
lw_uptime_add 840
mark
from Viber 'at 14 minutes'
expect_new 1 'an SMS 14 min after the start'
wall_add 120
lw_uptime_add 120
: >"$T/syslog"
mark
from Viber 'at 16 minutes'
expect_new 0 'an SMS 16 min after the start'
lw_expect_grep "$T/syslog" 'lw-sms: remote: forward from \.\.\.001: ended, time is up'
[ ! -e "$FWD" ] || lw_fail "the state of an ended forwarding is still on flash"
# the range of minutes: 1 to 240, anything else changes nothing (D438)
fresh
from "$A1" 'forward on 5'
_st=$(cat "$FWD")
for m in 0 00 241 999 1000 5000000; do
    mark
    from "$A1" "forward on $m"
    expect_new 1 "forward on $m"
    lw_expect_eq "$(sms_body $((M + 1)))" "$N: forward on takes 1 to 240 min." "forward on $m"
    lw_expect_eq "$(cat "$FWD")" "$_st" "the state after forward on $m"
done
mark
from "$A1" 'forward on 240'
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding on for 240 min to this number." "forward on 240"
from "$A1" 'forward on 007'
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: forwarding on for 7 min to this number." "forward on 007"
from "$A1" 'forward on 1'
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: forwarding on for 1 min to this number." "forward on 1"

# --- R133e: what forward says
fresh
from "$A1" 'forward off'
mark
from "$A1" 'forward'
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding off, 29 SMS left today. Send forward on to turn it on." "forward when off"
fresh
from "$A1" 'forward on 15'
mark
from "$A1" 'forward'
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding on for 15 more min to ...001, 20 forwarded SMS left today." "forward when on"
wall_add 125
lw_uptime_add 125
from "$A2" 'forward'
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: forwarding on for 13 more min to ...001, 20 forwarded SMS left today." \
    "forward after 2 min, from the other admin"
# the lower of the two counts: 3 left of the 30, 20 of the 20
seed() { _i=0; while [ "$_i" -lt "$2" ]; do echo "$(($(cat "$T/wall") - 60)) $1" >>"$RS"; _i=$((_i + 1)); done; }
rm -f "$RS"
seed o 26
from "$A1" 'forward'
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: forwarding on for 13 more min to ...001, 4 forwarded SMS left today." \
    "forward with 26 SMS counted"
rm -f "$RS"
seed f 17
from "$A1" 'forward'
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: forwarding on for 13 more min to ...001, 3 forwarded SMS left today." \
    "forward with 17 forwarded"

# --- R133h: forward on from another admin moves forwarding, the first number is told after the reply
fresh
from "$A1" 'forward on 20'
mark
from "$A2" 'forward on 10'
expect_new 2 'forward on from the other admin'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000002 "the reply goes first, to the admin who sent the command"
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding on for 10 min to this number." "reply of the other admin"
lw_expect_eq "$(sms_to $((M + 2)))" 48000000001 "the notice goes to the number moved away from"
lw_expect_eq "$(sms_body $((M + 2)))" "$N: forwarding moved to ...002." "notice of R133h"
mark
from Viber 'for the second admin'
expect_new 1 'an SMS after the move'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000002 "forwarded to the new number"
# a later forward on from the same number replaces its end and tells nobody
mark
from "$A2" 'forward on 30'
expect_new 1 'forward on from the same admin'
# forward off from any admin ends it
mark
from "$A1" 'forward off'
expect_new 1 'forward off from the other admin'
mark
from Viber 'for nobody'
expect_new 0 'an SMS after forward off from the other admin'
# a notice is a reply: it is counted (R137)
fresh
from "$A1" 'forward on'
rm -f "$RS"
from "$A2" 'forward on'
lw_expect_eq "$(wc -l <"$RS" | tr -d ' ')" 2 "the reply and the notice are counted"

# --- no Telegram (SMS control alone, R46d) and Telegram unreachable: forwarding does not need either
fresh
from "$A1" 'forward on'
echo down >"$G/net"
mark
from Viber 'while the chat is down'
expect_new 1 'an SMS with Telegram down'
lw_expect_eq "$(chat_has 'while the chat is down')" 0 "nothing reached the chat"
echo up >"$G/net"
passes 3
lw_expect_eq "$(chat_has 'while the chat is down')" 1 "the chat gets it once Telegram is back"
expect_new 1 'the chat is not another forward'
uci -q delete lonewrt.notify.token
uci -q delete lonewrt.notify.chat
uci -q commit lonewrt
mark
from Viber 'no chat at all'
expect_new 1 'an SMS with no chat configured'
lw_expect_eq "$(sms_text $((M + 1)) | tail -n 1)" 'no chat at all' "text with no chat"
sms_part 90 Viber "$(smsc_ts -5)" 888 1 2 'half '
passes 2
mark
passes 3
expect_new 0 'a text in parts, one part missing, no chat'
sms_part 91 Viber "$(smsc_ts -4)" 888 2 2 'and half'
passes 3
expect_new 1 'a text in parts with no chat, joined'
case $(sms_text "$(sms_out)") in *'
half and half') ;; *) lw_fail "the joined text with no chat: $(sms_text "$(sms_out)")" ;; esac
uci -q set lonewrt.notify.token="$TG_TOKEN"
uci -q set lonewrt.notify.chat="$TG_CHAT"
uci -q commit lonewrt

# --- R133: a forward that fails is logged once and not repeated (R46c)
fresh
from "$A1" 'forward on'
echo FAIL >"$T/at/SEND"
: >"$T/syslog"
: >"$T/at-calls"
from Viber 'this one fails'
passes 5
lw_expect_eq "$(grep -c 'lw-sms: remote: SMS not sent' "$T/syslog")" 1 "entries of the failed forward"
lw_expect_eq "$(grep -c ' send ' "$T/at-calls")" 1 "attempts to forward"
rm -f "$T/at/SEND"
mark
from Viber 'and the next one goes'
expect_new 1 'the SMS after the failure'
no_orphans

# the first scan after a flash only records the store: nothing waiting in it is forwarded
fresh
from "$A1" 'forward on'
rm -f /etc/lw-notify/seen
rm -rf /tmp/lw-notify
sms_put Viber 'waiting in the store at the first scan'
mark
passes 3
expect_new 0 'the first scan after a flash'
mark
from Viber 'the next one'
expect_new 1 'an SMS after the first scan'
# an SMS the scan hands out again (the balance rule gives one back, R104k) is forwarded once
fresh
from "$A1" 'forward on'
mark
tcmd 'NT_FROM=Viber NT_TS="11/07/26 11:21:00" NT_TEXT="given back"; rs_collect abc123; rs_collect abc123; rs_tick'
expect_new 1 'a key collected twice'

# --- R133c: the state is not on a keep list, so a flash ends forwarding (decision of the slice)
fresh
from "$A1" 'forward on'
[ -f "$FWD" ] || lw_fail "no state to test the keep list with"
! sysupgrade -l | grep -q '^/etc/lw-notify/fwd$' || lw_fail "the state of forwarding is on a keep list"
! grep -rq 'lw-notify/fwd' /fw/src/files/lib/upgrade/keep.d || lw_fail "fwd is named in keep.d"

# --- R133c: forwarding survives a restart of the router; with no NTP time and a clock behind it ends
# at the stored end or when the router has run 30 min, whichever comes first
fresh
from "$A1" 'forward on 240'
lw_expect_grep "$FWD" '^num=+48000000001$'
reboot_sim 90
ntp_off
wall_set '2026-11-07 09:30'
passes 3
mark
from Viber 'after the restart, clock behind'
expect_new 1 'an SMS right after a restart without NTP time'
lw_uptime_set 1790
mark
from Viber 'at 29 min 50 s'
expect_new 1 'an SMS 29 min 50 s after the start'
lw_uptime_set 1810
: >"$T/syslog"
mark
from Viber 'at 30 min'
expect_new 0 'an SMS 30 min after the start with no NTP time'
lw_expect_grep "$T/syslog" 'lw-sms: remote: forward from \.\.\.001: ended, time is up'
[ ! -e "$FWD" ] || lw_fail "the state stayed on flash after the end"
# with NTP time after the restart the stored end counts, not the 30 min
fresh
from "$A1" 'forward on 240'
reboot_sim 90
ntp_on
passes 3
lw_uptime_set 5000
mark
from Viber 'with NTP time, 80 min after the start'
expect_new 1 'an SMS after the restart with NTP time'
# a stored end in the past after a restart: over at once
wall_add 15000
lw_uptime_add 15000
mark
from Viber 'past the end'
expect_new 0 'an SMS past the stored end'
# a restart of the service alone (same boot, no NTP time, a long uptime) is no restart of the router
fresh
ntp_off
lw_uptime_set 9000
from "$A1" 'forward on 240'
rm -rf /tmp/lw-notify
passes 3
mark
from Viber 'service restarted, router not'
expect_new 1 'an SMS after a restart of the service alone'
ntp_on
echo ok

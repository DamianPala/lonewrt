# R134, R134a, R134b, R134c, R133h, R137b, R137d, R137e, D69: the `sms` command of remote SIM control.
# An admin's `sms <number> <text>` sends the text as it is, to the number, through the one counted
# send (rs_send) and replies `SMS sent to <number>.` or `SMS to <number> not sent, <words>.`; the
# refusals of R134b send nothing; a send that went out starts the window of R134a, so the operator's
# answer comes back to the admin for 10 min, with the notice of R133h when it moves forwarding; an sms
# that is the preset's balance query counts as one for the balance rule (R36). The real tool's PDUs
# are the business of tests/notify/remote-send.sh (R138c). All numbers and texts are made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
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
passes 3

from() { sms_cmd "$1" "$2" "${3-$(smsc_ts -5)}"; }
mark() { M=$(sms_out); }
expect_new() { lw_expect_eq "$(($(sms_out) - M))" "$1" "SMS sent since the mark ($2)"; }
to_n() { sms_to $((M + $1)); }
body_n() { sms_body $((M + $1)); }
seed() { _i=0; while [ "$_i" -lt "$2" ]; do echo "$(($(cat "$T/wall") - 60)) $1" >>"$RS"; _i=$((_i + 1)); done; }
used() { if [ -f "$RS" ]; then wc -l <"$RS" | tr -d ' '; else echo 0; fi; }
used_f() { if [ -f "$RS" ]; then grep -c ' f$' "$RS" || :; else echo 0; fi; }
fresh() { rm -f "$RS" "$FWD"; : >"$T/syslog"; }
no_window() { [ ! -e "$FWD" ] || ! grep -q wnum "$FWD" || lw_fail "a window is running: $*"; }
tcmd() {
    _tc=$1
    shift
    sh -c ". /usr/lib/lw/common.sh; . /usr/lib/lw/lang.sh; . /usr/lib/lw/notify.sh; . /usr/lib/lw/operators.sh; . /usr/lib/lw/balance.sh; . /usr/lib/lw/reboot.sh; . /usr/lib/lw/smsctl.sh
        . /usr/lib/lw/remote.sh; . /usr/lib/lw/remote-text.sh; . /usr/lib/lw/remote-fwd.sh
        nt_config || :; $_tc" sh "$@"
}

# --- R134: the text goes as it is, to the number, and the admin is told; the SMS and the reply count
fresh
mark
TEXT='Hello  there, [end] 50% (a+b)=c; <x> & ~|^_#@ {y} Ok'
from "$A1" "sms +38267123456 $TEXT"
expect_new 2 'an sms: the SMS and the reply'
lw_expect_eq "$(to_n 1)" 38267123456 "number of the SMS (the + is dropped, D69)"
lw_expect_eq "$(sms_text $((M + 1)))" "$TEXT" "text of the SMS: as written, inner spaces and signs kept"
lw_expect_eq "$(sms_enc $((M + 1)))" gsm "coding of the SMS"
lw_expect_eq "$(to_n 2)" 48000000001 "number of the reply"
lw_expect_eq "$(body_n 2)" "$N: SMS sent to +38267123456." "reply"
lw_expect_eq "$(used)" 2 "count after the SMS and its reply"
lw_expect_eq "$(grep -c ' o$' "$RS")" 2 "both are counted as other than forwarded"
lw_expect_eq "$(grep -c 'lw-sms: remote: sms from' "$T/syslog")" 1 "syslog entries of the command"
lw_expect_grep "$T/syslog" 'lw-sms: remote: sms from \.\.\.001 38267123456: sent'
lw_expect_no_grep "$T/syslog" 'Hello'
# a number as written: with no + the reply says so, a short number needs none
mark
from "$A1" 'sms 4040 hi'
lw_expect_eq "$(body_n 2)" "$N: SMS sent to 4040." "reply to a short number"
lw_expect_eq "$(to_n 1)" 4040 "number of the SMS to a short number"
from "$A1" 'SMS   +4040   hi again '
lw_expect_eq "$(sms_to "$(($(sms_out) - 1))")" 4040 "number written with + and short"
lw_expect_eq "$(sms_text "$(($(sms_out) - 1))")" 'hi again' "text with spaces around it"
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: SMS sent to +4040." "reply to +4040"
# a text that fills a whole SMS: the command came in one SMS, so the text is sent whole
fresh
mark
LONG=$(printf '%s' 'abcdefghij' 'abcdefghij' 'abcdefghij' 'abcdefghij' 'abcdefghij' 'abcdefghij' 'abcdefghij' 'abcdefghij' \
    'abcdefghij' 'abcdefghij' 'abcdefghij' 'abcdefghij' 'abcdefghij' 'abcdefghij' 'abcdefghij' 'abcdefghij' | cut -c1-151)
from "$A1" "sms 4040 $LONG"
expect_new 2 'an sms of 160 characters'
lw_expect_eq "$(sms_text $((M + 1)))" "$LONG" "the longest text"
lw_expect_eq "$(sms_units $((M + 1)))" 151 "units of the longest text"

# --- R134a: the answer comes back to the admin for 10 min after the send, then not
fresh
mark
from "$A1" 'sms 4040 Racun'
grep -q "^wnum=$A1\$" "$FWD" || lw_fail "no window of the admin after the send"
lw_expect_grep "$T/syslog" 'lw-sms: remote: window from \.\.\.001: started'
mark
wall_add 120
lw_uptime_add 120
sms_in 90 4040 "$(smsc_ts)" 'Your balance is fine.'
passes 2
expect_new 1 'the answer at +2 min'
lw_expect_eq "$(to_n 1)" 48000000001 "the answer goes to the admin"
lw_expect_eq "$(sms_text $((M + 1)) | tail -n 1)" 'Your balance is fine.' "the answer's text"
case $(sms_text $((M + 1)) | head -n 1) in "$N: SMS from 4040 at "*) ;; *) lw_fail "the answer's first line" ;; esac
lw_expect_eq "$(used)" 3 "count after the answer: the SMS, its reply, the answer"
mark
wall_add 700
lw_uptime_add 700
sms_in 91 4040 "$(smsc_ts)" 'A late answer'
passes 2
expect_new 0 'an answer after the window'
lw_expect_grep "$T/syslog" 'lw-sms: remote: window from \.\.\.001: ended, time is up'
# R137d: after 20 forwarded SMS the window still forwards, and the count grows by 3
fresh
seed f 20
mark
from "$A1" 'sms 1467 TEXT'
wall_add 120
lw_uptime_add 120
sms_in 92 1467 "$(smsc_ts)" 'Done'
passes 2
expect_new 3 'the SMS, its reply and the answer after 20 forwarded'
lw_expect_eq "$(to_n 3)" 48000000001 "the answer after 20 forwarded"
lw_expect_eq "$(used)" 23 "count after the scenario of R137d"
lw_expect_eq "$(used_f)" 20 "forwarded count after it"

# --- R133h: a window moves the forwarding of another number, and tells it after the reply
fresh
from "$A1" 'forward on'
mark
from "$A2" 'sms 4040 x'
expect_new 3 'an sms of A2 while forwarding goes to A1'
lw_expect_eq "$(to_n 1)" 4040 "the SMS comes first"
lw_expect_eq "$(to_n 2)" 48000000002 "then the reply to the admin"
lw_expect_eq "$(to_n 3)" 48000000001 "then the notice to the number forwarding goes to"
lw_expect_eq "$(body_n 3)" "$N: forwarding moved to ...002 for a while, then back to you." "notice of R133h"
lw_expect_eq "$(used)" 4 "count: the reply of forward on, the SMS, its reply, the notice"
# a new window replaces that one and tells its number
mark
from "$A1" 'sms 4041 y'
expect_new 3 'an sms of A1 while the window of A2 runs'
lw_expect_eq "$(to_n 2)" 48000000001 "reply to A1"
lw_expect_eq "$(to_n 3)" 48000000002 "notice to the number whose window was replaced"
lw_expect_eq "$(body_n 3)" "$N: forwarding moved to ...001." "notice of a replaced window"
# the window ends: forwarding goes back to the number of forward on (A1) until its end
wall_add 700
lw_uptime_add 700
mark
sms_in 93 Viber "$(smsc_ts)" 'after the window'
passes 2
expect_new 1 'an SMS after the window'
lw_expect_eq "$(to_n 1)" 48000000001 "forwarding is back at the number of forward on"
# the number forwarding goes to sends an sms: its window moves nothing and tells nobody
fresh
from "$A1" 'forward on'
mark
from "$A1" 'sms 4040 x'
expect_new 2 'an sms of the number forwarding goes to'

# --- R134b: what the router cannot send as written sends nothing, starts no window and costs one reply
NOPLUS="$N: SMS not sent, write the number with + and its country code."
CHARS="$N: SMS not sent, use only letters without accents, digits and common signs."
refuse() {
    fresh
    mark
    from "$A1" "$1"
    expect_new 1 "'$1' is refused"
    lw_expect_eq "$(to_n 1)" 48000000001 "the reason goes to the admin ('$1')"
    lw_expect_eq "$(body_n 1)" "$2" "reason for '$1'"
    lw_expect_eq "$(used)" 1 "count after '$1': the reply only"
    no_window "after '$1'"
}
refuse 'sms 4155550100 hello' "$NOPLUS"
refuse 'sms 123456 hello' "$NOPLUS"
refuse 'sms +38267123456 caf`e' "$CHARS"
refuse 'sms +38267123456 čau' "$CHARS"
refuse 'sms +38267123456 Ваш код' "$CHARS"
refuse 'sms 4040 line\none' "$CHARS"

# --- R134: the error in words; nothing goes out, no window, and the SMS and the reply are counted
fails() {
    fresh
    echo "$1" >"$T/at/SEND"
    mark
    from "$A1" 'sms +38267123456 secrettext'
    rm -f "$T/at/SEND"
    expect_new 1 "a send that failed ($1)"
    lw_expect_eq "$(body_n 1)" "$N: SMS to +38267123456 not sent, $2." "reply to '$1'"
    lw_expect_eq "$(to_n 1)" 48000000001 "the failure goes to the admin ('$1')"
    lw_expect_eq "$(used)" 2 "count after '$1': the SMS counted before the send, and the reply"
    no_window "after '$1'"
    lw_expect_grep "$T/syslog" "lw-sms: remote: sms from \\.\\.\\.001 38267123456: not sent, $2"
    lw_expect_no_grep "$T/syslog" secrettext
}
fails 'CODE 21' 'rejected by the network'
fails 'CODE 28' 'unknown number'
fails 'CODE 38' 'network out of order'
fails 'CODE 42' 'network busy'
fails 'CODE 50' "not allowed by the SIM's plan"
fails 'CODE 330' 'no message centre number'
fails 'CODE 500' 'modem error'
fails 'CODE 077' 'the modem gave error 77'
fails 'CODE 12345' 'the modem gave an error'
fails 'CMDERR' 'the modem refused the command'
fails 'NOANSWER' 'the modem did not answer'
# a tool that does not answer within our limit
tcmd 'rs_err_words 124 ""' | grep -qx 'the modem did not answer' || lw_fail "words of a timeout"
tcmd 'rs_err_words 1 ""' | grep -qx 'the modem gave an error' || lw_fail "words of a failure with no text"
# every word fits the reply into one SMS, with a 20-character name and the longest number
for c in 1 8 10 21 27 28 29 30 38 41 42 47 50 69 300 302 303 304 305 310 311 313 314 320 322 330 331 332 500 9; do
    w=$(tcmd 'rs_err_words 1 "sms not sent, code: $1"' "$c")
    r="ABCDEFGHIJKLMNOPQRST: SMS to +123456789012345 not sent, $w."
    [ "${#r}" -le 160 ] || lw_fail "reply for code $c is longer than one SMS: $r"
    [ -n "$w" ] || lw_fail "no words for code $c"
done
# the same through the service, with that name
uci -q set lonewrt.notify.router_name='ABCDEFGHIJKLMNOPQRST'
uci -q commit lonewrt
passes 2
fresh
echo 'CODE 27' >"$T/at/SEND"
mark
from "$A1" 'sms +123456789012345 hi'
lw_expect_eq "$(body_n 1)" 'ABCDEFGHIJKLMNOPQRST: SMS to +123456789012345 not sent, the destination is out of service.' "reply with the longest name"
uci -q set lonewrt.notify.router_name='Home router'
uci -q commit lonewrt
passes 2

# --- R137e: room for the SMS, its reply and the answer; otherwise nothing is sent
fresh
seed o 27
mark
from "$A1" 'sms 4040 hi'
expect_new 2 'sms with 3 left'
fresh
seed o 28
mark
from "$A1" 'sms 4040 hi'
expect_new 1 'sms with 2 left'
lw_expect_eq "$(body_n 1)" "$N: only 2 SMS left today, too few for this. Nothing sent." "reply with 2 left"
no_window 'with 2 left'
lw_expect_grep "$T/syslog" 'lw-sms: remote: sms from \.\.\.001 4040: refused, no room'
# the notice of R133h needs its SMS too: forwarding is on for A2 and A1's window would move it
fresh
from "$A2" 'forward on'
seed o 26
mark
from "$A1" 'sms 4040 hi'
expect_new 1 'sms with 3 left that would move forwarding'
lw_expect_eq "$(body_n 1)" "$N: only 3 SMS left today, too few for this. Nothing sent." "the notice of R133h counts for the room"
# at 30 nothing runs and nothing is answered
fresh
seed o 30
mark
from "$A1" 'sms 4040 hi'
expect_new 0 'sms with none left'

# --- R134c: an sms that is the preset's balance query counts as one for the balance rule
bal_pending_channel() { head -n 1 /tmp/lw-balance/pending 2>/dev/null | cut -d' ' -f2; }
fresh
rm -rf /tmp/lw-balance
mark
from "$A1" 'sms 1466 RACUN'
expect_new 2 'the balance query and its reply'
lw_expect_eq "$(sms_to $((M + 1))) $(sms_text $((M + 1)))" '1466 RACUN' "the query SMS"
lw_expect_eq "$(body_n 2)" "$N: SMS sent to 1466." "reply to the balance query"
lw_expect_eq "$(bal_pending_channel)" sms "channel of the pending query"
lw_expect_eq "$(head -n 1 /tmp/lw-balance/pending | cut -d' ' -f3)" 29702 "operator of the pending query"
lw_expect_eq "$(used)" 2 "count after the balance query and its reply: counted once"
lw_expect_eq "$(grep -c ' o$' "$RS")" 2 "kinds of the balance query and its reply"
grep -q "^wnum=$A1\$" "$FWD" || lw_fail "no window after the balance query"
lw_expect_grep "$T/syslog" 'lw-sms: remote: sms from \.\.\.001 1466: sent'
# the answer: the last known balance is set, the chat gets it as an ordinary SMS, the admin by the window
mark
n_chat=$(sent)
sms_in 94 1466 "$(smsc_ts)" 'Imate: 12.34 do 05.01.; '
passes 2
lw_expect_eq "$(cut -d'|' -f1 /etc/lw-balance/lastbal)" 12.34 "last known balance from the answer to an sms"
lw_expect_eq "$(($(sent) - n_chat))" 1 "chat messages for the answer"
expect_last 'Imate: 12.34 do 05.01.'
case $(last_text) in *'Balance'*) lw_fail "the answer to an sms came as the balance message: $(last_text)" ;; esac
expect_new 1 'the answer forwarded to the admin'
lw_expect_eq "$(to_n 1)" 48000000001 "the forwarded answer"
tg_push "$TG_CHAT" /status
pass
expect_last '12.34'
# a second one so soon is not sent: the balance rule's rate limit (R113c), told in words
mark
from "$A1" 'sms 1466 RACUN'
expect_new 1 'a second balance query within 2 min'
lw_expect_eq "$(body_n 1)" "$N: SMS to 1466 not sent, a balance query went out a moment ago." "reply to a rate limited query"
# not the query: another case, another number, another text
lw_uptime_add 700
wall_add 700
cp /tmp/lw-balance/pending "$T/pending.1"
mark
from "$A1" 'sms 1466 racun'
from "$A1" 'sms 1467 RACUN'
from "$A1" 'sms 1466 RACUN now'
expect_new 6 'three texts that are not the query'
cmp -s /tmp/lw-balance/pending "$T/pending.1" || lw_fail "a text that is not the query made a pending query"
n_chat=$(sent)
sms_in 95 1466 "$(smsc_ts)" 'Imate: 99.00 do 05.01.; '
passes 2
lw_expect_eq "$(cut -d'|' -f1 /etc/lw-balance/lastbal)" 12.34 "an answer to a text that is not the query leaves the balance"
lw_expect_eq "$(($(sent) - n_chat))" 1 "chat messages for an answer to a text that is not the query"
# the number with a + is the same number
lw_uptime_add 700
wall_add 700
mark
before=$(head -n 1 /tmp/lw-balance/pending)
from "$A1" 'sms +1466 RACUN'
expect_new 2 'the query written with a +'
lw_expect_eq "$(bal_pending_channel)" sms "channel after +1466"
[ "$(head -n 1 /tmp/lw-balance/pending)" != "$before" ] || lw_fail "no new pending query after sms +1466 RACUN"
# the query of an sms waits for a busy modem as the bot's does, where LuCI's click does not (R113a)
lw_uptime_add 700
wall_add 700
fresh
( flock /tmp/lw-at.lock sleep 1 ) &
while flock -n /tmp/lw-at.lock true; do :; done
r=$(tcmd 'RS_ADMIN=$1; bal_query sms' "$A1")
wait
case $r in ok\|*) ;; *) lw_fail "the query of an sms did not wait for the busy modem: $r" ;; esac
# a /balance of the chat that joined the pending query gets its answer as the balance message, once
tg_push "$TG_CHAT" /balance
pass
sms_in 96 1466 "$(smsc_ts)" 'Imate: 20.00 do 05.01.; '
passes 2
lw_expect_eq "$(cut -d'|' -f1 /etc/lw-balance/lastbal)" 20.00 "balance after the answer both asked for"
lw_expect_eq "$(grep -l 'Imate: 20.00' "$G"/sent/*.text "$G"/edits/*.text 2>/dev/null | wc -l | tr -d ' ')" 1 "messages with the answer both asked for"
# an answer below the threshold: the warning of the balance rule, and not a second message
lw_uptime_add 700
wall_add 700
from "$A1" 'sms 1466 RACUN'
n_chat=$(sent)
sms_in 97 1466 "$(smsc_ts)" 'Imate: 0.50 do 05.01.; '
passes 2
lw_expect_eq "$(($(sent) - n_chat))" 1 "chat messages for a low answer"
expect_last 'Top up at least 7.50 EUR'
# a balance query the network refuses: its error in words, no pending query, no window, not tried again
lw_uptime_add 700
wall_add 700
fresh
cp /tmp/lw-balance/pending "$T/pending.2"
echo 'CODE 21' >"$T/at/SEND"
mark
from "$A1" 'sms 1466 RACUN'
rm -f "$T/at/SEND"
expect_new 1 'a balance query that failed: the reply only'
lw_expect_eq "$(body_n 1)" "$N: SMS to 1466 not sent, rejected by the network." "reply to a failed balance query"
cmp -s /tmp/lw-balance/pending "$T/pending.2" || lw_fail "a failed balance query made a pending query"
lw_expect_eq "$(used)" 2 "count after a failed balance query: the query and its reply"
no_window 'after a failed balance query'
echo ok

# R137, R137b, R137c, R137e, R137f: the daily count of remote SIM control. At most 30 SMS a day
# (replies, SMS of `sms`, forwarded SMS), of which 20 forwarded; the count is a file on flash with
# one line per SMS, apart from the replies of SMS control (R46c), over the rolling day, written
# before the send and only for a sent SMS, and it survives a restart. At 20 forwarded SMS
# `forward on` is refused; at 30 no command runs or gets a reply; `sms` and `ussd` run only while
# the count leaves room for their SMS. All numbers here are made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
export LW_SMSCTL_MAX=1000
notify_setup ''
ussd_idle_worker
A1=+48000000001
A2=+48000000002
admins_set "$A1,$A2"
remote_on
lw_net up down
RS=/etc/lw-notify/sms-remote
N='Home router'
sms_in 0 +48000000001 '11/07/26 10:00:00' 'old'
passes 3

# seed KIND COUNT [AGE]: COUNT entries of KIND, AGE seconds old, as earlier sends left them
seed() {
    _i=0
    while [ "$_i" -lt "$2" ]; do
        echo "$(($(cat "$T/wall") - ${3:-60})) $1" >>"$RS"
        _i=$((_i + 1))
    done
}
used() { if [ -f "$RS" ]; then wc -l <"$RS" | tr -d ' '; else echo 0; fi; }
used_f() { if [ -f "$RS" ]; then grep -c ' f$' "$RS" || :; else echo 0; fi; }
# say SENDER TEXT: the command arrives and is answered or not
say() { sms_cmd "$1" "$2" "$(smsc_ts -5)"; }
# expect_new N: N more SMS since the last mark; mark: the count so far
mark() { M=$(sms_out); }
expect_new() { lw_expect_eq "$(($(sms_out) - M))" "$1" "SMS sent since the mark ($2)"; }
body_n() { sms_body $((M + $1)); }
to_n() { sms_to $((M + $1)); }

USE_FWD="$N: use forward on, forward on <minutes>, forward off, forward last <n> or forward."
ROOM2="$N: only 2 SMS left today, too few for this. Nothing sent."
LIM30="$N: 30 SMS today, the daily limit. No replies until tomorrow."

# --- R137c: 19 forwarded SMS: forward on still runs; 20: it is refused, and the reply counts
rm -f "$RS"
seed f 19
: >"$T/syslog"
mark
say "$A1" 'forward on'
expect_new 1 'forward on at 19 forwarded'
lw_expect_eq "$(body_n 1)" "$N: forwarding on for 30 min to this number." "forward on at 19 forwarded"
lw_expect_grep "$T/syslog" 'lw-sms: remote: forward from \.\.\.001 on 30: started'
lw_expect_eq "$(used)" 20 "count after the reply of forward on"
lw_expect_eq "$(used_f)" 19 "forwarded count after the reply of forward on"
rm -f /etc/lw-notify/fwd
seed f 1
mark
say "$A1" 'forward on 15'
expect_new 1 'forward on at 20 forwarded'
lw_expect_eq "$(body_n 1)" "$N: 20 SMS forwarded today, forward on works again tomorrow." "R137c text"
lw_expect_eq "$(to_n 1)" 48000000001 "number of the R137c reply"
lw_expect_eq "$(used)" 22 "count after the refusal (a reply counts)"
lw_expect_eq "$(used_f)" 20 "forwarded count after the refusal (a reply is not forwarded)"
# the others still run at 20; only turning forwarding on is refused
: >"$T/syslog"
mark
say "$A2" 'forward off'
say "$A2" 'forward'
say "$A2" 'forward last 2'
say "$A2" 'ussd *123#'
passes 2
say "$A2" 'sms 4040 hi'
expect_new 5 'commands at 20 forwarded'
lw_expect_eq "$(body_n 1)" "$N: forwarding off." "forward off at 20 forwarded"
lw_expect_eq "$(body_n 3)" "$N: no SMS to forward." "forward last at 20 forwarded"
lw_expect_eq "$(body_n 4)" "hi" "the sms at 20 forwarded"
lw_expect_eq "$(body_n 5)" "$N: SMS sent to 4040." "the reply of the sms at 20 forwarded"
lw_expect_grep "$T/syslog" 'lw-sms: remote: sms from \.\.\.002 4040: sent'
lw_expect_eq "$(grep -c 'remote: ussd from.*ok, session ended' "$T/syslog")" 1 "entry of the ussd, which runs at 20 forwarded"
# entries older than a day are not counted
rm -f "$RS"
seed f 20 86500
mark
say "$A1" 'forward on'
expect_new 1 'forward on with the 20 a day old'
lw_expect_eq "$(body_n 1)" "$N: forwarding on for 30 min to this number." "forward on with the 20 a day old"
rm -f /etc/lw-notify/fwd

# --- R137f: the SMS that makes 30 gets the notice, which the count does not include; then silence
rm -f "$RS"
seed o 28
mark
say "$A2" 'forward now'
expect_new 1 'the 29th'
lw_expect_eq "$(body_n 1)" "$USE_FWD" "the 29th SMS"
lw_expect_eq "$(used)" 29 "count at 29"
say "$A1" 'forward now'
expect_new 3 'the 30th and its notice'
lw_expect_eq "$(body_n 2)" "$USE_FWD" "the 30th SMS"
lw_expect_eq "$(body_n 3)" "$LIM30" "the notice of R137f"
lw_expect_eq "$(to_n 3)" 48000000001 "the notice goes to the admin whose command sent the 30th"
lw_expect_eq "$(used)" 30 "count after the notice"
# no command runs or gets a reply until the next day; one syslog entry for it
: >"$T/syslog"
say "$A1" 'forward now'
say "$A2" 'ussd *123#'
passes 2
say "$A2" 'sms 4040 hi'
say "$A1" 'forward on'
expect_new 3 'commands after the 30'
lw_expect_eq "$(used)" 30 "count after commands over the limit"
lw_expect_no_grep "$T/syslog" 'ok, session ended'
lw_expect_eq "$(grep -c 'lw-sms: remote: 30 SMS in the last day' "$T/syslog")" 1 "limit entries"
# SMS control (R46c) goes on: its own count, its own limit
say "$A1" 'help'
expect_new 4 'help over the remote limit'
lw_expect_eq "$(body_n 4)" "$N commands: status, reboot, forward on <min>, forward off, forward last <n>, sms <number> <text>, ussd <code>, ussd <choice>" "help over the remote limit"
lw_expect_eq "$(used)" 30 "count after help"
# a day later (the entries are 60 s old at the seed, plus the passes) the count starts again
wall_add 86400
lw_uptime_add 86400
mark
say "$A1" 'forward now'
expect_new 1 'a day later'
lw_expect_eq "$(used)" 1 "count a day later: the old entries are out of the file"

# --- R137e: sms needs room for 3 SMS, ussd for 4; the usage replies only for themselves
rm -f "$RS"
seed o 27
: >"$T/syslog"
mark
say "$A1" 'sms 4040 hi'
expect_new 2 'sms with 3 left: the SMS and its reply'
lw_expect_grep "$T/syslog" 'lw-sms: remote: sms from \.\.\.001 4040: sent'
rm -f "$RS"
seed o 28
mark
say "$A1" 'sms 4040 hi'
expect_new 1 'sms with 2 left'
lw_expect_eq "$(body_n 1)" "$ROOM2" "sms with 2 left"
lw_expect_eq "$(used)" 29 "count after the room reply"
rm -f "$RS"
seed o 26
mark
say "$A1" 'ussd *123#'
expect_new 0 'ussd with 4 left'
rm -f "$RS"
seed o 27
mark
say "$A1" 'ussd *123#'
expect_new 1 'ussd with 3 left'
lw_expect_eq "$(body_n 1)" "$N: only 3 SMS left today, too few for this. Nothing sent." "ussd with 3 left"
# the scenario of R137e: 28 sent, ussd comes, no step is sent, the admin gets the reason
rm -f "$RS"
seed o 28
: >"$T/syslog"
mark
say "$A1" 'ussd *123#'
lw_expect_eq "$(body_n 1)" "$ROOM2" "R137e scenario"
lw_expect_no_grep "$T/syslog" 'ok, session ended'
lw_expect_no_grep "$T/at-calls" 'CUSD'
lw_expect_grep "$T/syslog" 'lw-sms: remote: ussd from \.\.\.001 \*123#: refused, no room'
# at 29 the room reply is the last SMS but one: "only 1", then the 30th with its notice; at 30 nothing
say "$A1" 'ussd *123#'
lw_expect_eq "$(body_n 2)" "$N: only 1 SMS left today, too few for this. Nothing sent." "ussd with 1 left"
lw_expect_eq "$(body_n 3)" "$LIM30" "notice after the room reply"
say "$A1" 'ussd *123#'
expect_new 3 'ussd with none left'
# a usage reply needs room for itself only
rm -f "$RS"
seed o 29
mark
say "$A1" 'ussd'
expect_new 2 'usage reply at 29'
lw_expect_eq "$(body_n 2)" "$LIM30" "notice after the usage reply at 29"

# --- the count survives a restart, and is kept in the same file
rm -f "$RS"
seed o 29
reboot_sim 90
ntp_on
mark
say "$A1" 'forward now'
expect_new 2 'reply at 29 after a restart'
lw_expect_eq "$(body_n 2)" "$LIM30" "notice after a restart"
lw_expect_eq "$(used)" 30 "count after a restart"
# the lines are "<time> <f|o>"
[ "$(grep -cE '^[0-9]+ [fo]$' "$RS")" = 30 ] || lw_fail "a line of the counter has another shape"

# --- written only for a sent SMS; SMS control keeps its own file
rm -f "$RS" /etc/lw-notify/sms-replies
mark
say "$A1" 'ussd *123#'
say "$A1" 'status'
say "$A1" 'help'
[ ! -e "$RS" ] || lw_fail "the remote counter was written for a command with no SMS, or for an SMS of R46c"
lw_expect_eq "$(wc -l </etc/lw-notify/sms-replies | tr -d ' ')" 2 "replies of R46c"
say "$A1" 'forward now'
lw_expect_eq "$(used)" 1 "remote count after one reply"
lw_expect_eq "$(wc -l </etc/lw-notify/sms-replies | tr -d ' ')" 2 "replies of R46c after a remote reply"
# it is not kept over a flash (like the count of replies)
! grep -rq 'sms-remote' /fw/src/files/lib/upgrade/keep.d 2>/dev/null || lw_fail "the remote counter is on a keep list"

# --- a counter that cannot be saved means no SMS
rm -f "$RS"
mv_fail /lw-notify/sms-remote
: >"$T/syslog"
mark
say "$A1" 'forward now'
expect_new 0 'a counter that cannot be saved'
lw_expect_grep "$T/syslog" 'lw-sms: remote: the SMS counter cannot be saved, no SMS sent'
mv_ok
[ ! -e "$RS" ] || lw_fail "a counter was written that mv refused"

# --- a failed send: counted, one syslog entry, not tried again
rm -f "$RS"
echo FAIL >"$T/at/SEND"
: >"$T/syslog"
mark
say "$A1" 'forward now'
passes 4
lw_expect_eq "$(used)" 1 "count after a failed send"
lw_expect_eq "$(grep -c 'lw-sms: remote: SMS not sent' "$T/syslog")" 1 "failed-send entries"
lw_expect_grep "$T/syslog" 'SMS not sent (exit 1'
rm -f "$T/at/SEND"
no_orphans

# --- the library's own send, for the forwarded SMS of the next slice: KIND f counts toward the 20
# and the 30; the 20th makes the notice of R137c, the 30th the one of R137f
rs_call() {
    sh -c '. /usr/lib/lw/common.sh; . /usr/lib/lw/lang.sh; . /usr/lib/lw/notify.sh; . /usr/lib/lw/reboot.sh; . /usr/lib/lw/smsctl.sh
        . /usr/lib/lw/remote.sh; . /usr/lib/lw/remote-text.sh; . /usr/lib/lw/remote-fwd.sh
        nt_config || :; "$@"' sh "$@"
}
rm -f "$RS"
seed f 19
mark
rs_call rs_send 48000000002 'forwarded text' f
expect_new 2 'the 20th forwarded SMS'
lw_expect_eq "$(body_n 1)" 'forwarded text' "the forwarded SMS"
lw_expect_eq "$(body_n 2)" "$N: 20 SMS forwarded today, forwarding off. sms and ussd still work." "notice of R137c"
lw_expect_eq "$(to_n 2)" 48000000002 "the notice goes to the number the SMS went to"
lw_expect_eq "$(used)" 20 "count after the 20th forwarded SMS and its notice"
lw_expect_eq "$(used_f)" 20 "forwarded count after the notice"
# other SMS of a window or of forward last are counted as o: 10 of them reach 30, no R137c notice
seed o 9
mark
rs_call rs_send 48000000002 'answer' o
expect_new 2 'the 30th SMS of a window'
lw_expect_eq "$(body_n 2)" "$LIM30" "notice of R137f after a window's SMS"
lw_expect_eq "$(used)" 30 "count after the window's SMS"
# an SMS sent to a third party (the `sms` command): the notice goes to the admin named, not to the target
rm -f "$RS"
seed o 29
mark
rs_call rs_send 15550100 'to a target' o 48000000002
expect_new 2 'the 30th SMS, sent to a target'
lw_expect_eq "$(to_n 1)" 15550100 "the SMS goes to the target"
lw_expect_eq "$(to_n 2)" 48000000002 "the notice goes to the admin"
lw_expect_eq "$(body_n 2)" "$LIM30" "notice to the admin"
# after the 30 rs_send sends nothing, whoever calls it
mark
rs_call rs_send 15550100 'one too many' o 48000000002 || :
expect_new 0 'rs_send after the 30'
lw_expect_eq "$(used)" 30 "count after rs_send over the limit"
echo ok

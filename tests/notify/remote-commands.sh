# R132, R132a, R132c, R132d, R132e, R132g, R132j, R134b, R137b: remote SIM control by SMS, slice 1.
# From an admin number, `forward`, `sms` and `ussd` are recognised (any case, one or more spaces,
# `ussd*123#` without a space); a text that has the first word but no shape gets that command's usage
# reply and the special refusals their own text; a well-formed one leaves one `lw-sms` syslog entry
# (forward and sms run, ussd starts a walk that the idle worker of helpers.inc ends at once; tests/notify/remote-forward.sh covers the forwarding,
# tests/notify/remote-sms.sh the send); the age and start rules of `reboot` apply to `sms` and `ussd`; a text of
# several SMS is refused; a text that looks like a router's own gets no reply; with the key at 0
# the three words are like any other text. All numbers and codes here are made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
export LW_SMSCTL_MAX=1000
notify_setup ''
ussd_idle_worker
ADMIN=+48000000001
admins_set "$ADMIN"
remote_on
lw_net up down
RS=/etc/lw-notify/sms-remote
N='Home router'
HELP_REMOTE='commands: status, reboot, forward on <min>/off, forward last <n>, sms <number> <text>, ussd <code>/<choice>, data off/on'

# a text that waited in the store at the first scan: neither a reply nor a run (R46e)
sms_in 0 +48000000001 '11/07/26 10:00:00' 'ussd *123#'
sms_in 1 +48000000001 '11/07/26 10:00:00' 'forward on'
passes 3
lw_expect_eq "$(sms_out)" 0 "replies to commands of the first scan"
lw_expect_no_grep "$T/syslog" 'lw-sms'

# reply_is TEXT EXPECTED: TEXT from the admin gets exactly one SMS, EXPECTED, to the admin; the daily
# count (R137) is cleared first, so the many replies of this test never meet the limit
reply_is() {
    rm -f "$RS"
    _n0=$(sms_out)
    sms_cmd "$ADMIN" "$1"
    lw_expect_eq "$(sms_out)" $((_n0 + 1)) "SMS for '$1'"
    lw_expect_eq "$(sms_body $((_n0 + 1)))" "$2" "reply to '$1'"
    lw_expect_eq "$(sms_to $((_n0 + 1)))" "${ADMIN#+}" "number of the reply to '$1'"
    [ "$(sms_body $((_n0 + 1)) | wc -c)" -le 161 ] || lw_fail "reply to '$1' is longer than one SMS"
}
# no_reply TEXT: TEXT gets no SMS at all
no_reply() {
    rm -f "$RS"
    _n0=$(sms_out)
    sms_cmd "$ADMIN" "$1"
    lw_expect_eq "$(sms_out)" "$_n0" "SMS for '$1'"
}
# sms_runs TEXT NUMBER: a well-formed sms passes its checks and goes out: the SMS to NUMBER and the
# reply to the admin, and one syslog entry of R137b for the command, which names the kind, the last
# 3 digits of the admin and the number (and one more for the window it starts)
sms_runs() {
    : >"$T/syslog"
    rm -f "$RS" /etc/lw-notify/fwd
    _n0=$(sms_out)
    sms_cmd "$ADMIN" "$1"
    lw_expect_eq "$(sms_out)" $((_n0 + 2)) "SMS for '$1'"
    lw_expect_eq "$(sms_to $((_n0 + 1)))" "$2" "number of the SMS of '$1'"
    lw_expect_eq "$(sms_to $((_n0 + 2)))" "${ADMIN#+}" "number of the reply to '$1'"
    lw_expect_eq "$(grep -c 'lw-sms: remote: sms from' "$T/syslog")" 1 "syslog entries for '$1'"
    lw_expect_grep "$T/syslog" "lw-sms: remote: sms from \.\.\.001 $2: sent"
}
# runs TEXT KIND DETAIL: a well-formed ussd passes its checks and starts a walk (here the idle worker of
# helpers.inc: the walk is tests/notify/remote-ussd*.sh) that sends nothing, and the one syslog entry of
# R137b for it names the kind, the last 3 digits of the admin, the detail and the result
runs() {
    : >"$T/syslog"
    no_reply "$1"
    passes 2
    lw_expect_eq "$(grep -c "lw-sms: remote: $2 from" "$T/syslog")" 1 "syslog entries for '$1'"
    lw_expect_grep "$T/syslog" "lw-sms: remote: $2 from \\.\\.\\.001${3:+ $3}: ok, session ended"
}
# fwd_runs TEXT DETAIL RESULT: a well-formed forward command runs: one syslog entry (R137b) with its
# detail and result, and a state that starts from nothing each time
fwd_runs() {
    rm -f "$RS" /etc/lw-notify/fwd
    : >"$T/syslog"
    sms_cmd "$ADMIN" "$1"
    lw_expect_eq "$(grep -c 'lw-sms: remote' "$T/syslog")" 1 "syslog entries for '$1'"
    lw_expect_grep "$T/syslog" "lw-sms: remote: forward from \\.\\.\\.001${2:+ $2}: $3"
}
# refused TEXT: no run, no entry of a walk
refused() {
    : >"$T/syslog"
    reply_is "$1" "$2"
    lw_expect_no_grep "$T/syslog" 'ok, session ended'
}

# --- R132: the shapes that run, in any case, with repeated and surrounding spaces
fwd_runs 'forward' '' 'status, off'
fwd_runs '  Forward   ON ' 'on 30' started
fwd_runs 'forward on 15' 'on 15' started
fwd_runs 'FORWARD off' off 'was off'
fwd_runs 'forward last' 'last 3' 'nothing to send'
fwd_runs 'forward   last   3' 'last 3' 'nothing to send'
sms_runs 'sms +15550100123 hello there' 15550100123
sms_runs 'SMS   4040    BAL' 4040
sms_runs 'sms 123 a b' 123
runs 'ussd *123#' ussd '\*123#'
runs 'ussd*123#' ussd '\*123#'
runs 'USSD  #12#   1   2' ussd '#12# 1 2'
runs 'ussd*123# 5' ussd '\*123# 5'
# a choice or back with no menu open (R135a, R135h): the reply, no walk
for t in 'ussd 5' 'ussd +5' 'ussd #' 'ussd *' 'Ussd Back'; do
    : >"$T/syslog"
    reply_is "$t" "$N: no USSD menu open. A menu closes at [end], 10 min after its last step or at a restart. Start with ussd and the code."
    lw_expect_no_grep "$T/syslog" 'ok, session ended'
done
# the text of an sms stays out of the syslog (R137b)
: >"$T/syslog"
rm -f "$RS"
sms_cmd "$ADMIN" 'sms 4040 SECRETWORD'
lw_expect_no_grep "$T/syslog" SECRETWORD

# --- R132: the usage replies, exact, and never the help reply
USE_FWD="$N: use forward on, forward on <minutes>, forward off, forward last <n> or forward."
USE_SMS="$N: use sms <number> <text>, the number with + and its country code, or a short number."
USE_USSD="$N: use ussd <code>, which starts with * or # and ends with #, then ussd <choice>. Each answer takes a few minutes."
for t in 'forward now' 'forward on abc' 'forward on 5 6' 'forward off now' 'forward last x' 'forward last 1 2' \
    'forward on -5' 'forward on 1.5' 'forwardon' 'forward on 5x' 'forward on 1234567890123456789'; do
    case $t in forwardon) continue ;; esac
    refused "$t" "$USE_FWD"
done
for t in 'sms' 'sms +123456789' 'sms 12 hello' 'sms abc hello' 'sms 1234567890123456 hi' 'sms +12 hi' \
    'sms ++123 hi' 'sms +123' 'sms 12a45 hi'; do
    refused "$t" "$USE_SMS"
done
for t in 'ussd' 'ussd *123# abc' 'ussd back 1' 'ussd back back' 'ussd *123# *456#' 'ussd 5 abc' 'ussd 5 *123#' \
    'ussd #12# #12#' 'ussd *123# 1 x'; do
    refused "$t" "$USE_USSD"
done
# R132g: a code typed without its #, whatever follows
refused 'ussd *123' "$N: a USSD code ends with #. Nothing sent."
refused 'ussd #12 5' "$N: a USSD code ends with #. Nothing sent."
refused 'ussd*100' "$N: a USSD code ends with #. Nothing sent."
refused 'ussd *1x' "$N: a USSD code ends with #. Nothing sent."
# two characters starting with * or # are a choice, as is #
reply_is 'ussd *1' "$N: no USSD menu open. A menu closes at [end], 10 min after its last step or at a restart. Start with ussd and the code."
# R132j: two or more choices and no code; and a first word that is nothing
refused 'ussd 1 2' "$N: send one number at a time, like ussd 2. Nothing sent."
refused 'ussd 1 2 3' "$N: send one number at a time, like ussd 2. Nothing sent."
refused 'ussd +1 #' "$N: send one number at a time, like ussd 2. Nothing sent."
refused 'ussd hello' "$N: hello is not a USSD choice. Nothing sent. Send one number, like ussd 2."
refused 'ussd abcdefghijklmnop 5' "$N: abcdefghij is not a USSD choice. Nothing sent. Send one number, like ussd 2."
refused 'ussd +' "$N: + is not a USSD choice. Nothing sent. Send one number, like ussd 2."
refused 'ussd *1x#' "$N: *1x# is not a USSD choice. Nothing sent. Send one number, like ussd 2."
refused 'ussd 12ab' "$N: 12ab is not a USSD choice. Nothing sent. Send one number, like ussd 2."
refused 'ussd ussd' "$N: ussd is not a USSD choice. Nothing sent. Send one number, like ussd 2."
# the word is ASCII: one ? for a character outside it, a backtick as ' (R133b), 10 characters
refused 'ussd čau' "$N: ?au is not a USSD choice. Nothing sent. Send one number, like ussd 2."
refused 'ussd Ваш-код-от-MTS-xyz' "$N: ???-???-?? is not a USSD choice. Nothing sent. Send one number, like ussd 2."
refused 'ussd a`b' "$N: a'b is not a USSD choice. Nothing sent. Send one number, like ussd 2."
# nothing of these touches the modem
lw_expect_no_grep "$T/at-calls" 'CUSD'
lw_expect_no_grep "$T/at-calls" 'ZSNT='

# --- R134b: an sms the router cannot send as written
NOPLUS="$N: SMS not sent, write the number with + and its country code."
CHARS="$N: SMS not sent, use only letters without accents, digits and common signs."
refused 'sms 4155550100 hello' "$NOPLUS"
refused 'sms 123456 hi' "$NOPLUS"
refused 'sms 123456789012345 hi' "$NOPLUS"
sms_runs 'sms 12345 hi' 12345
sms_runs 'sms +4155550100 hello' 4155550100
refused 'sms +123 a`b' "$CHARS"
refused 'sms 123 čau' "$CHARS"
refused 'sms 123 Ваш' "$CHARS"
refused 'sms 123 line\none' "$CHARS"
refused 'sms 123 tab\tone' "$CHARS"
refused 'sms 123 hello\n' "$CHARS"
refused 'sms 123 cost 5€' "$CHARS"
# both wrong: the number comes first
refused 'sms 4155550100 čau' "$NOPLUS"
# printable ASCII with every sign stays
sms_runs 'sms +123 Hi! (a+b)=c; 50% off, & <y> [z] {w} ~|^_#@' 123

# --- R132a / R46: help lists the new commands, one SMS also with a name of 20 characters
reply_is 'help' "$N $HELP_REMOTE"
ts_on
reply_is 'HELP' "$N commands: status, reboot, tailscale, forward on <min>/off, forward last <n>, sms <number> <text>, ussd <code>/<choice>, data off/on"
rm -f /usr/sbin/lw-tailscale
uci -q set lonewrt.notify.router_name='12345678901234567890'
uci -q commit lonewrt
rm -f "$RS"
n=$(sms_out)
ts_on
sms_cmd "$ADMIN" help
lw_expect_eq "$(sms_out)" $((n + 1)) "help replies with a 20-character name and tailscale"
lw_expect_eq "$(sms_body $((n + 1)) | wc -c | tr -d ' ')" 153 "length of the longest help reply, 152 and the newline (R132)"
rm -f /usr/sbin/lw-tailscale
uci -q set lonewrt.notify.router_name='Home router'
uci -q commit lonewrt
# a help reply of R46 counts as one of the 10 of R46c, a remote reply does not (R137)
lw_expect_eq "$(wc -l </etc/lw-notify/sms-replies | tr -d ' ')" 3 "help replies counted by R46c"

# --- R132d: what a router sends is never answered, so two routers do not talk forever
for t in 'Other router: internet OK (4G), signal good.' 'Other: hi' 'Home router: hello' '(2/3) the rest of a text' \
    '(12/20) more' '(1/2) Other: first part' '(2/2) Other: second part' 'forward: now' 'sms: hi' \
    'Other router commands: status, reboot' 'ok: thanks'; do
    no_reply "$t"
    lw_expect_no_grep "$T/syslog" 'lw-sms: remote: .*usage'
done
# the first part of a text has nothing to tell it from an ordinary text: help
reply_is '(1/2) hello there' "$N $HELP_REMOTE"
reply_is 'Other router 5' "$N $HELP_REMOTE"
# and a command with a name in front is still no command
reply_is 'x forward on' "$N $HELP_REMOTE"

# --- R132e: a command in several SMS is refused, once
sms_part 60 "$ADMIN" '11/07/26 11:21:00' 170 2 2 ' and more'
sms_part 61 "$ADMIN" '11/07/26 11:21:00' 170 1 2 'sms 4040 a long text'
# the window of the last sms would forward the stranger's SMS below
rm -f "$RS" /etc/lw-notify/fwd
n=$(sms_out)
passes 3
lw_expect_eq "$(sms_out)" $((n + 1)) "replies to an sms in two parts"
lw_expect_eq "$(sms_body $((n + 1)))" "$N: a command must fit in one SMS." "reply to an sms in parts"
sms_part 62 "$ADMIN" '11/07/26 11:22:00' 171 1 2 'USSD *123# 1'
sms_part 63 "$ADMIN" '11/07/26 11:22:00' 171 2 2 ' 2 3'
passes 3
lw_expect_eq "$(sms_out)" $((n + 2)) "replies to a ussd in two parts"
lw_expect_eq "$(sms_body $((n + 2)))" "$N: a command must fit in one SMS." "reply to a ussd in parts"
passes 3
lw_expect_eq "$(sms_out)" $((n + 2)) "replies after more passes (no repeat)"
# neither a forward in parts, nor an ordinary text in parts, nor a stranger's sms in parts
sms_part 64 "$ADMIN" '11/07/26 11:23:00' 172 1 2 'forward on and then'
sms_part 65 "$ADMIN" '11/07/26 11:23:00' 172 2 2 ' more'
sms_part 66 "$ADMIN" '11/07/26 11:23:00' 173 1 2 'hello there '
sms_part 67 "$ADMIN" '11/07/26 11:23:00' 173 2 2 'friend'
sms_part 68 +48000000099 '11/07/26 11:23:00' 174 1 2 'sms 4040 hi '
sms_part 69 +48000000099 '11/07/26 11:23:00' 174 2 2 'there'
passes 3
lw_expect_eq "$(sms_out)" $((n + 2)) "replies to texts in parts that are no sms or ussd of an admin"

# --- R132c: sms and ussd follow the age and start rules of reboot, forward has no age check
AGE="the SMS is older than 10 min or has no time. Send it again."
rm -f "$RS"
n=$(sms_out)
sms_cmd "$ADMIN" 'sms 4040 hi' "$(smsc_ts -3600)"
lw_expect_eq "$(sms_body $((n + 1)))" "$N: sms not done, $AGE" "an old sms"
sms_cmd "$ADMIN" 'ussd *123#' "$(smsc_ts -660)"
lw_expect_eq "$(sms_body $((n + 2)))" "$N: ussd not done, $AGE" "an old ussd"
sms_cmd "$ADMIN" 'sms 4040 hi' ''
lw_expect_eq "$(sms_body $((n + 3)))" "$N: sms not done, $AGE" "an sms with no time"
sms_cmd "$ADMIN" 'ussd *123#' "$(smsc_ts 3600)"
lw_expect_eq "$(sms_body $((n + 4)))" "$N: ussd not done, the SMS has a wrong time. Send it again." "a ussd from the future"
sms_cmd "$ADMIN" 'sms 4040 hi' "$(smsc_ts 700)"
lw_expect_eq "$(sms_body $((n + 5)))" "$N: sms not done, the SMS has a wrong time. Send it again." "an sms from the future"
lw_expect_eq "$(sms_out)" $((n + 5)) "replies of the age rules"
# a reboot keeps its own text for a time in the future
# a malformed command that is too old gets the age reply, a forward has no age check and runs
rm -f "$RS" /etc/lw-notify/fwd
: >"$T/syslog"
n=$(sms_out)
sms_cmd "$ADMIN" 'forward on 15' "$(smsc_ts -86400)"
lw_expect_eq "$(sms_out)" $((n + 1)) "replies to an old forward"
lw_expect_eq "$(sms_body $((n + 1)))" "$N: forwarding on for 15 min to this number." "reply to an old forward"
lw_expect_grep "$T/syslog" 'lw-sms: remote: forward from \.\.\.001 on 15: started'
rm -f /etc/lw-notify/fwd
# the number of minutes of the profile is the one in the reply
uci -q set lonewrt.notify.sms_reboot_max_age=3
uci -q commit lonewrt
sms_cmd "$ADMIN" 'sms 4040 hi' "$(smsc_ts -300)"
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: sms not done, the SMS is older than 3 min or has no time. Send it again." \
    "age of the profile"
uci -q delete lonewrt.notify.sms_reboot_max_age
uci -q commit lonewrt
# a fresh one runs
: >"$T/syslog"
no_reply 'ussd *123#'
lw_expect_grep "$T/syslog" 'lw-sms: remote: ussd from \.\.\.001'
# no NTP, a clock 2 h behind: a fresh ussd (its time 2 h ahead of the router's clock) runs
ntp_off
: >"$T/syslog"
rm -f "$RS"
n=$(sms_out)
sms_cmd "$ADMIN" 'ussd *123#' "$(smsc_ts 7200)"
lw_expect_eq "$(sms_out)" "$n" "replies to a fresh ussd with the clock behind and no NTP time"
passes 2
lw_expect_grep "$T/syslog" 'lw-sms: remote: ussd from \.\.\.001 \*123#: ok, session ended'
# and without NTP one that is too old by that clock still is
sms_cmd "$ADMIN" 'ussd *123#' "$(smsc_ts -3600)"
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: ussd not done, $AGE" "an old ussd without NTP time"
ntp_on

# what the first scan of a start finds is old, even when it is fresh by its time; the ussd says to
# check the balance, with the preset's query (R136h)
reboot_sim 90
ntp_on
wall_set '2026-11-07 12:00'
rm -f "$RS"
n=$(sms_out)
sms_put "$ADMIN" 'sms 4040 hi' "$(smsc_ts -30)"
sms_put "$ADMIN" 'ussd *123#' "$(smsc_ts -30)"
sms_put "$ADMIN" 'forward on' "$(smsc_ts -30)"
: >"$T/syslog"
passes 3
lw_expect_eq "$(sms_out)" $((n + 3)) "replies to commands waiting at the start"
lw_expect_eq "$(sms_body $((n + 1)))" "$N: sms not done, it was already waiting when the router started. Send it again." \
    "sms waiting at the start"
lw_expect_eq "$(sms_body $((n + 2)))" "$N: ussd not done, it was already waiting when the router started. Check the balance before you send it again. Balance: sms 1466 RACUN." \
    "ussd waiting at the start"
lw_expect_eq "$(sms_body $((n + 3)))" "$N: forwarding on for 30 min to this number." "a forward waiting at the start runs"
lw_expect_grep "$T/syslog" 'lw-sms: remote: forward from \.\.\.001 on 30: started'
passes 4
lw_expect_eq "$(sms_out)" $((n + 3)) "replies after more passes"
# a card whose preset has no balance query of fewer than 6 digits, or no preset at all: no ending
echo 260030000000123 >"$T/modem/imsi"
rm -f /tmp/lw-notify/mccmnc /tmp/lw-notify/mccmnc_try
reboot_sim 90
ntp_on
wall_set '2026-11-07 13:00'
n=$(sms_out)
sms_put "$ADMIN" 'ussd *123#' "$(smsc_ts -30)"
passes 3
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: ussd not done, it was already waiting when the router started. Check the balance before you send it again." \
    "ussd waiting at the start, a card with no preset"
# a preset of another operator: its short query is named, with its own number and text; one of 6 or
# more digits cannot be sent by sms (R134b) and is left out
OPS=/usr/share/lw/operators
for q in 4040:BAL 15550100:STATE; do
    printf '%s\n' "OPERATOR_NAME='Acme Mobile'" "CURRENCY='USD'" "BALANCE_QUERY_NUMBER='${q%%:*}'" \
        "BALANCE_QUERY_TEXT='${q#*:}'" "BALANCE_REPLY_FROM='ACME'" \
        "BALANCE_REPLY_PATTERN='Your balance is {amount} USD'" >"$OPS/99998"
    echo 999980000000123 >"$T/modem/imsi"
    rm -f /tmp/lw-notify/mccmnc /tmp/lw-notify/mccmnc_try
    reboot_sim 90
    ntp_on
    wall_set '2026-11-07 14:00'
    n=$(sms_out)
    sms_put "$ADMIN" 'ussd *123#' "$(smsc_ts -30)"
    passes 3
    case $q in
        4040:*) want=" Balance: sms 4040 BAL." ;;
        *) want= ;;
    esac
    lw_expect_eq "$(sms_body "$(sms_out)")" "$N: ussd not done, it was already waiting when the router started. Check the balance before you send it again.$want" \
        "ussd waiting at the start, the query $q"
done
rm -f "$OPS/99998"
echo 297020000000123 >"$T/modem/imsi"
rm -f /tmp/lw-notify/mccmnc /tmp/lw-notify/mccmnc_try

# --- the other numbers: nothing for a number that is no admin, whatever the text
n=$(sms_out)
sms_cmd +48000000099 'ussd *123#'
sms_cmd +48000000099 'sms 4040 hi'
sms_cmd +48000000099 'forward on'
lw_expect_eq "$(sms_out)" "$n" "replies to a number that is no admin"

# --- R132d with a name that starts with a command word (R48 allows "Sms Home"): the replies of such
# routers have the first word of a command, but no shape of it, and are never answered; a router with
# this name would otherwise answer the usage reply of another with its own and they would talk until
# both had sent 30 SMS. The entry says why nothing was sent. The help reply of a 20-character name is
# too long before its colon for rs_own; only sc_other_reply catches it.
uci -q set lonewrt.notify.router_name='Sms Home'
uci -q commit lonewrt
for t in 'Sms Gate: use sms <number> <text>, the number with + and its country code, or a short number.' \
    'Forward Box: use forward on, forward on <minutes>, forward off, forward last <n> or forward.' \
    'Ussd Box: a USSD code ends with #. Nothing sent.' \
    'Ussd Box: Box: is not a USSD choice. Nothing sent. Send one number, like ussd 2.' \
    'Ussd Box: send one number at a time, like ussd 2. Nothing sent.' \
    'Sms Gate commands: status, reboot, forward on <min>/off, forward last <n>, sms <number> <text>, ussd <code>/<choice>, data off/on' \
    'Sms Abcdefghijklmnop commands: status, reboot, forward on <min>, forward off' \
    'Sms Home: use sms <number> <text>, the number with + and its country code, or a short number.'; do
    : >"$T/syslog"
    no_reply "$t"
    lw_expect_grep "$T/syslog" 'lw-sms: remote: .* from \.\.\.001: ignored, router reply shape'
done
# they are no help request either, and the same texts after a restart (waiting at the start) get nothing
reboot_sim 90
ntp_on
wall_set '2026-11-07 15:00'
n=$(sms_out)
sms_put "$ADMIN" 'Sms Gate: use sms <number> <text>, the number with + and its country code, or a short number.' "$(smsc_ts -30)"
sms_put "$ADMIN" 'Ussd Box: a USSD code ends with #. Nothing sent.' "$(smsc_ts -30)"
passes 3
lw_expect_eq "$(sms_out)" "$n" "replies to router replies waiting at the start"
# a malformed command is answered with its usage text whatever its age: the age rules are for a text
# with a shape (R132c)
rm -f "$RS"
n=$(sms_out)
sms_cmd "$ADMIN" 'sms' "$(smsc_ts -3600)"
lw_expect_eq "$(sms_body $((n + 1)))" "Sms Home: use sms <number> <text>, the number with + and its country code, or a short number." \
    "a malformed old sms"
sms_cmd "$ADMIN" 'ussd 1 2' "$(smsc_ts -3600)"
lw_expect_eq "$(sms_body $((n + 2)))" "Sms Home: send one number at a time, like ussd 2. Nothing sent." "a refused old ussd"
sms_cmd "$ADMIN" 'sms 4040 hi' "$(smsc_ts -3600)"
lw_expect_eq "$(sms_body $((n + 3)))" "Sms Home: sms not done, the SMS is older than 10 min or has no time. Send it again." \
    "a well-formed old sms"
# a text with a shape and a colon in it is a command
: >"$T/syslog"
sms_cmd "$ADMIN" 'sms 123 Hi: there' "$(smsc_ts -5)"
lw_expect_eq "$(sms_out)" $((n + 5)) "the SMS and the reply to sms 123 Hi: there"
lw_expect_eq "$(sms_to $((n + 4)))" 123 "number of the SMS of sms 123 Hi: there"
lw_expect_eq "$(sms_text $((n + 4)))" 'Hi: there' "text of the SMS of sms 123 Hi: there"
lw_expect_grep "$T/syslog" 'lw-sms: remote: sms from \.\.\.001 123: sent'
uci -q set lonewrt.notify.router_name='Home router'
uci -q commit lonewrt

# --- the same with no Telegram (SMS control alone, R46d): replies, usage and parts
uci -q delete lonewrt.notify.token
uci -q delete lonewrt.notify.chat
uci -q commit lonewrt
reply_is 'forward now' "$USE_FWD"
reply_is 'forward on x' "$USE_FWD"
sms_part 70 "$ADMIN" '11/07/26 11:30:00' 180 1 2 'sms 4040 a long '
sms_part 71 "$ADMIN" '11/07/26 11:30:00' 180 2 2 'text'
rm -f "$RS"
n=$(sms_out)
passes 3
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: a command must fit in one SMS." "an sms in parts, no Telegram"
lw_expect_eq "$(sms_out)" $((n + 1)) "replies to an sms in parts, no Telegram"
uci -q set lonewrt.notify.token="$TG_TOKEN"
uci -q set lonewrt.notify.chat="$TG_CHAT"
uci -q commit lonewrt

# --- R132a: with the key at 0, or no key, the three words are any other text
remote_off
for t in 'forward on' 'sms 4040 hi' 'ussd *123#' 'ussd'; do
    reply_is "$t" "$N commands: status, reboot"
done
reply_is 'Other: hi' "$N commands: status, reboot"
reply_is '(2/3) text' "$N commands: status, reboot"
uci -q delete lonewrt.notify.sms_remote_sim
uci -q commit lonewrt
reply_is 'forward on' "$N commands: status, reboot"
: >"$T/syslog"
sms_cmd "$ADMIN" 'ussd *123#'
lw_expect_no_grep "$T/syslog" 'lw-sms'
# and with no admin numbers the key does nothing
remote_on
admins_set ''
n=$(sms_out)
sms_cmd "$ADMIN" 'ussd *123#'
lw_expect_eq "$(sms_out)" "$n" "replies with no admin numbers"
echo ok

# R133g: `forward last [n]` forwards the 3 (or n, 1 to 5) newest SMS that R133 would forward, newest by
# the order in which the store scan first saw them (not by their time), an SMS in parts counting as
# one, oldest first, whether forwarding is on or off, which it does not change; an SMS from an earlier
# day shows its date. All numbers and texts are made up.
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
passes 3

from() { sms_cmd "$1" "$2" "${3-$(smsc_ts -5)}"; }
mark() { M=$(sms_out); }
expect_new() { lw_expect_eq "$(($(sms_out) - M))" "$1" "SMS sent since the mark ($2)"; }
used_f() { if [ -f "$RS" ]; then grep -c ' f$' "$RS" || :; else echo 0; fi; }
used_o() { if [ -f "$RS" ]; then grep -c ' o$' "$RS" || :; else echo 0; fi; }
# tcmd 'COMMANDS' ARG...: library functions of the image in a shell of their own
tcmd() {
    _tc=$1
    shift
    sh -c ". /usr/lib/lw/common.sh; . /usr/lib/lw/lang.sh; . /usr/lib/lw/notify.sh; . /usr/lib/lw/reboot.sh; . /usr/lib/lw/smsctl.sh
        . /usr/lib/lw/remote.sh; . /usr/lib/lw/remote-text.sh; . /usr/lib/lw/remote-fwd.sh
        nt_config || :; $_tc" sh "$@"
}

# the store: an SMS of an earlier day, one of today, an admin's, one that arrives later with an older
# time, the shape of a router's reply, and a long SMS in parts
from Viber 'first one' '11/05/26 09:30:00'
from Bank 'second one' '11/07/26 08:00:00'
from "$A2" 'hello there'
from Viber 'third, older time' '11/07/26 07:00:00'
from Bank 'Other Box: internet OK'
sms_part 500 Viber '11/07/26 09:10:00' 321 1 2 'part A, '
sms_part 501 Viber '11/07/26 09:10:05' 321 2 2 'part B'
passes 3
lw_expect_eq "$(sms_out)" 1 "SMS so far: the help for the admin's text only"
lw_expect_eq "$([ -e "$FWD" ] && echo on || echo off)" off "no forwarding"

# --- the 2 newest: the third (it came later though its time is older) and the long one
mark
from "$A1" 'forward last 2'
expect_new 2 'forward last 2'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000001 "number of the first"
lw_expect_eq "$(sms_text $((M + 1)))" "$N: SMS from Viber at 07:00
third, older time" "oldest of the 2"
lw_expect_eq "$(sms_text $((M + 2)))" "$N: SMS from Viber at 09:10
part A, part B" "the long SMS counts as one, joined"
lw_expect_eq "$(sms_to $((M + 2)))" 48000000001 "number of the second"
# kind o: counted toward the 30, not the 20 (R137d); no reply of its own
lw_expect_eq "$(used_f)" 0 "forwarded count after forward last"
lw_expect_eq "$(used_o)" 2 "count after forward last 2 (the help is counted by SMS control, not here)"
# the default is 3, the newest last
mark
from "$A1" 'forward last'
expect_new 3 'forward last'
lw_expect_eq "$(sms_text $((M + 1)) | tail -n 1)" 'second one' "first of 3"
lw_expect_eq "$(sms_text $((M + 2)) | tail -n 1)" 'third, older time' "second of 3"
lw_expect_eq "$(sms_text $((M + 3)) | tail -n 1)" 'part A, part B' "third of 3"
# 5 asks for more than there is: 4 qualify; an earlier day shows its date
mark
from "$A1" 'forward last 5'
expect_new 4 'forward last 5'
lw_expect_eq "$(sms_text $((M + 1)))" "$N: SMS from Viber at 5 Nov 09:30
first one" "an SMS of an earlier day"
lw_expect_eq "$(sms_text $((M + 2)) | head -n 1)" "$N: SMS from Bank at 08:00" "today's SMS has no date"
# 1: the newest only
mark
from "$A2" 'FORWARD   LAST   1'
expect_new 1 'forward last 1'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000002 "forward last goes to the admin who asked"
lw_expect_eq "$(sms_text $((M + 1)) | tail -n 1)" 'part A, part B' "the newest"
# a number out of 1 to 5 sends nothing
for n in 0 6 9 100 00; do
    mark
    from "$A1" "forward last $n"
    expect_new 1 "forward last $n"
    lw_expect_eq "$(sms_body $((M + 1)))" "$N: forward last takes 1 to 5." "forward last $n"
done
# it changes nothing of forwarding: on stays on with the same end, off stays off
from "$A1" 'forward on 60'
_st=$(cat "$FWD")
mark
from "$A1" 'forward last 1'
expect_new 1 'forward last with forwarding on'
lw_expect_eq "$(cat "$FWD")" "$_st" "the state after forward last"
rm -f "$FWD"
# after a restart of the service the order comes back from the handled list
rm -rf /tmp/lw-notify
passes 3
mark
from "$A1" 'forward last 2'
expect_new 2 'forward last 2 after a restart of the service'
lw_expect_eq "$(sms_text $((M + 1)) | tail -n 1)" 'third, older time' "order after a restart: oldest of 2"
lw_expect_eq "$(sms_text $((M + 2)) | tail -n 1)" 'part A, part B' "order after a restart: newest"
# an SMS that comes after the restart is the newest
from Viber 'after the restart'
mark
from "$A1" 'forward last 1'
lw_expect_eq "$(sms_text $((M + 1)) | tail -n 1)" 'after the restart' "an SMS after the restart is the newest"

# --- the list cannot be read: the admin is told, nothing is sent
echo FAIL >"$T/at/RECV"
mark
tcmd 'rs_fwd_last "$1" 2' $A1
expect_new 1 'unreadable list'
lw_expect_eq "$(sms_body $((M + 1)))" "$N: could not read the SMS list, send forward last again in a minute." "unreadable list"
rm -f "$T/at/RECV"

# --- nothing to forward: only admins' texts and the shape of a router's reply in the store
rm -f "$T"/modem/sms/*.json
passes 3
from "$A2" 'only an admin'
from Bank "$N: internet OK"
mark
from "$A1" 'forward last'
expect_new 1 'forward last with nothing to send'
lw_expect_eq "$(sms_body $((M + 1)))" "$N: no SMS to forward." "nothing to forward"
no_orphans
echo ok

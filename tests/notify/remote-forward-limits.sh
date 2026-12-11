# R137c, R137d, R137e, R137f, R134a, R133h, R133c (a window): the daily limits on forwarding and the
# window of an sms or a walk. 20 forwarded SMS end forwarding with one notice; the 30 end it too; a
# text goes in the parts that still fit; a window forwards above forwarding, also after the 20, and
# its SMS count toward the 30 only; windows replace each other and tell the number they move
# forwarding from. The window functions are the ones the sms send and the USSD walk call (rs_window_start,
# rs_window_end, rs_move_notice, rs_need). All numbers and texts are made up.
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
seed() { _i=0; while [ "$_i" -lt "$2" ]; do echo "$(($(cat "$T/wall") - 60)) $1" >>"$RS"; _i=$((_i + 1)); done; }
used() { if [ -f "$RS" ]; then wc -l <"$RS" | tr -d ' '; else echo 0; fi; }
used_f() { if [ -f "$RS" ]; then grep -c ' f$' "$RS" || :; else echo 0; fi; }
fresh() { rm -f "$RS" "$FWD"; }
tcmd() {
    _tc=$1
    shift
    sh -c ". /usr/lib/lw/common.sh; . /usr/lib/lw/lang.sh; . /usr/lib/lw/notify.sh; . /usr/lib/lw/reboot.sh; . /usr/lib/lw/smsctl.sh
        . /usr/lib/lw/remote.sh; . /usr/lib/lw/remote-text.sh; . /usr/lib/lw/remote-fwd.sh
        nt_config || :; $_tc" sh "$@"
}
rep() {
    _rp=''
    _ri=0
    while [ "$_ri" -lt "$2" ]; do
        _rp=$_rp$1
        _ri=$((_ri + 1))
    done
    printf '%s' "$_rp"
}
LIM20="$N: 20 SMS forwarded today, forwarding off. sms and ussd still work."
LIM30="$N: 30 SMS today, the daily limit. No replies until tomorrow."

# --- R137c: the 20th forwarded SMS ends forwarding; its notice is not counted
fresh
seed f 18
from "$A1" 'forward on'
lw_expect_eq "$(used)" 19 "count after forward on"
mark
from Viber 'nineteenth'
expect_new 1 'the 19th forwarded SMS'
lw_expect_eq "$(used_f)" 19 "forwarded count"
[ -f "$FWD" ] || lw_fail "forwarding ended before the 20th"
: >"$T/syslog"
mark
from Viber 'twentieth'
expect_new 2 'the 20th forwarded SMS and its notice'
lw_expect_eq "$(sms_text $((M + 1)) | tail -n 1)" twentieth "the 20th SMS"
lw_expect_eq "$(sms_body $((M + 2)))" "$LIM20" "notice of R137c"
lw_expect_eq "$(sms_to $((M + 2)))" 48000000001 "the notice goes to the number forwarding went to"
lw_expect_eq "$(used_f)" 20 "forwarded count"
lw_expect_eq "$(used)" 21 "the notice is not counted: 18, the reply, 2 forwarded"
[ ! -e "$FWD" ] || lw_fail "forwarding is still on after the 20th SMS"
lw_expect_grep "$T/syslog" 'lw-sms: remote: forward from \.\.\.001: ended, daily limit'
mark
from Viber 'twenty-first'
expect_new 0 'an SMS after the 20th'
from "$A2" 'forward on'
lw_expect_eq "$(sms_body "$(sms_out)")" "$N: 20 SMS forwarded today, forward on works again tomorrow." "forward on after the 20"
[ ! -e "$FWD" ] || lw_fail "forward on turned forwarding on after the 20"

# --- R137e: a text goes in the parts that still fit, the last ending with ...
fresh
seed f 18
from "$A1" 'forward on'
mark
from Viber "$(rep x 400)"
expect_new 3 'a long text with 2 forwarded SMS left: 2 parts and the notice'
lw_expect_eq "$(sms_text $((M + 1)) | head -c 6)" '(1/2) ' "mark of part 1"
lw_expect_eq "$(sms_text $((M + 2)) | head -c 6)" '(2/2) ' "mark of part 2"
case $(sms_text $((M + 2))) in *xxx...) ;; *) lw_fail "the last part does not end with ..." ;; esac
[ "$(sms_units $((M + 1)))" -le 160 ] && [ "$(sms_units $((M + 2)))" -le 160 ] || lw_fail "a part over 160"
lw_expect_eq "$(sms_body $((M + 3)))" "$LIM20" "notice after the 2 parts"
lw_expect_eq "$(used_f)" 20 "forwarded count: the notice and the reply are not forwarded SMS"
# 3 left of the 20: the whole text of 3 parts fits, and the 20th ends forwarding after it
fresh
seed f 17
from "$A1" 'forward on'
mark
from Viber "$(rep x 400)"
expect_new 4 'a long text with 3 forwarded SMS left: 3 parts and the notice'
lw_expect_eq "$(sms_text $((M + 3)) | head -c 6)" '(3/3) ' "3 parts"
lw_expect_eq "$(sms_body $((M + 4)))" "$LIM20" "notice after the 3 parts"
# the same with the 30: 28 counted, forward on is the 29th, so 1 SMS fits; the 30th ends it
fresh
seed o 26
from "$A1" 'forward on'
lw_expect_eq "$(used)" 27 "count before the long text"
mark
from Viber "$(rep y 600)"
expect_new 4 'a long text with 3 SMS left'
lw_expect_eq "$(sms_text $((M + 3)) | head -c 6)" '(3/3) ' "3 parts"
case $(sms_text $((M + 3))) in *yyy...) ;; *) lw_fail "the 3rd part does not end with ..." ;; esac
lw_expect_eq "$(sms_body $((M + 4)))" "$LIM30" "notice of R137f after the 30th SMS"
lw_expect_eq "$(sms_to $((M + 4)))" 48000000001 "the notice goes to the forwarding number"
lw_expect_eq "$(used)" 30 "count at 30"
[ ! -e "$FWD" ] || lw_fail "forwarding is on after the 30"
# the 30 are used up: nothing is forwarded and no command runs
fresh
seed o 29
from "$A1" 'forward on'
lw_expect_eq "$(used)" 30 "count at 30 after the reply"
mark
from Viber 'after the thirtieth'
expect_new 0 'an SMS after the 30'
# only 1 SMS fits of a text of 3 parts: it ends with ... and the 30th makes the notice
fresh
seed o 27
from "$A1" 'forward on'
mark
from Viber "$(rep z 400)"
expect_new 3 'a long text with 2 SMS left under the 30'
case $(sms_text $((M + 2))) in *zzz...) ;; *) lw_fail "the 2nd part does not end with ..." ;; esac
lw_expect_eq "$(sms_body $((M + 3)))" "$LIM30" "notice of R137f"
fresh
seed o 28
from "$A1" 'forward on'
mark
from Viber "$(rep z 400)"
expect_new 2 'a long text with 1 SMS left: one part and the notice'
lw_expect_eq "$(sms_text $((M + 1)) | head -c 6)" 'Home r' "one part has no mark"
case $(sms_text $((M + 1))) in *zzz...) ;; *) lw_fail "the one part does not end with ..." ;; esac
[ "$(sms_units $((M + 1)))" -le 160 ] || lw_fail "the one part is over 160"
# every part of a UCS2 text counts (R137)
fresh
from "$A1" 'forward on'
mark
from MTS "$(rep ж 80)"
expect_new 2 'a UCS2 text of 2 SMS'
lw_expect_eq "$(sms_enc $((M + 1)))" ucs2 "coding"
[ "$(sms_units $((M + 1)))" -le 67 ] && [ "$(sms_units $((M + 2)))" -le 67 ] || lw_fail "a UCS2 part over 67"
lw_expect_eq "$(used_f)" 2 "forwarded count of a UCS2 text of 2 parts"
lw_expect_eq "$(used)" 3 "count: the reply and 2 parts"

# --- R134a, R137d: a window forwards above forwarding, after the 20 too, and counts toward the 30 only
fresh
seed f 20
tcmd 'rs_window_start "$1" 600' $A2
lw_expect_grep "$FWD" '^wnum=+48000000002$'
mark
from Viber 'answer of the operator'
expect_new 1 'an SMS in a window after 20 forwarded'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000002 "the window's number"
lw_expect_eq "$(used_f)" 20 "forwarded count after a window's SMS"
lw_expect_eq "$(used)" 21 "count after a window's SMS"
# a window sits above forwarding: forward on and forward off change only forwarding
fresh
from "$A1" 'forward on 30'
tcmd 'rs_window_start "$1" 600' $A2
mark
from Viber 'to the window'
expect_new 1 'an SMS while a window runs over forwarding'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000002 "the window wins"
lw_expect_eq "$(used_f)" 0 "a window's SMS is not counted toward the 20"
mark
from "$A1" 'forward off'
from Viber 'still the window'
lw_expect_eq "$(sms_to "$(sms_out)")" 48000000002 "forward off leaves the window"
lw_expect_eq "$(sms_text "$(sms_out)" | tail -n 1)" 'still the window' "the window forwarded after forward off"
# forward names the window's number and the minutes until it ends
mark
from "$A1" 'forward'
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding on for 10 more min to ...002, 20 forwarded SMS left today." \
    "forward while a window runs"
# a window of 10 min ends: forwarding goes back to its own number until its end
fresh
from "$A1" 'forward on 60'
tcmd 'rs_window_start "$1" 600' $A2
wall_add 601
lw_uptime_add 601
: >"$T/syslog"
mark
from Viber 'after the window'
expect_new 1 'an SMS after the window'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000001 "forwarding is back to its number"
lw_expect_grep "$T/syslog" 'lw-sms: remote: window from \.\.\.002: ended, time is up'
! grep -q wnum "$FWD" || lw_fail "the window is still in the state"
# a walk ends its window 10 min after its own end: rs_window_end
fresh
tcmd 'rs_window_start "$1" 1000' $A2
wall_add 100
lw_uptime_add 100
tcmd 'rs_window_end "$1"' $A2
wall_add 590
lw_uptime_add 590
mark
from Viber 'inside the 10 min after the end'
expect_new 1 'an SMS 9 min 50 s after the end of the walk'
wall_add 20
lw_uptime_add 20
mark
from Viber 'outside it'
expect_new 0 'an SMS 10 min 10 s after the end of the walk'
# a new window replaces a running one
fresh
tcmd 'rs_window_start "$1" 600' $A1
tcmd 'rs_window_start "$1" 600' $A2
mark
from Viber 'to the new window'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000002 "the new window"

# --- R133h: the number a window moves forwarding from is told, after the command's own reply
fresh
from "$A1" 'forward on 60'
mark
tcmd 'rs_window_start "$1" 600; rs_move_notice "$1"' $A2
expect_new 1 'a window moves forwarding from its number'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000001 "notice to the forwarding number"
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding moved to ...002 for a while, then back to you." "notice of a window over forwarding"
# a window replaces the window of another number
mark
tcmd 'rs_window_start "$1" 600; rs_move_notice "$1"' $A1
expect_new 1 'a window replaces the window of the other'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000002 "notice to the window replaced"
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding moved to ...001." "notice of a window replaced"
# its own window again: nobody is told
mark
tcmd 'rs_window_start "$1" 600; rs_move_notice "$1"' $A1
expect_new 0 'a window of the same number'
# a window of the forwarding number itself, replaced: it returns to that number after the window
fresh
from "$A1" 'forward on 60'
tcmd 'rs_window_start "$1" 600' $A1
mark
tcmd 'rs_window_start "$1" 600; rs_move_notice "$1"' $A2
expect_new 1 'a window replaces the window of the forwarding number'
lw_expect_eq "$(sms_body $((M + 1)))" "$N: forwarding moved to ...002 for a while, then back to you." "notice, forwarding comes back to the number"
# no forwarding, no window: nothing moves
fresh
mark
tcmd 'rs_window_start "$1" 600; rs_move_notice "$1"' $A2
expect_new 0 'a window with nothing to move'
# the notice counts as a reply (R137)
fresh
from "$A1" 'forward on 60'
rm -f "$RS"
tcmd 'rs_window_start "$1" 600; rs_move_notice "$1"' $A2
lw_expect_eq "$(used)" 1 "the notice is counted"
# the room check counts the notice (R137e): a command that moves forwarding needs one SMS more
fresh
from "$A1" 'forward on 60'
lw_expect_eq "$(tcmd 'rs_need sms "$1"' $A2)" 4 "sms of another admin"
lw_expect_eq "$(tcmd 'rs_need sms "$1"' $A1)" 3 "sms of the forwarding number"
lw_expect_eq "$(tcmd 'rs_need ussd "$1"' $A2)" 5 "ussd of another admin"
lw_expect_eq "$(tcmd 'rs_need forward "$1"' $A2)" 1 "forward"
fresh
lw_expect_eq "$(tcmd 'rs_need sms "$1"' $A2)" 3 "sms with nothing to move"

# --- R133c: a window after a restart of the router without NTP time and a clock behind
fresh
tcmd 'rs_window_start "$1" 600' $A2
reboot_sim 90
ntp_off
wall_set '2026-11-07 09:30'
passes 3
mark
from Viber 'in the window after the restart'
expect_new 1 'an SMS in a window after a restart'
lw_expect_eq "$(sms_to $((M + 1)))" 48000000002 "the window survived the restart"
lw_uptime_set 1810
mark
from Viber 'after the 30 min'
expect_new 0 'an SMS 30 min after the start in a window of a clock behind'
no_orphans
echo ok

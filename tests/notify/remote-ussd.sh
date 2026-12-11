# R135, R135a to R135h, R137e, R138, R139, R133b, R133d, R133f: the `ussd` command of remote SIM control.
# The walk runs as the worker lw-ussd on the stand-in modem (tests/stubs/sms_tool, the scripted menu
# tree in $LW_TEST/ussd/): each step goes through the tool's ussd verb under the AT lock, the last
# screen is the reply, and the path is kept for the next choice, back, a replay with its comparison of
# screens, the refusals, the decoding of a screen, the parts of a long one and the room (R137e). The
# limits of the spec are scaled by LW_USSD_*, so no walk takes minutes. The mode, the interface, the
# timing and the lock are tests/notify/remote-ussd-mode.sh and remote-ussd-busy.sh.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/ussd.inc
. /fw/tests/notify/ussd.inc
# --- R135b, R135, R136, R136c, R138: a code walks, the menu is the reply, the mode goes to 2G and back
fresh
mark
ussd "$A1" 'ussd *100#'
expect_new 1 'a menu: the reply'
lw_expect_eq "$(to_n 1)" 48000000001 "the reply goes to the admin"
lw_expect_eq "$(text_n 1)" "$N: Main menu
1 Balance
2 Data
3 Offers" "the reply is the screen, a path of a code only has no Reply line"
lw_expect_eq "$(steps_sent)" '*100#' "steps sent"
lw_expect_eq "$(zsets)" '1,0,0 6,0,0' "mode: 2G for the walk, then the mode before"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "mode after the walk"
lw_expect_eq "$(cat "$T/modem/cscs")" IRA "character set after the walk"
lw_expect_eq "$(grep -c 'AT+CUSD=2' "$T/at-calls")" 1 "the router ends the session the network kept open (R135b)"
lw_expect_eq "$(grep -c '^ifdown wwan' "$T/events")" 1 "wwan went down once"
lw_expect_eq "$(grep -c '^ifup wwan' "$T/events")" 1 "wwan is up again (R136c)"
is_up || lw_fail "wwan is down after the walk"
lw_expect_grep "$U/log" 'begin \*100# t=[0-9]* wwan=down hold=1'
lw_expect_eq "$(grep -c '^begin' "$U/log")" 1 "steps in the stand-in's log"
lw_expect_eq "$(hold_is)" tail "the hold ended and its tail runs (R136f)"
lw_expect_grep "$T/syslog" 'lw-sms: remote: ussd from \.\.\.001 \*100#: ok, menu'
lw_expect_no_grep "$T/syslog" 'Main menu'
lw_expect_eq "$(used)" 1 "count: the reply"
# the next choice walks the path again from its code
mark
ussd "$A1" 'ussd 1'
lw_expect_eq "$(steps_sent)" '*100# *100# 1' "the path walked again from its code"
lw_expect_eq "$(text_n 1)" "$N: Balance
1 Prepaid
2 Bonus
Reply: ussd and a number, or ussd back" "a menu to a path with a choice ends with the line of R135g"
# a choice that ends the session: the screen and [end], the path is gone
mark
ussd "$A1" 'ussd 2'
lw_expect_eq "$(text_n 1)" "$N: Your bonus is 5 units. [end]
Next time in one SMS: ussd *100# 1 2" "an answer ends with [end]"
lw_expect_eq "$(steps_sent)" '*100# *100# 1 *100# 1 2' "the path of two choices walked"
mark
ussd "$A1" 'ussd 5'
lw_expect_eq "$(text_n 1)" "$N: no USSD menu open. A menu closes at [end], 10 min after its last step or at a restart. Start with ussd and the code." \
    "a choice after [end] (R135a)"
lw_expect_eq "$(steps_sent)" '*100# *100# 1 *100# 1 2' "no step was sent for it"
lw_expect_eq "$(zsets)" '1,0,0 6,0,0 1,0,0 6,0,0 1,0,0 6,0,0' "one switch there and back for each walk, none for the refusal"

# --- R135h: back walks the path without its last choice; the screen before, the choice not sent again
fresh
ussd "$A1" 'ussd *100# 1 1'
mark
ussd "$A1" 'ussd back'
lw_expect_eq "$(steps_sent)" '*100# 1 1 *100# 1' "back walks the path without its last choice"
lw_expect_eq "$(text_n 1)" "$N: Balance
1 Prepaid
2 Bonus
Reply: ussd and a number, or ussd back" "the screen before, with the line of R135g (the path holds a choice)"
mark
ussd "$A1" 'USSD back'
lw_expect_eq "$(text_n 1)" "$N: Main menu
1 Balance
2 Data
3 Offers" "back to the code: no Reply line (a path of a code only)"
mark
ussd "$A1" 'ussd back'
lw_expect_eq "$(text_n 1)" "$N: nothing to go back to. Start over with ussd and the code." "back with a code only"
mark
ussd "$A2" 'ussd back'
lw_expect_eq "$(text_n 1)" "$N: no USSD menu open. A menu closes at [end], 10 min after its last step or at a restart. Start with ussd and the code." \
    "back with no path (another admin)"
lw_expect_eq "$(grep -c '^ifdown' "$T/events")" 3 "refusals did not touch wwan: the 3 walks only"

# --- R135: a code clears the stored path of that admin; a short answer ends with [end]
fresh
ussd "$A1" 'ussd *100# 1'
mark
ussd "$A1" 'ussd *101#'
lw_expect_eq "$(text_n 1)" "$N: Simple answer [end]" "an answer to a code"
mark
ussd "$A1" 'ussd 1'
lw_expect_eq "$(text_n 1)" "$N: no USSD menu open. A menu closes at [end], 10 min after its last step or at a restart. Start with ussd and the code." \
    "the code cleared the path"

# --- R135d: 8 steps at most, the code included; a stored path is forgotten 10 min after its last walk
fresh
mark
from "$A1" 'ussd *102# 1 1 1 1 1 1 1 1'
lw_expect_eq "$(text_n 1)" "$N: a USSD path has at most 8 steps." "9 steps"
[ ! -e "$W/walk" ] || lw_fail "a walk started for a path of 9 steps"
lw_expect_eq "$(steps_sent)" "" "no step for 9 steps"
lw_expect_eq "$(zsets)" "" "no mode change for 9 steps"
menu s102h '1 15' <<'EOF'
Level
1 Down
EOF
for p in s102h_1 s102h_1_1 s102h_1_1_1 s102h_1_1_1_1 s102h_1_1_1_1_1 s102h_1_1_1_1_1_1; do
    menu "$p" '1 15' <<'EOF'
Level
1 Down
EOF
done
menu s102h_1_1_1_1_1_1_1 '1 15' <<'EOF'
Deep
1 More
EOF
mark
ussd "$A1" 'ussd *102# 1 1 1 1 1 1 1'
lw_expect_eq "$(steps_sent)" '*102# 1 1 1 1 1 1 1' "8 steps walk"
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Deep" "the screen of the 8th step"
mark
from "$A1" 'ussd 1'
lw_expect_eq "$(text_n 1)" "$N: a USSD path has at most 8 steps." "a choice after 8 steps makes 9"
# the life of a path
fresh
ussd "$A1" 'ussd *100# 1'
lw_uptime_add 590
mark
ussd "$A1" 'ussd 2'
lw_expect_eq "$(text_n 1)" "$N: Your bonus is 5 units. [end]
Next time in one SMS: ussd *100# 1 2" "a path 590 s after its walk is still there"
fresh
ussd "$A1" 'ussd *100# 1'
lw_uptime_add 610
mark
ussd "$A1" 'ussd 2'
lw_expect_eq "$(text_n 1)" "$N: no USSD menu open. A menu closes at [end], 10 min after its last step or at a restart. Start with ussd and the code." \
    "a path 610 s after its walk is forgotten"

# --- R135c: the walk stops, sends no later step, clears the path and says where and why
menu s103h '0 15' <<'EOF'
Plain answer
EOF
menu s104h '4' </dev/null
menu s105h '5' </dev/null
menu s106h 'ERR operation not allowed' </dev/null
menu s107h 'HANG' </dev/null
stopped() {
    # stopped CODE-AND-CHOICES REPLY STEPS: the reply, no further step, the path cleared, the mode back.
    # With STEPS - the walk stopped by the clock: REPLY is the words after "step <n>:", n is the number of
    # steps begun plus 1, at least one step ran and none is left out but the ones after the cap.
    fresh
    mark
    ussd "$A1" "ussd $1"
    expect_new 1 "the reply to $1"
    if [ "$3" = - ]; then
        _sb=$(grep -c '^begin' "$U/log")
        [ "$_sb" -ge 1 ] || lw_fail "no step ran before the cap for $1"
        [ "$_sb" -lt "$(echo "$1" | wc -w)" ] || lw_fail "every step ran: the cap did not stop $1"
        lw_expect_eq "$(text_n 1)" "$N: USSD stopped at step $((_sb + 1)): $2" "reply to $1"
    else
        lw_expect_eq "$(text_n 1)" "$N: $2" "reply to $1"
        lw_expect_eq "$(steps_sent)" "$3" "steps sent for $1"
    fi
    lw_expect_eq "$(zsets)" '1,0,0 6,0,0' "the mode went back after $1"
    lw_expect_eq "$(hold_is)" tail "the hold ended with the mode back after $1"
    mark
    ussd "$A1" 'ussd 1'
    lw_expect_eq "$(text_n 1)" "$N: no USSD menu open. A menu closes at [end], 10 min after its last step or at a restart. Start with ussd and the code." \
        "the path is cleared after $1"
}
stopped '*103# 1 2' 'USSD stopped at step 1: Plain answer.' '*103#'
stopped '*104#' 'USSD stopped at step 1: the network does not support it.' '*104#'
stopped '*105#' 'USSD stopped at step 1: the network did not answer.' '*105#'
stopped '*106#' 'USSD stopped at step 1: operation not allowed.' '*106#'
stopped '*107#' 'USSD stopped at step 1: no answer in time.' '*107#'
# a step that comes late (the stand-in holds the answer past the limit of the step): no screen in time
menu s108h '1 15 2' <<'EOF'
Slow menu
1 One
EOF
menu s108h_1 '1 15 2' <<'EOF'
Slower menu
1 Two
EOF
menu s108h_1_1 '1 15 2' <<'EOF'
Slowest
EOF
# R135c: 3 min 30 s after its start no later step is sent: the cap here is 4 s, each step takes 2 s
LW_USSD_CAP=4 stopped '*108# 1 1 1' 'no answer in time.' -
# an answer with no text ends or keeps a session but is no screen: no answer in time, at the last step and
# before it (a session the network kept open is ended by the router)
menu s115h '2' </dev/null
menu s116h '0' </dev/null
menu s117h '1' </dev/null
menu s118h '1 15' <<'EOF'
Menu
1 A
EOF
menu s118h_1 '1' </dev/null
stopped '*115#' 'USSD stopped at step 1: no answer in time.' '*115#'
stopped '*116#' 'USSD stopped at step 1: no answer in time.' '*116#'
stopped '*117#' 'USSD stopped at step 1: no answer in time.' '*117#'
lw_expect_eq "$(grep -c 'AT+CUSD=2' "$T/at-calls")" 1 "a session kept open with no text is ended by the router"
stopped '*115# 1 1' 'USSD stopped at step 1: no answer in time.' '*115#'
stopped '*118# 1' 'USSD stopped at step 2: no answer in time.' '*118# 1'

# --- R135f: a replay compares the screens before the last with those of the walk before
fresh
ussd "$A1" 'ussd *100# 3'
# the same menu with other runs of spaces: not a change
menu s100h '1 15' <<'EOF'
Main  menu
1   Balance
2 Data
3     Offers
EOF
mark
ussd "$A1" 'ussd 1'
lw_expect_eq "$(text_n 1)" "$N: Request accepted. [end]
Next time in one SMS: ussd *100# 3 1" "runs of spaces are no change (R135f)"
# a changed screen: the path is cut back to it, the choice is not sent
menu s100h '1 15' <<'EOF'
Main menu
1 Balance
2 Data
3 Offers
EOF
fresh
ussd "$A1" 'ussd *100# 3'
menu s100h_3 '1 15' <<'EOF'
Offers
1 Weekly pack 8 EUR
2 Monthly pack
EOF
mark
ussd "$A1" 'ussd 1'
lw_expect_eq "$(text_n 1)" "$N: menu changed, your 1 not sent:
Offers
1 Weekly pack 8 EUR
2 Monthly pack
Reply: ussd and a number, or ussd back" "a changed screen of step 2: the new screen, the ending of R135g for the path as cut"
lw_expect_eq "$(steps_sent)" '*100# 3 *100# 3' "steps: the walk before, then the replay to the changed screen"
lw_expect_eq "$(zsets)" '1,0,0 6,0,0 1,0,0 6,0,0' "the changed screen ended the session and the mode went back"
lw_expect_eq "$(grep -c 'AT+CUSD=2' "$T/at-calls")" 2 "the router ended the session of both walks (R135f, R135b)"
# the changed screen is the one the next walk compares with
mark
ussd "$A1" 'ussd 1'
lw_expect_eq "$(text_n 1)" "$N: Request accepted. [end]
Next time in one SMS: ussd *100# 3 1" "the next walk goes on from the new screen"
menu s100h_3 '1 15' <<'EOF'
Offers
1 Weekly pack
2 Monthly pack
EOF
# back with a changed screen: nothing sent
fresh
menu s100h '1 15' <<'EOF'
Main menu
1 Balance
2 Data
3 Offers
EOF
ussd "$A1" 'ussd *100# 1 1'
menu s100h '1 15' <<'EOF'
Main menu
1 Balance
2 Data
3 Offers
4 Roaming
EOF
mark
ussd "$A1" 'ussd back'
lw_expect_eq "$(text_n 1)" "$N: menu changed, nothing sent:
Main menu
1 Balance
2 Data
3 Offers
4 Roaming" "back onto a changed screen; the path is the code only, no Reply line"
lw_expect_eq "$(steps_sent)" '*100# 1 1 *100#' "only the code was walked"
# a step before the last that ends the session is R135c, not a change
fresh
ussd "$A1" 'ussd *100# 1'
menu s100h_1 '0 15' <<'EOF'
Balance is gone
EOF
mark
ussd "$A1" 'ussd 2'
lw_expect_eq "$(text_n 1)" "$N: USSD stopped at step 2: Balance is gone." "an ended session before the last step"
menu s100h_1 '1 15' <<'EOF'
Balance
1 Prepaid
2 Bonus
EOF

# --- R139, R138, R133b: UCS2, GSM-7 and 8-bit screens decoded and made ASCII
UH='0053 0074 0061 006E 006A 0065 0020 0072 0061 010D 0075 006E 0061'
menu s110h '0 72' <<EOF
$(printf '%s' "$UH" | tr -d ' ')
EOF
fresh
mark
ussd "$A1" 'ussd *110#'
lw_expect_eq "$(text_n 1)" "$N: Stanje racuna [end]" "UCS2 (dcs 72): Stanje racuna"
printf '0 15\nPick \033<1\033> or 2, 5 \033\145 or \176\n' >"$U/menu/s111h"
mark
ussd "$A1" 'ussd *111#'
lw_expect_eq "$(text_n 1)" "$N: Pick [1] or 2, 5 EUR or u [end]" "GSM-7 (dcs 15): the escape for [ ] and the euro, and the 0x7E of the alphabet (u with a diaeresis)"
menu s112h '0 68' <<'EOF'
4F4B2035
EOF
mark
ussd "$A1" 'ussd *112#'
lw_expect_eq "$(text_n 1)" "$N: OK 5 [end]" "8-bit data (dcs 0x44) in hex"
# DCS 4 is GSM 7-bit (Spanish) in the scheme of USSD (3GPP TS 23.038, section 5), not 8-bit data
printf '0 4\n4F4B2035\n' >"$U/menu/s112h"
mark
ussd "$A1" 'ussd *112#'
lw_expect_eq "$(text_n 1)" "$N: 4F4B2035 [end]" "a text of hex digits with dcs 4 stays text"
# a screen of Cyrillic letters (R133f)
CH='0421 0442 0430 043D 0435'
menu s113h '0 72' <<EOF
$(printf '%s' "$CH" | tr -d ' ')
EOF
mark
ussd "$A1" 'ussd *113#'
lw_expect_eq "$(sms_enc "$((M + 1))")" ucs2 "a screen that R133b would turn into ? goes as UCS2 (R133f)"
lw_expect_eq "$(text_n 1)" "$N: Стане [end]" "the characters as received, the router's words around them"

# --- R137e: the room: 28 SMS used leave 2, a ussd needs 4
fresh
_i=0
while [ "$_i" -lt 28 ]; do echo "$(($(cat "$T/wall") - 60)) o" >>"$RS"; _i=$((_i + 1)); done
mark
from "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1)" "$N: only 2 SMS left today, too few for this. Nothing sent." "28 used"
[ ! -e "$W/walk" ] || lw_fail "a walk started with no room"
lw_expect_eq "$(zsets)" "" "no mode change without room"
# 26 used: the walk runs, and the reply is cut to the SMS that are left
fresh
_i=0
while [ "$_i" -lt 26 ]; do echo "$(($(cat "$T/wall") - 60)) o" >>"$RS"; _i=$((_i + 1)); done
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Main menu" "the walk runs with room for 4"

# --- R133d: a long menu goes in parts of 160 septets, at most 3
LONG=''
_i=1
while [ "$_i" -le 8 ]; do
    LONG="$LONG
$_i Package number $_i price $_i EUR"
    _i=$((_i + 1))
done
menu s114h '1 15' <<EOF
Long menu$LONG
EOF
fresh
mark
ussd "$A1" 'ussd *114#'
expect_new 2 'a menu of about 250 characters'
case $(text_n 1 | head -n 1) in "(1/2) $N: Long menu") ;; *) lw_fail "first part: $(text_n 1 | head -n 1)" ;; esac
case $(text_n 2 | head -n 1) in "(2/2) "*) ;; *) lw_fail "second part: $(text_n 2 | head -n 1)" ;; esac
lw_expect_eq "$(sms_units "$((M + 1))" | awk '$1 <= 160 {print "ok"}')" ok "units of part 1"
LONG=''
_i=1
while [ "$_i" -le 40 ]; do
    LONG="$LONG
$_i Package number $_i price $_i EUR"
    _i=$((_i + 1))
done
menu s114h '1 15' <<EOF
Long menu$LONG
EOF
menu s114h_1 '1 15' <<EOF
Long menu$LONG
EOF
fresh
mark
ussd "$A1" 'ussd *114# 1'
expect_new 3 'a menu of 1200 characters: 3 parts at most'
lw_expect_eq "$(text_n 3 | tail -n 1)" "Reply: ussd and a number, or ussd back" "the last line stays whole (R133d)"
case $(text_n 3 | tail -n 2 | head -n 1) in *...) ;; *) lw_fail "the cut text does not end with ..." ;; esac
lw_expect_eq "$(sms_units "$((M + 3))" | awk '$1 <= 160 {print "ok"}')" ok "units of part 3"

# --- two admins keep their own paths
fresh
ussd "$A1" 'ussd *100# 1'
ussd "$A2" 'ussd *100# 3'
mark
ussd "$A1" 'ussd 2'
lw_expect_eq "$(to_n 1)" 48000000001 "reply to A1"
lw_expect_eq "$(text_n 1)" "$N: Your bonus is 5 units. [end]
Next time in one SMS: ussd *100# 1 2" "A1's path"
mark
ussd "$A2" 'ussd 1'
lw_expect_eq "$(to_n 1)" 48000000002 "reply to A2"
lw_expect_eq "$(text_n 1)" "$N: Request accepted. [end]
Next time in one SMS: ussd *100# 3 1" "A2's path"
echo ok

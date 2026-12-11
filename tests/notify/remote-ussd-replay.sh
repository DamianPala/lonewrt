# R135i, D478, R133d, R133f, R132: the reply that ends a path. A walk of a path with at least one choice that the
# network ends after its last step (` [end]`) gets the line `Next time in one SMS: ussd <code> <choice> ...` after
# the screen, when that command has at most 80 characters; it stays whole in 3 parts and in UCS2 (in UCS2 it is
# left out where it would not fit a part of 67, and ` [end]` stays). A path of only a code, a menu, a stopped or
# a changed walk get no such line. The `help` reply lists data off/on (R132). All on the stand-in modem.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/ussd.inc
. /fw/tests/notify/ussd.inc
NEXT='Next time in one SMS: ussd'
# mk_code LEN: a made-up code of LEN characters, *digits#
mk_code() { printf '*%s#' "$(printf '1234567890%.0s' 1 2 3 4 5 6 7 8 | cut -c1-"$(($1 - 2))")"; }
# long_menu CODE SCREEN: the menu of CODE with one choice, 1, whose answer ends the session; dcs is for both
long_menu() {
    _lmk=$(printf '%s' "$1" | tr '*#' 'sh')
    menu "$_lmk" "1 $3" <<EOF
$2
EOF
    menu "${_lmk}_1" "0 $3" <<EOF
$4
EOF
}

# --- R135i: a choice that the network ends: the screen, ` [end]` and the line with the path as walked
fresh
ussd "$A1" 'ussd *100# 1'
mark
ussd "$A1" 'ussd 2'
lw_expect_eq "$(text_n 1)" "$N: Your bonus is 5 units. [end]
$NEXT *100# 1 2" "two choices"
# the command of the line runs the same walk in one SMS (R132): it gets the same reply
mark
ussd "$A1" 'ussd *100# 1 2'
lw_expect_eq "$(text_n 1)" "$N: Your bonus is 5 units. [end]
$NEXT *100# 1 2" "the command of the line walks the path again"
# a path of one choice
mark
ussd "$A1" 'ussd *100# 2'
lw_expect_eq "$(text_n 1)" "$N: Data left: 10 GB [end]
$NEXT *100# 2" "a code and one choice"
# a session the network ends with its own screen on the last choice
mark
ussd "$A1" 'ussd *100# 1 9'
lw_expect_eq "$(text_n 1)" "$N: Unknown choice [end]
$NEXT *100# 1 9" "a choice the network answers with an ended session"

# --- R135i: a path of only a code, a menu, a stopped walk and a changed menu get no such line
fresh
mark
ussd "$A1" 'ussd *101#'
lw_expect_eq "$(text_n 1)" "$N: Simple answer [end]" "a path of only a code"
fresh
mark
ussd "$A1" 'ussd *100# 1'
lw_expect_eq "$(text_n 1)" "$N: Balance
1 Prepaid
2 Bonus
Reply: ussd and a number, or ussd back" "a menu: the line of R135g, no replay line"
# back onto a menu
fresh
ussd "$A1" 'ussd *100# 1 1'
mark
ussd "$A1" 'ussd back'
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Balance" "back: a menu, no replay line"
lw_expect_no_grep "$T/sms-sent.d/$((M + 1)).txt" 'Next time'
# a step before the last that ends the session is R135c
fresh
ussd "$A1" 'ussd *100# 1'
menu s100h_1 '0 15' <<'MENU'
Balance is gone
MENU
mark
ussd "$A1" 'ussd 2'
lw_expect_eq "$(text_n 1)" "$N: USSD stopped at step 2: Balance is gone." "a stopped walk"
menu s100h_1 '1 15' <<'MENU'
Balance
1 Prepaid
2 Bonus
MENU
# a changed menu is R135f
fresh
ussd "$A1" 'ussd *100# 3'
menu s100h '1 15' <<'MENU'
Main menu
1 Balance
2 Data
3 Offers
4 Roaming
MENU
mark
ussd "$A1" 'ussd 1'
case $(text_n 1) in "$N: menu changed, your 1 not sent:"*) ;; *) lw_fail "no changed menu: $(text_n 1)" ;; esac
lw_expect_no_grep "$T/sms-sent.d/$((M + 1)).txt" 'Next time'
menu s100h '1 15' <<'MENU'
Main menu
1 Balance
2 Data
3 Offers
MENU

# --- D478: the command has at most 80 characters ("ussd " included); 81 gets no line
c=$(mk_code 73)
[ "$(printf 'ussd %s 1' "$c" | wc -c | tr -d ' ')" = 80 ] || lw_fail "the test's command is not 80 characters"
long_menu "$c" 'Long menu' 15 'Done'
fresh
mark
ussd "$A1" "ussd $c 1"
lw_expect_eq "$(text_n 1)" "$N: Done [end]
$NEXT $c 1" "80 characters: the line"
c=$(mk_code 74)
long_menu "$c" 'Long menu' 15 'Done'
fresh
mark
ussd "$A1" "ussd $c 1"
lw_expect_eq "$(text_n 1)" "$N: Done [end]" "81 characters: no line"

# --- R133d: the ending and the line stay whole when the text is cut (3 parts)
LONG=''
_i=1
while [ "$_i" -le 60 ]; do
    LONG="$LONG
$_i Package number $_i price $_i EUR"
    _i=$((_i + 1))
done
long_menu '*114#' 'Long menu' 15 "Long answer$LONG"
fresh
mark
ussd "$A1" 'ussd *114# 1'
expect_new 3 'a screen of 1500 characters: 3 parts at most'
case $(sms_text $((M + 3))) in *"... [end]
$NEXT *114# 1") ;; *) lw_fail "part 3 does not end with ... [end] and the line: $(sms_text $((M + 3)))" ;; esac
for i in 1 2 3; do
    [ "$(sms_units $((M + i)))" -le 160 ] || lw_fail "part $i is over 160 septets"
done
case $(sms_text $((M + 1))) in "(1/3) $N: Long answer"*) ;; *) lw_fail "part 1: $(sms_text $((M + 1)))" ;; esac

# --- R133f: UCS2: the line whole, or left out where it would not fit a part of 67
CH=$(printf '%s' '0421 0442 0430 043D 0435' | tr -d ' ')
long_menu '*113#' "$CH" 72 "$CH"
fresh
mark
ussd "$A1" 'ussd *113# 1'
lw_expect_eq "$(sms_enc "$((M + 1))")" ucs2 "a screen of Cyrillic letters goes as UCS2"
lw_expect_eq "$(text_n 1)" "$N: Стане [end]
$NEXT *113# 1" "UCS2: the line whole"
[ "$(sms_units $((M + 1)))" -le 67 ] || lw_fail "the UCS2 part is over 67"
# a screen of 120 characters in UCS2: 3 parts, the ending and the line whole in the last
ZH=$(printf '0436%.0s' 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30)
long_menu '*115#' "$ZH" 72 "$ZH$ZH$ZH$ZH"
fresh
mark
ussd "$A1" 'ussd *115# 1'
expect_new 3 'a UCS2 screen of 120 characters: 3 parts'
for i in 1 2 3; do
    lw_expect_eq "$(sms_enc "$((M + i))")" ucs2 "part $i goes as UCS2"
    [ "$(sms_units $((M + i)))" -le 67 ] || lw_fail "UCS2 part $i is over 67"
done
case $(sms_text $((M + 3))) in *" [end]
$NEXT *115# 1") ;; *) lw_fail "UCS2 part 3: $(sms_text $((M + 3)))" ;; esac
# a command that makes the ending too long for a UCS2 part: ` [end]` stays whole and the line is left out
c=$(mk_code 40)
long_menu "$c" "$CH" 72 "$CH"
fresh
mark
ussd "$A1" "ussd $c 1"
lw_expect_eq "$(text_n 1)" "$N: Стане [end]" "UCS2 and a long command: [end] whole, no line"

# --- R132: the help reply lists data off/on
fresh
from "$A1" help
lw_expect_eq "$(sms_body "$(sms_out)")" "$N commands: status, reboot, forward on <min>/off, forward last <n>, sms <number> <text>, ussd <code>/<choice>, data off/on" "help lists data off/on"
echo ok

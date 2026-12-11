# R133b, R133d, R133f, R133 (the line of a forwarded SMS), R133g (the date): the text library of remote
# SIM control. A text is made ASCII by the table of R133b, or kept as UCS2 when R133b would turn a
# character into "?", and split into at most 3 SMS of at most 160 septets (the extension characters
# [ \ ] ^ { | } ~ count 2) or 67 characters, with the part marks, `...` and an ending that stays
# whole. The library handles bytes in awk, never ${#} on a text with a character outside ASCII (the
# rootfs awk counts bytes without a locale). All texts here are made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''
admins_set +48000000001
remote_on
# shellcheck disable=SC1091
. /usr/lib/lw/remote-text.sh
NT_NAME=Router
D=/tmp/pk

# tcall FUNCTION ARG...: a library function of the image in a shell of its own, as the service has it
tcall() {
    sh -c '. /usr/lib/lw/common.sh; . /usr/lib/lw/lang.sh; . /usr/lib/lw/notify.sh; . /usr/lib/lw/reboot.sh; . /usr/lib/lw/smsctl.sh
        . /usr/lib/lw/remote.sh; . /usr/lib/lw/remote-text.sh; . /usr/lib/lw/remote-fwd.sh
        nt_config || :; "$@"' sh "$@"
}
# part_units FILE ENC: septets of a GSM-7 part (the extension characters count 2) or characters of a
# UCS2 part (the bytes that start a character)
part_units() {
    if [ "$2" = ucs2 ]; then
        LC_ALL=C tr -d '\200-\277' <"$1" | wc -c | tr -d ' '
    else
        LC_ALL=C tr '\n' ' ' <"$1" | LC_ALL=C awk '{ n = length($0)
            for (i = 1; i <= n; i++) if (index("[\\]^{|}~", substr($0, i, 1))) n++
            print n }'
    fi
}
# pack_is TEXT EXPECTED [ENC]: TEXT alone is one part, EXPECTED, in the coding ENC (default gsm)
pack_is() {
    _pk=$(printf '%s' "$1" | rs_pack 3 "$D")
    lw_expect_eq "$_pk" "1 ${3:-gsm}" "parts and coding of '$1'"
    lw_expect_eq "$(cat "$D/1")" "$2" "text of '$1'"
}
# rep TEXT N: TEXT N times; body N: N times x
rep() {
    _rp=''
    _ri=0
    while [ "$_ri" -lt "$2" ]; do
        _rp=$_rp$1
        _ri=$((_ri + 1))
    done
    printf '%s' "$_rp"
}
body() { rep x "$1"; }
H='Router: SMS from A at 10:00'

# --- R133b: the table, row by row; each stays GSM-7
pack_is 'a one' 'a one'
pack_is "$(printf 'a\r\nb')" "$(printf 'a\nb')"
pack_is "$(printf 'a\rb')" "$(printf 'a\nb')"
pack_is "$(printf 'a\tb')" 'a b'
pack_is 'Cost 5€ or 5 €' 'Cost 5EUR or 5 EUR'
pack_is '‘x’ ‚y‛ “z” „w‟' "'x' 'y' \"z\" \"w\""
pack_is 'a‐b‑c‒d–e—f―g−h' 'a-b-c-d-e-f-g-h'
pack_is 'wait… more' 'wait... more'
pack_is 'č ć š ž đ Č Ć Š Ž Đ' 'c c s z dj C C S Z Dj'
pack_is 'ł Ł ø Ø ß æ Æ œ Œ' 'l L o O ss ae AE oe OE'
pack_is 'é è ê ë ñ ü ö ä å ç ý ÿ' 'e e e e n u o a a c y y'
pack_is 'Ą ę ś ź ż ó ń ć Ő ű Ř ě' 'A e s z z o n c O u R e'
pack_is 'Ș ț Ğ ı İ Ŋ' 'S t G i I N'
pack_is 'say `hi` [end]' "say 'hi' [end]"
# a character outside printable ASCII that the table does not know makes the text UCS2; with no
# character of its own left (a 4-byte one became ?) it stays GSM-7 with the ?
pack_is "$(printf 'a\377b')" 'a?b'
pack_is 'Hi 😀' 'Hi ?'
pack_is 'Hi 😀 `x`' "Hi ? 'x'"
# the trailing spaces and line breaks of a text are dropped
pack_is "$(printf 'abc  \n\n')" 'abc'

# --- R133f: a character that R133b would make "?" sends the whole text as UCS2, as received
pack_is 'Ваш код 4821' 'Ваш код 4821' ucs2
pack_is 'Ваш čđ € `x`' 'Ваш čđ € `x`' ucs2
pack_is 'Hi 😀 Ваш' 'Hi ? Ваш' ucs2
pack_is 'Dzień dobry, 你好' 'Dzień dobry, 你好' ucs2
pack_is "$(printf 'Ваш\377x')" 'Ваш?x' ucs2
# the scenario: the router's own line and a Cyrillic text from MTS, one UCS2 SMS
printf '%s' 'Ваш код 4821' >/tmp/txt
_pk=$(tcall rs_fwd_text MTS 14:05 /tmp/txt | rs_pack 3 "$D")
lw_expect_eq "$_pk" '1 ucs2' "R133f scenario"
lw_expect_eq "$(cat "$D/1")" "Home router: SMS from MTS at 14:05
Ваш код 4821" "R133f scenario text"

# --- R133: the line of a forwarded SMS, the sender as the chat shows it (R39a)
printf '%s' 'Your code is 482193' >/tmp/txt
lw_expect_eq "$(tcall rs_fwd_text Viber 14:05 /tmp/txt)" "Home router: SMS from Viber at 14:05
Your code is 482193" "line of a forwarded SMS"
lw_expect_eq "$(tcall rs_fwd_text 48000000099 14:05 /tmp/txt | head -n 1)" 'Home router: SMS from +48000000099 at 14:05' \
    "a number of 9 digits gets a +"
lw_expect_eq "$(tcall rs_fwd_text 1466 14:05 /tmp/txt | head -n 1)" 'Home router: SMS from 1466 at 14:05' \
    "a short number stays"
lw_expect_eq "$(tcall rs_fwd_text "$(printf 'Ev\nil\tName')" 14:05 /tmp/txt | head -n 1)" 'Home router: SMS from Ev il Name at 14:05' \
    "a sender with line breaks"
lw_expect_eq "$(tcall rs_fwd_text '' 14:05 /tmp/txt | head -n 1)" 'Home router: SMS from unknown at 14:05' "no sender"

# --- R133g: the time of the SMS; the router's clock is 2026-11-07 11:20
w() { tcall rs_when "$1" dated; }
lw_expect_eq "$(tcall rs_when '11/06/26 09:30:00')" 09:30 "a plain forward shows the time only (R133)"
lw_expect_eq "$(w '11/07/26 14:05:09')" 14:05 "today"
lw_expect_eq "$(w '11/06/26 09:30:00')" '6 Nov 09:30' "yesterday"
lw_expect_eq "$(w '12/25/25 10:00:00')" '25 Dec 10:00' "last year"
lw_expect_eq "$(w '11/08/26 09:30:00')" 09:30 "a day ahead (a clock behind) shows the time only"
lw_expect_eq "$(w '')" unknown "no time"
lw_expect_eq "$(w 'garbage')" unknown "unreadable time"

# --- R133d: one SMS is 160 septets with the line of the router, no part mark
printf '%s\n%s' "$H" "$(body 132)" | rs_pack 3 "$D" >/dev/null
[ ! -e "$D/2" ] || lw_fail "160 septets are one SMS"
lw_expect_eq "$(part_units "$D/1" gsm)" 160 "septets of the one SMS"
case $(cat "$D/1") in '(1/'*) lw_fail "a part mark on one SMS" ;; esac
# 161: two parts, each within 160 with its mark, and nothing lost
printf '%s\n%s' "$H" "$(body 133)" | rs_pack 3 "$D" >/dev/null
[ -e "$D/2" ] && [ ! -e "$D/3" ] || lw_fail "161 septets are two SMS"
lw_expect_eq "$(head -c 6 "$D/1")" '(1/2) ' "mark of part 1"
lw_expect_eq "$(head -c 6 "$D/2")" '(2/2) ' "mark of part 2"
[ "$(part_units "$D/1" gsm)" -le 160 ] && [ "$(part_units "$D/2" gsm)" -le 160 ] || lw_fail "a part over 160"
lw_expect_eq "$(cat "$D/1" "$D/2" | tr -d '\n' | sed 's/([12]\/2) //g')" "$H$(body 133)" "text of the two parts"
# the extension characters count 2: 66 of them and the line are 160, 67 are two SMS
printf '%s\n%s' "$H" "$(rep '[' 66)" | rs_pack 3 "$D" >/dev/null
[ ! -e "$D/2" ] || lw_fail "66 [ and the line are 160 septets"
lw_expect_eq "$(part_units "$D/1" gsm)" 160 "septets of 66 ["
printf '%s\n%s' "$H" "$(rep '[' 67)" | rs_pack 3 "$D" >/dev/null
[ -e "$D/2" ] || lw_fail "67 [ and the line are 162 septets"
for c in '[' ']' '{' '}' '\' '^' '|' '~'; do
    printf '%s\n%s' "$H" "$(rep "$c" 67)" | rs_pack 3 "$D" >/dev/null
    [ -e "$D/2" ] || lw_fail "$c does not count 2 septets"
    [ "$(part_units "$D/1" gsm)" -le 160 ] && [ "$(part_units "$D/2" gsm)" -le 160 ] || lw_fail "a part of $c over 160"
done
# three parts hold 400 characters; more is cut and ends with ...
printf '%s\n%s' "$H" "$(body 400)" | rs_pack 3 "$D" >/dev/null
[ -e "$D/3" ] || lw_fail "400 characters need 3 SMS"
lw_expect_eq "$(head -c 6 "$D/3")" '(3/3) ' "mark of part 3"
case $(cat "$D/3") in *...) lw_fail "a text that fits is cut" ;; esac
printf '%s\n%s' "$H" "$(body 700)" | rs_pack 3 "$D" >/dev/null
[ -e "$D/3" ] && [ ! -e "$D/4" ] || lw_fail "at most 3 SMS"
for i in 1 2 3; do [ "$(part_units "$D/$i" gsm)" -le 160 ] || lw_fail "part $i over 160"; done
case $(cat "$D/3") in *xxx...) ;; *) lw_fail "the cut text does not end with ..." ;; esac
lw_expect_eq "$(part_units "$D/3" gsm)" 160 "the cut part is full"
# the room of R137e: 2 parts, 1 part
printf '%s\n%s' "$H" "$(body 400)" | rs_pack 2 "$D" >/dev/null
[ -e "$D/2" ] && [ ! -e "$D/3" ] || lw_fail "2 parts asked"
case $(cat "$D/2") in *...) ;; *) lw_fail "2 parts: the last does not end with ..." ;; esac
lw_expect_eq "$(head -c 6 "$D/1")" '(1/2) ' "mark with 2 parts"
printf '%s\n%s' "$H" "$(body 400)" | rs_pack 1 "$D" >/dev/null
[ -e "$D/1" ] && [ ! -e "$D/2" ] || lw_fail "1 part asked"
case $(cat "$D/1") in *...) ;; *) lw_fail "1 part: not cut with ..." ;; esac
case $(cat "$D/1") in '(1/'*) lw_fail "a mark on a single part" ;; esac
lw_expect_eq "$(part_units "$D/1" gsm)" 160 "the one cut SMS is full"
lw_expect_eq "$(printf '%s\n%s' "$H" "$(body 400)" | rs_pack 0 "$D")" '0 gsm' "no part fits"
[ ! -e "$D/1" ] || lw_fail "a part written for 0"
# a [ is never cut in two: the cut text of brackets stays within 160
printf '%s\n%s' "$H" "$(rep '[' 400)" | rs_pack 3 "$D" >/dev/null
for i in 1 2 3; do [ "$(part_units "$D/$i" gsm)" -le 160 ] || lw_fail "bracket part $i over 160"; done
case $(cat "$D/3") in *...) ;; *) lw_fail "cut brackets: no ..." ;; esac

# --- R133d: the ending stays whole, after the ...
printf '%s\n%s' "$H" "$(body 700)" | rs_pack 3 "$D" ' [end]' >/dev/null
case $(cat "$D/3") in *'xxx... [end]') ;; *) lw_fail "the ending is not whole after ...: $(cat "$D/3")" ;; esac
[ "$(part_units "$D/3" gsm)" -le 160 ] || lw_fail "part 3 with the ending over 160"
# a text that fills two parts exactly: the ending goes to a third, whole, and never alone (R133d)
printf '%s\n%s' "$H" "$(body 280)" | rs_pack 3 "$D" >/dev/null
[ ! -e "$D/3" ] || lw_fail "28 + 280 septets fit two parts of 154"
printf '%s\n%s' "$H" "$(body 280)" | rs_pack 3 "$D" ' [end]' >/dev/null
lw_expect_eq "$(cat "$D/3")" '(3/3) x [end]' "the ending that does not fit takes the last character of the text with it (R133d)"
# R133d: the ending never starts a part, and no part starts with a space after its mark: for every length of
# a text of words around the end of one and of two parts, with and without the line of R135i
LINE='
Next time in one SMS: ussd *1# 2'
words() { awk -v n="$1" 'BEGIN { s = ""; while (length(s) < n) s = s "abcd "; printf "%s", substr(s, 1, n) }'; }
n=110
while [ "$n" -le 330 ]; do
    for after in '' "$LINE"; do
        printf '%s\n%s' "$H" "$(words "$n")" | rs_pack 3 "$D" ' [end]' "$after" >/dev/null
        for f in "$D"/*; do
            case $(cat "$f") in
                '('?'/'?')  '*) lw_fail "text of $n: part $(basename "$f") starts with a space or the ending: $(cat "$f")" ;;
            esac
        done
        case $(cat "$D/$(ls "$D" | wc -l | tr -d ' ')") in
            *' [end]'*) ;;
            *) lw_fail "text of $n: the last part has no ending" ;;
        esac
    done
    n=$((n + 1))
done
# R133d: the ending takes the last whole word of the text with it, not one character, and the part before
# ends with the word before it
printf '%s\n%s' "$H" "$(words 280)" | rs_pack 3 "$D" ' [end]' >/dev/null
lw_expect_eq "$(cat "$D/3")" '(3/3) abcd [end]' "the ending takes the last word of the text with it"
case $(cat "$D/2") in *' abcd') ;; *) lw_fail "part 2 does not end with the word before: $(cat "$D/2")" ;; esac
# an ending of several lines (R135g) stays whole too
END2='
Reply: ussd and a number, or ussd back'
printf '%s\n%s' "$H" "$(body 700)" | rs_pack 3 "$D" "$END2" >/dev/null
case $(cat "$D/3") in *"...
Reply: ussd and a number, or ussd back") ;; *) lw_fail "the last line of R135g is not whole" ;; esac
[ "$(part_units "$D/3" gsm)" -le 160 ] || lw_fail "part 3 with the line of R135g over 160"
# the line of R135i after ` [end]` (the fourth argument) is part of the ending: whole after the ..., one SMS
LINE='
Next time in one SMS: ussd *1# 2'
printf '%s\n%s' "$H" "$(body 700)" | rs_pack 3 "$D" ' [end]' "$LINE" >/dev/null
case $(cat "$D/3") in *"xxx... [end]
Next time in one SMS: ussd *1# 2") ;; *) lw_fail "the line of R135i is not whole after ...: $(cat "$D/3")" ;; esac
[ "$(part_units "$D/3" gsm)" -le 160 ] || lw_fail "part 3 with the line of R135i over 160"
printf '%s\n%s' "$H" 'Menu' | rs_pack 3 "$D" ' [end]' "$LINE" >/dev/null
lw_expect_eq "$(cat "$D/1")" "$H
Menu [end]
Next time in one SMS: ussd *1# 2" "a short text with the ending and the line"
# R135i: the line goes in only where the reply has as many parts with it as without it
printf '%s\n%s' "$H" "$(body 90)" | rs_pack 3 "$D" ' [end]' "$LINE" >/dev/null
[ ! -e "$D/2" ] || lw_fail "a text that fits one SMS with the line went in two"
case $(cat "$D/1") in *' [end]
Next time in one SMS: ussd *1# 2') ;; *) lw_fail "a text that fits with the line: $(cat "$D/1")" ;; esac
printf '%s\n%s' "$H" "$(body 100)" | rs_pack 3 "$D" ' [end]' "$LINE" >/dev/null
[ ! -e "$D/2" ] || lw_fail "the line cost an SMS (one part with the ending, two with the line)"
lw_expect_eq "$(cat "$D/1" | tail -n 1)" "$(body 100) [end]" "the line stays out and the ending stays after the text"
printf '%s\n%s' "$H" "$(body 230)" | rs_pack 3 "$D" ' [end]' "$LINE" >/dev/null
[ -e "$D/2" ] && [ ! -e "$D/3" ] || lw_fail "230 characters and the line are two parts"
case $(cat "$D/2") in *' [end]
Next time in one SMS: ussd *1# 2') ;; *) lw_fail "two parts with the line: $(cat "$D/2")" ;; esac
printf '%s\n%s' "$H" "$(body 262)" | rs_pack 3 "$D" ' [end]' "$LINE" >/dev/null
[ -e "$D/2" ] && [ ! -e "$D/3" ] || lw_fail "the line cost the third SMS"
case $(cat "$D/2") in *'xx [end]') ;; *) lw_fail "two parts, no line: $(cat "$D/2")" ;; esac
# R135i: a text that is whole in 3 parts without the line is not cut to make room for it
printf '%s\n%s' "$H" "$(body 420)" | rs_pack 3 "$D" ' [end]' "$LINE" >/dev/null
case $(cat "$D/3") in *'xx [end]') ;; *) lw_fail "the line cut a text that is whole without it: $(cat "$D/3")" ;; esac
# one SMS and an ending
printf '%s\n%s' "$H" 'Menu' | rs_pack 3 "$D" ' [end]' >/dev/null
lw_expect_eq "$(cat "$D/1")" "$H
Menu [end]" "a short text with the ending"

# --- R133f: 67 characters a part, marks and endings as in R133d
H2='Router: SMS from A at 10:00'
printf '%s\n%s' "$H2" "$(rep ж 39)" | rs_pack 3 "$D" >/dev/null
[ ! -e "$D/2" ] || lw_fail "28 + 39 characters are 67: one SMS"
lw_expect_eq "$(part_units "$D/1" ucs2)" 67 "characters of the one UCS2 SMS"
printf '%s\n%s' "$H2" "$(rep ж 40)" | rs_pack 3 "$D" >/dev/null
[ -e "$D/2" ] && [ ! -e "$D/3" ] || lw_fail "68 characters are two UCS2 SMS"
[ "$(part_units "$D/1" ucs2)" -le 67 ] && [ "$(part_units "$D/2" ucs2)" -le 67 ] || lw_fail "a UCS2 part over 67"
printf '%s\n%s' "$H2" "$(rep ж 300)" | rs_pack 3 "$D" ' [end]' >/dev/null
[ -e "$D/3" ] && [ ! -e "$D/4" ] || lw_fail "UCS2: at most 3 SMS"
for i in 1 2 3; do [ "$(part_units "$D/$i" ucs2)" -le 67 ] || lw_fail "UCS2 part $i over 67"; done
case $(cat "$D/3") in *'ж... [end]') ;; *) lw_fail "UCS2: ... and the ending: $(cat "$D/3")" ;; esac
printf '%s\n%s' "$H2" "$(rep ж 30)" | rs_pack 3 "$D" ' [end]' "$LINE" >/dev/null
[ ! -e "$D/2" ] || lw_fail "UCS2: the line cost an SMS"
lw_expect_eq "$(tail -n 1 "$D/1")" "$(rep ж 30) [end]" "UCS2: no line when it would cost an SMS"
# the line of R135i in UCS2: whole in the last part, and left out where the ending with it would not fit a part
printf '%s\n%s' "$H2" "$(rep ж 300)" | rs_pack 3 "$D" ' [end]' "$LINE" >/dev/null
case $(cat "$D/3") in *"ж... [end]
Next time in one SMS: ussd *1# 2") ;; *) lw_fail "UCS2: the line of R135i: $(cat "$D/3")" ;; esac
for i in 1 2 3; do [ "$(part_units "$D/$i" ucs2)" -le 67 ] || lw_fail "UCS2 part $i with the line over 67"; done
LONGLINE='
Next time in one SMS: ussd *111# 1 2 3 4 5 6 7 8 9 1 2 3 4 5 6 7'
printf '%s\n%s' "$H2" "$(rep ж 300)" | rs_pack 3 "$D" ' [end]' "$LONGLINE" >/dev/null
case $(cat "$D/3") in *"ж... [end]") ;; *) lw_fail "UCS2: the line that does not fit stays out: $(cat "$D/3")" ;; esac
# a part of a UCS2 text with no character outside ASCII goes as GSM-7, so its ` becomes '
printf '%s\n%s' "$H2" "\`x\` $(rep a 40) Ваш" | rs_pack 3 "$D" >/dev/null
case $(cat "$D/1") in *'`'*) lw_fail "a backtick in a part that goes as GSM-7" ;; esac
case $(cat "$D/2") in *'a Ваш') ;; *) lw_fail "UCS2 part 2: $(cat "$D/2")" ;; esac
# in UCS2 a [ counts 1
printf '%s\n%s' "$H2" "Ваш $(rep '[' 35)" | rs_pack 3 "$D" >/dev/null
[ ! -e "$D/2" ] || lw_fail "UCS2: [ counts 1 character"
echo ok

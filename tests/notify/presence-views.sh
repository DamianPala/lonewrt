# R86 to R86d, R86f, R86g, R86h, R91 (SPEC): /presence answers with a photo of the month calendar, its
# caption and buttons; a previous month; the caps of the caption; Hours; one day; a bad date; the
# picture is a colour P3 packed by cjpeg (size and pixel colours decoded here); the cold-cache answer
# at once; a cache that cannot be built; presence off; a picture that cannot be made or is refused;
# the Polish texts and the English labels for a letter the font lacks. The real lw-presence runs on a
# made-up history (tests/notify/presence.inc).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/presence.inc
. /fw/tests/notify/presence.inc

CAL_EN='🏠 8 nights in November, across 8 stays
Dark: someone there · light: short visit · white: empty · stripes: no data
<pre>23 Nov – 24 Nov  1 night  1 phone
20 Nov – 21 Nov  1 night  1 phone
17 Nov – 18 Nov  1 night  1 phone
14 Nov – 15 Nov  1 night  2 phones
11 Nov – 12 Nov  1 night  1 phone</pre>
+3 more stays (CSV)
Short visits: 7 Nov, 10 Nov, 13 Nov, +1 more.
No data: 16 Nov, 19 Nov 03–07, 22 Nov 22 – 23 Nov 07, +2 more.
One day: /presence 25.11'

no_leftovers() {
    lw_expect_eq "$(find /tmp/lw-notify -name 'upload.*' -o -name 'pres.*' -o -name 'body.*' -o -name 'err.*')" "" \
        "files left in RAM"
}
# photo_ok N CAPTION: message N is a JPEG photo called presence.jpg with this caption, HTML
photo_ok() {
    lw_expect_eq "$(cat "$G/sent/$1.photoname")" presence.jpg "file name of message $1"
    lw_expect_eq "$(cat "$G/sent/$1.phototype")" image/jpeg "photo type of message $1"
    lw_expect_eq "$(sent_text "$1")" "$2" "caption of message $1"
    lw_expect_eq "$(mode_of "$1")" HTML "parse mode of message $1"
    [ "${#2}" -le 1000 ] || lw_fail "caption of message $1 is over the limit: ${#2}"
}
# the pictures the bot made are deleted after the upload (no_leftovers), and the JPEG sent is the one cjpeg wrote
sent_is_picture() { cmp "$G/sent/$1.photo" "$T/qr/pic/$2.jpg" || lw_fail "message $1 is not the picture $2"; }

pb_setup
pb_fixture

# --- /presence: the photo of the current month (R86, R86a)
pb_ask /presence
lw_expect_eq "$PB_M" 1 "one message"
photo_ok 1 "$CAL_EN"
lw_expect_eq "$(markup_of 1)" '{"inline_keyboard":[[{"text":"‹ October","callback_data":"pr:m:2026-10"},{"text":"Hours","callback_data":"pr:h"},{"text":"CSV","callback_data":"pr:csv"}]]}' \
    "buttons of the current month: older month, Hours, CSV"
sent_is_picture 1 1
no_leftovers
lw_expect_eq "$(cat "$T/syslog" | grep -c .)" 0 "syslog after a photo"
# the keyboard button and a command with a different case and the bot's name answer the same
pb_ask '🏠 Presence'
photo_ok "$PB_M" "$CAL_EN"
expect_all_html

# --- the picture: a colour P3 of 684 x 493 pixels (R86f); colours of the day states (R82): the cell
# of day d is at column (d + 5) % 7 and row (d + 5) / 7 for a month that starts on a Sunday
lw_expect_eq "$(ppm_dim)" "684 493" "the calendar's size"
lw_expect_eq "$(sed -n 1p "$T/qr/pic/last.ppm")" P3 "PNM kind"
lw_expect_eq "$(sed -n 3p "$T/qr/pic/last.ppm")" 255 "PNM maxval"
cell() { # cell DAY: the colour near the top left corner of the day's cell
    _i=$(($1 + 5))
    ppm_px $((8 + (_i % 7) * 96 + 4)) $((33 + (_i / 7) * 76 + 4))
}
lw_expect_eq "$(cell 2)" "31 95 153" "stay (2 Nov): #1f5f99"
lw_expect_eq "$(cell 7)" "158 197 232" "short visit (7 Nov): #9ec5e8"
lw_expect_eq "$(cell 19)" "255 255 255" "empty (19 Nov): white"
[ "$(cell 1)" != "255 255 255" ] || lw_fail "no data (1 Nov) is drawn as an empty day"
[ "$(cell 28)" != "255 255 255" ] && [ "$(cell 28)" != "31 95 153" ] || lw_fail "a future day (28 Nov) has the colour of a past one"

# --- the previous month by a button: a new photo, the old message stays as it was (R86b)
e=$(edits)
tg_tap "$TG_CHAT" 1 pr:m:2026-10
pass
photo_ok "$(sent)" '🏠 No stays in October
Dark: someone there · light: short visit · white: empty · stripes: no data
One day: /presence 31.10'
lw_expect_eq "$(markup_of "$(sent)")" '{"inline_keyboard":[[{"text":"November ›","callback_data":"pr:m:2026-11"},{"text":"Hours","callback_data":"pr:h"},{"text":"CSV","callback_data":"pr:csv"}]]}' \
    "buttons of a past month: no older month, the newer one"
lw_expect_eq "$(edits)" "$e" "the old message is not edited"
lw_expect_eq "$(shown 1)" "$CAL_EN" "the old caption"
lw_expect_eq "$(ppm_dim)" "684 417" "October's size (five weeks)"
# a month without data: a pop-up, no message (R86b)
n=$(sent)
a=$(answers)
tg_tap "$TG_CHAT" 1 pr:m:2026-09
pass
lw_expect_eq "$(sent)" "$n" "no message for a month without data"
lw_expect_eq "$(answer_text "$(answers)")" "No data for September." "the pop-up"
lw_expect_eq "$(answers)" $((a + 1)) "one answer"
# a month that is not a month, and an unknown button: only the spinner stops
tg_tap "$TG_CHAT" 1 pr:m:20xx-99
pass
tg_tap "$TG_CHAT" 1 pr:zz
pass
lw_expect_eq "$(sent)" "$n" "nothing sent for a bad button"
no_leftovers

# --- the caps (R86a, D234): 8 stays give 5 and "+3 more stays", 4 visits 3 and "+1 more", 5 runs
# without samples 3 and "+2 more" (already in CAL_EN); a month with no cap reached has no "+n more"
pb_setup
pb_fixture
pb_ask '/presence'
tg_tap "$TG_CHAT" "$PB_M" pr:m:2026-10
pass
case $(last_text) in *more*) lw_fail "a month with nothing to cap has a +n more: $(last_text)" ;; esac
# adjacent no-data hours are one entry: the whole of 1 Nov and nothing else on it
lw_expect_eq "$(lw-presence query gaps 2026-11-01 2026-11-01)" "G	2026-11-01 00	2026-11-01 23	24" "the gap of 1 Nov"

# --- Hours (R86c)
pb_setup
pb_fixture
pb_ask /presence
tg_tap "$TG_CHAT" "$PB_M" pr:h
pass
photo_ok "$(sent)" '🏠 27 Oct – 25 Nov, hour by hour
Grey: nobody here · blue: someone here, darker = longer activity (home devices such as the TV count too) · stripes: no data
Empty since yesterday 09:55.
No data: 16 Nov, 19 Nov 03–07, 22 Nov 22 – 23 Nov 07, +2 more.'
lw_expect_eq "$(markup_of "$(sent)")" "" "Hours has no buttons"
lw_expect_eq "$(ppm_dim)" "684 731" "Hours: 30 rows of 24 hours"
no_leftovers
# someone here now: a stay that goes on (the phone's second evening joins it: 9 nights, 8 stays)
PB_EXTRA="on $GA 29 20:00 30 14:00"
pb_setup
pb_fixture
pb_ask /presence
case $(last_text) in *'23 Nov – now     2 nights  1 phone'*) ;; *) lw_fail "an ongoing stay is not listed with 'now': $(last_text)" ;; esac
tg_tap "$TG_CHAT" "$PB_M" pr:h
pass
expect_last 'Someone here now, since 23 Nov 20:00.'
# no data since: the newest sample is older than 15 min
pb_clock '2026-11-25 16:00'
tg_tap "$TG_CHAT" "$PB_M" pr:h
pass
expect_last 'No data since today 13:55.'
PB_EXTRA=

# --- one day (R86d)
pb_setup
pb_fixture
pb_ask '/presence 14.11'
photo_ok "$PB_M" '🏠 Sat 14 Nov · stay 14 Nov – 15 Nov
Grey: not here · blue: here, darker = longer activity · stripes: no data
1 Whole flat · 2 iPhone-13 (…00:01) · 3 iPhone-13 (…00:02) · 4 TV-living-room'
lw_expect_eq "$(ppm_dim)" "706 177" "a day with 4 rows"
lw_expect_eq "$(markup_of "$PB_M")" "" "a day has no buttons"
pb_ask '/presence 12.11'
photo_ok "$PB_M" '🏠 Thu 12 Nov · stay 11 Nov – 12 Nov
1 phone overnight.
Grey: not here · blue: here, darker = longer activity · stripes: no data
1 Whole flat · 2 iPhone-13 · 3 TV-living-room'
pb_ask '/presence 07.11.2026'
photo_ok "$PB_M" '🏠 Sat 7 Nov · short visit
Grey: not here · blue: here, darker = longer activity · stripes: no data
1 Whole flat · 2 Galaxy-A54 · 3 TV-living-room'
# a day without a year is the latest such day that is not in the future: 30 Nov is 30 Nov 2025
pb_ask '/presence 30.11'
lw_expect_eq "$(last_text)" '🏠 No data for 30 Nov 2025.' "a day before the history"
pb_ask '/presence 1.11'
lw_expect_eq "$(last_text)" '🏠 No data for 1 Nov 2026.' "a day with no sample"
# a bad date gives the hint and no picture
n=$(pic_n)
for bad in 31.2 0.5 5.13 7.11.26 abc 12.11.2026x 7. .7; do
    pb_ask "/presence $bad"
    lw_expect_eq "$(last_text)" '🏠 Send a day as /presence 7.11 or /presence 7.11.2026.' "the hint for '$bad'"
done
lw_expect_eq "$(pic_n)" "$n" "no picture for a bad date"
# a day with 7 devices (six phones and the TV): 5 are drawn, guests first, "+2 more devices"
PB_EXTRA="on aaaa00000010 24 12:00 24 13:00
on aaaa00000011 24 12:00 24 13:00
on aaaa00000012 24 12:00 24 13:00
on aaaa00000013 24 12:00 24 13:00
on aaaa00000014 24 12:00 24 13:00
on aaaa00000015 24 12:00 24 13:00"
pb_setup
pb_fixture
pb_ask '/presence 19.11'
PB_EXTRA=
case $(last_text) in *'+2 more devices'*) ;; *) lw_fail "no '+2 more devices': $(last_text)" ;; esac
lw_expect_eq "$(ppm_dim)" "706 245" "1 flat row and 5 devices"
no_leftovers

# --- presence off: the same text for everything, no recorder work, no picture (R84a)
pb_setup
pb_fixture
uci set lw_state.settings.presence=0
uci commit lw_state
n=$(pic_n)
for t in /presence '/presence 7.11' '/presence alerts on' '🏠 Presence'; do
    pb_ask "$t"
    lw_expect_eq "$(last_text)" '🏠 Presence is off on this router. Turn it on in LuCI: Status › Presence.' "'$t' with presence off"
done
tg_tap "$TG_CHAT" 1 pr:h
pass
lw_expect_eq "$(answer_text "$(answers)")" '🏠 Presence is off on this router. Turn it on in LuCI: Status › Presence.' "a tap with presence off"
lw_expect_eq "$(pic_n)" "$n" "no picture with presence off"

# --- the cache is not ready (R86): the answer comes at once, one line, nothing else; the build runs
# behind it and the next answer is the real one
pb_setup
pb_fixture
export LW_PRESENCE_CACHE_FG=
rm -rf /tmp/lw-presence/cache
n=$(pic_n)
t0=$(date +%s)
pb_ask /presence
lw_expect_eq "$(last_text)" '🏠 The presence data are being prepared, try again in a minute.' "a cold cache"
[ "$(elapsed_since "$t0")" -le 5 ] || lw_fail "the cold answer took $(elapsed_since "$t0") s"
lw_expect_eq "$(pic_n)" "$n" "no picture while the cache is made"
lw_expect_eq "$(mode_of "$PB_M")" HTML "the cold answer is a text"
# a tap gets a pop-up and nothing else
pb_ready
rm -rf /tmp/lw-presence/cache
a=$(answers)
s0=$(sent)
tg_tap "$TG_CHAT" "$PB_M" pr:h
pass
lw_expect_eq "$(sent)" "$s0" "no message for a tap while the cache is made"
lw_expect_eq "$(answer_text "$(answers)")" '🏠 The presence data are being prepared, try again in a minute.' "the pop-up"
pb_ready
pb_ask /presence
photo_ok "$PB_M" "$CAL_EN"
export LW_PRESENCE_CACHE_FG=1

# --- a class change (a tap on Home devices, R90a): the previous cache answers at once with the old
# classes, not "being prepared" (R83h, R83j); the answer after the new cache is made has the new ones
pb_setup
pb_fixture
pb_ready
export LW_PRESENCE_CACHE_FG=
echo 4 >"$T/pr/nice-delay"
lw-presence class "$TV" guest
lw_expect_eq "$(lw-presence ready >/dev/null 2>&1; echo $?)" 3 "ready tells the previous cache answers"
pb_ask /presence
photo_ok "$PB_M" "$CAL_EN"
sleep 8
rm "$T/pr/nice-delay"
export LW_PRESENCE_CACHE_FG=1
pb_ask /presence
[ "$(last_text)" != "$CAL_EN" ] || lw_fail "the calendar did not change after the new cache was made"

# --- the cache cannot be built (a failed build is not retried by a pass): its own answer and one syslog
# line, not "being prepared" (D-session 3)
pb_setup
pb_fixture
export LW_PRESENCE_CACHE_FG=
rm -rf /tmp/lw-presence/cache
# pass 1 of the recorder fails, as it would for a history it cannot read
printf 'BEGIN { exit 1 }\n' >/usr/share/lw/presence/pass1.awk
lw-presence ready || :
_w=0
while [ ! -s /tmp/lw-presence/cache.failed ] && [ "$_w" -lt 20 ]; do sleep 1; _w=$((_w + 1)); done
[ -s /tmp/lw-presence/cache.failed ] || lw_fail "the build of a broken history did not fail"
lw_expect_eq "$(lw-presence ready >/dev/null 2>&1; echo $?)" 2 "ready after a failed build"
pb_ask /presence
lw_expect_eq "$(last_text)" '🏠 Presence data cannot be read.' "the answer after a failed build"
case $(cat "$T/syslog") in *'lw-notify: presence data not shown: the class table could not be built'*) ;; *) lw_fail "no syslog line: $(cat "$T/syslog")" ;; esac
export LW_PRESENCE_CACHE_FG=1
cp /fw/src/files/usr/share/lw/presence/pass1.awk /usr/share/lw/presence/pass1.awk

# --- a picture that cannot be made, or that Telegram refuses: the caption goes as text, one log line
# (R86f)
pb_setup
pb_fixture
echo fail >"$T/qr/jpeg_mode"
pb_ask /presence
lw_expect_eq "$(last_text)" "$CAL_EN" "no picture: the caption as text"
[ ! -f "$G/sent/$PB_M.photo" ] || lw_fail "a photo was sent although cjpeg failed"
lw_expect_eq "$(mode_of "$PB_M")" HTML "mode of the text"
lw_expect_eq "$(grep -c 'lw-notify: presence photo not sent: no picture could be made, sent as text' "$T/syslog")" 1 "the log line"
rm -f "$T/qr/jpeg_mode"
qr_off
pb_ask /presence
lw_expect_eq "$(last_text)" "$CAL_EN" "a router without cjpeg: the caption as text"
qr_on
echo 400 >"$G/reject_photo"
pb_ask /presence
lw_expect_eq "$(last_text)" "$CAL_EN" "Telegram refused the photo: the caption as text"
lw_expect_eq "$(grep -c 'lw-notify: presence photo not sent: Telegram refused it (HTTP 400), sent as text' "$T/syslog")" 1 "the log line for a refusal"
rm -f "$G/reject_photo"
# the network fails during the upload: the caption goes as text, once, and is not repeated (D312; the
# full cases are in presence-upload-fail.sh)
echo net >"$G/photo_fail"
s0=$(sent)
pb_ask /presence
rm -f "$G/photo_fail"
pass
lw_expect_eq "$(sent)" $((s0 + 1)) "a failed upload is answered as text once and not repeated"
lw_expect_eq "$(last_text)" "$CAL_EN" "the caption as text after a failed upload"
no_leftovers

# --- Polish (R91): every text, the buttons, the pop-up; the pictures are made all the same
pb_setup pl
pb_fixture
pb_ask /presence
photo_ok "$PB_M" '🏠 8 nocy w listopadzie, 8 pobytów
Ciemny: ktoś był · jasny: krótka wizyta · biały: pusto · paski: brak danych
<pre>23 lis – 24 lis  1 noc  1 telefon
20 lis – 21 lis  1 noc  1 telefon
17 lis – 18 lis  1 noc  1 telefon
14 lis – 15 lis  1 noc  2 telefony
11 lis – 12 lis  1 noc  1 telefon</pre>
+3 pobyty więcej (CSV)
Krótkie wizyty: 7 lis, 10 lis, 13 lis, +1 więcej.
Brak danych: 16 lis, 19 lis 03–07, 22 lis 22 – 23 lis 07, +2 więcej.
Jeden dzień: /presence 25.11'
lw_expect_eq "$(markup_of "$PB_M")" '{"inline_keyboard":[[{"text":"‹ październik","callback_data":"pr:m:2026-10"},{"text":"Godziny","callback_data":"pr:h"},{"text":"CSV","callback_data":"pr:csv"}]]}' \
    "Polish buttons"
lw_expect_eq "$(ppm_dim)" "684 493" "Polish calendar"
tg_tap "$TG_CHAT" "$PB_M" pr:m:2026-09
pass
lw_expect_eq "$(answer_text "$(answers)")" "Brak danych za wrzesień." "the Polish pop-up"
tg_tap "$TG_CHAT" "$PB_M" pr:m:2026-10
pass
case $(last_text) in '🏠 Brak pobytów w październiku'*) ;; *) lw_fail "Polish month without stays: $(last_text)" ;; esac
tg_tap "$TG_CHAT" "$PB_M" pr:h
pass
photo_ok "$(sent)" '🏠 27 paź – 25 lis, godzina po godzinie
Szary: nikogo · niebieski: ktoś jest, ciemniejszy = dłuższa aktywność (urządzenia domowe, np. TV, też się liczą) · paski: brak danych
Pusto od wczoraj 09:55.
Brak danych: 16 lis, 19 lis 03–07, 22 lis 22 – 23 lis 07, +2 więcej.'
lw_expect_eq "$(ppm_dim)" "684 731" "Polish Hours"
pb_ask '/presence 12.11'
photo_ok "$PB_M" '🏠 cz 12 lis · pobyt 11 lis – 12 lis
Na noc został 1 telefon.
Szary: nie ma · niebieski: jest, ciemniejszy = dłuższa aktywność · paski: brak danych
1 Całe mieszkanie · 2 iPhone-13 · 3 TV-living-room'
pb_ask '/presence 14.11'
photo_ok "$PB_M" '🏠 sb 14 lis · pobyt 14 lis – 15 lis
Szary: nie ma · niebieski: jest, ciemniejszy = dłuższa aktywność · paski: brak danych
1 Całe mieszkanie · 2 iPhone-13 (…00:01) · 3 iPhone-13 (…00:02) · 4 TV-living-room'
pb_ask '/presence 12.11.x'
lw_expect_eq "$(last_text)" '🏠 Podaj dzień jako /presence 7.11 lub /presence 7.11.2026.' "Polish hint"
pb_ask '/presence 30.11'
lw_expect_eq "$(last_text)" '🏠 Brak danych za 30 lis 2025.' "Polish no data for a day"
echo ok >/dev/null
rm -f "$T/qr/pic/last.ppm"

# --- a letter the font lacks (R86f): the labels of the picture are English, the caption stays in the
# chat's language; a made-up dictionary with a Cyrillic weekday
pb_setup
pb_fixture
pb_ask /presence
cp "$T/qr/pic/last.ppm" "$T/en.ppm"
{
    while IFS= read -r l; do
        case $l in
            time.wdays*) printf 'time.wdays\tПн Вт Ср Чт Пт Сб Нд\n' ;;
            lang.name*) printf 'lang.name\tXX\n' ;;
            *) printf '%s\n' "$l" ;;
        esac
    done </usr/share/lw/lang/en.txt
} >/usr/share/lw/lang/xx.txt
uci set lw_state.settings.lang=xx
uci commit lw_state
pb_ask /presence
photo_ok "$PB_M" "$CAL_EN"
cmp "$T/qr/pic/last.ppm" "$T/en.ppm" || lw_fail "the picture of a dictionary with a letter the font lacks is not the English one"
rm -f /usr/share/lw/lang/xx.txt
no_leftovers
echo ok

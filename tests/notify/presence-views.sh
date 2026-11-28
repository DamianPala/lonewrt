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

CAL_EN='🏠 8 nights in November, across 8 stays:
<b>23–24 Nov</b>
1 night, 1 device
<b>20–21 Nov</b>
1 night, 1 device
<b>17–18 Nov</b>
1 night, 1 device
<b>14–15 Nov</b>
1 night, 2 devices
<b>11–12 Nov</b>
1 night, 1 device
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
lw_expect_eq "$(markup_of 1)" '{"inline_keyboard":[[{"text":"‹ October","callback_data":"pr:m:2026-10"},{"text":"Hours","callback_data":"pr:h"},{"text":"CSV","callback_data":"pr:csv"}],[{"text":"Year","callback_data":"pr:y"}]]}' \
    "buttons of the current month: older month, Hours, CSV, and Year on a row of its own (R86i)"
sent_is_picture 1 1
no_leftovers
lw_expect_eq "$(cat "$T/syslog" | grep -c .)" 0 "syslog after a photo"
# the keyboard button and a command with a different case and the bot's name answer the same
pb_ask '🏠 Presence'
photo_ok "$PB_M" "$CAL_EN"
expect_all_html

# --- the picture: a colour P3 of 684 x 563 pixels (R86f); colours of the day states (R82): the cell
# of day d is at column (d + 5) % 7 and row (d + 5) / 7 for a month that starts on a Sunday, below the
# title (26 pixels) and the weekdays (25)
lw_expect_eq "$(ppm_dim)" "684 563" "the calendar's size"
lw_expect_eq "$(sed -n 1p "$T/qr/pic/last.ppm")" P3 "PNM kind"
lw_expect_eq "$(sed -n 3p "$T/qr/pic/last.ppm")" 255 "PNM maxval"
cell() { # cell DAY: the colour near the top left corner of the day's cell
    _i=$(($1 + 5))
    ppm_px $((8 + (_i % 7) * 96 + 4)) $((59 + (_i / 7) * 76 + 4))
}
lw_expect_eq "$(cell 2)" "31 95 153" "stay (2 Nov): #1f5f99"
lw_expect_eq "$(cell 7)" "158 197 232" "short visit (7 Nov): #9ec5e8"
lw_expect_eq "$(cell 19)" "232 236 240" "empty (19 Nov): #e8ecf0"
# D325: no data and a day to come are holes, the background inside a 1 pixel #cad2da frame
cell0() { # cell0 DAY: the colour of the day's top left corner pixel
    _i=$(($1 + 5))
    ppm_px $((8 + (_i % 7) * 96)) $((59 + (_i / 7) * 76))
}
lw_expect_eq "$(cell 1)" "255 255 255" "no data (1 Nov): a hole, the background"
lw_expect_eq "$(cell0 1)" "202 210 218" "no data (1 Nov): its frame is #cad2da"
lw_expect_eq "$(cell 28)" "255 255 255" "a future day (28 Nov): a hole too"
lw_expect_eq "$(cell0 28)" "202 210 218" "a future day (28 Nov): its frame is #cad2da"
# the text is anti-aliased DejaVu (D313): the title (month and year) has the text colour, white and grey
# levels between them; the number of a stay is white on the stay blue with grey levels of its own; the
# legend under the rule has a swatch for each state, the hole of no data included
ppm_has 12 8 200 28 "23 33 43" || lw_fail "no title in the calendar"
[ "$(ppm_box 12 8 200 28 | wc -l)" -ge 6 ] || lw_fail "the title has no grey levels: $(ppm_box 12 8 200 28 | wc -l) colours"
# 2 Nov (a stay) is the first cell of the second row: its corner is at (8, 59 + 76), its number 8 and 5
# pixels in
ppm_has 16 $((59 + 76 + 5)) 48 $((59 + 76 + 30)) "255 255 255" || lw_fail "the number of a stay is not white"
[ "$(ppm_box 16 $((59 + 76 + 5)) 48 $((59 + 76 + 30)) | wc -l)" -ge 5 ] || lw_fail "the number of a stay has no grey levels"
ly=$((563 - 4 - 26))
ppm_has 12 "$ly" 29 $((ly + 17)) "31 95 153" || lw_fail "no swatch of a stay in the legend"
ppm_has 12 "$ly" 600 $((ly + 17)) "158 197 232" || lw_fail "no swatch of a short visit in the legend"
ppm_has 12 "$ly" 600 $((ly + 17)) "202 210 218" || lw_fail "no hole (no data) in the legend"
ppm_has 12 "$ly" 600 $((ly + 17)) "51 65 78" || lw_fail "no legend text"

# --- the previous month by a button: a new photo, the old message stays as it was (R86b)
e=$(edits)
tg_tap "$TG_CHAT" 1 pr:m:2026-10
pass
photo_ok "$(sent)" '🏠 No stays in October
One day: /presence 31.10'
lw_expect_eq "$(markup_of "$(sent)")" '{"inline_keyboard":[[{"text":"November ›","callback_data":"pr:m:2026-11"},{"text":"Hours","callback_data":"pr:h"},{"text":"CSV","callback_data":"pr:csv"}],[{"text":"Year","callback_data":"pr:y"}]]}' \
    "buttons of a past month: no older month, the newer one"
lw_expect_eq "$(edits)" "$e" "the old message is not edited"
lw_expect_eq "$(shown 1)" "$CAL_EN" "the old caption"
lw_expect_eq "$(ppm_dim)" "684 487" "October's size (five weeks)"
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
Empty since yesterday 09:55.
No data: 16 Nov, 19 Nov 03–07, 22 Nov 22 – 23 Nov 07, +2 more.'
lw_expect_eq "$(markup_of "$(sent)")" "" "Hours has no buttons"
lw_expect_eq "$(ppm_dim)" "684 797" "Hours: a title, 30 rows of 24 hours and a legend in one row"
# the title (the date range) is drawn, and the legend has the grey of nobody and the five blues of the ramp
ppm_has 12 8 200 28 "23 33 43" || lw_fail "no title in the Hours picture"
ly=$((797 - 4 - 26))
for c in "241 243 245" "207 225 242" "158 202 225" "107 174 214" "33 113 181" "8 48 107" "202 210 218"; do
    ppm_has 12 "$ly" 683 $((ly + 17)) "$c" || lw_fail "no swatch of colour $c in the Hours legend"
done
no_leftovers
# someone here now: a stay that goes on (the phone's second evening joins it: 9 nights, 8 stays)
PB_EXTRA="on $GA 29 20:00 30 14:00"
pb_setup
pb_fixture
pb_ask /presence
case $(last_text) in *'<b>since 23 Nov, ongoing</b>
2 nights, 1 device'*) ;; *) lw_fail "an ongoing stay is not listed as ongoing: $(last_text)" ;; esac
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
1 Whole flat · 2 iPhone-13 (…00:01) · 3 iPhone-13 (…00:02) · 4 TV-living-room'
lw_expect_eq "$(ppm_dim)" "706 243" "a day with 4 rows"
ppm_has 12 8 200 28 "23 33 43" || lw_fail "no title (the date) in the day picture"
lw_expect_eq "$(markup_of "$PB_M")" "" "a day has no buttons"
pb_ask '/presence 12.11'
photo_ok "$PB_M" '🏠 Thu 12 Nov · stay 11 Nov – 12 Nov
1 device overnight.
1 Whole flat · 2 iPhone-13 · 3 TV-living-room'
pb_ask '/presence 07.11.2026'
photo_ok "$PB_M" '🏠 Sat 7 Nov · short visit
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
lw_expect_eq "$(ppm_dim)" "706 311" "1 flat row and 5 devices"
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
# R83i: the failure files get one mtime whatever the timing of the builds, so only the recorder's id can
# tell one failed build from the next
same_mtime() { touch -d '2030-01-01 00:00:00' /tmp/lw-presence/cache.failed /tmp/lw-presence/cache.failid; }
same_mtime
pb_ask /presence
lw_expect_eq "$(last_text)" '🏠 Presence data cannot be read.' "the answer after a failed build"
case $(cat "$T/syslog") in *'lw-notify: presence data not shown: the class table could not be built'*) ;; *) lw_fail "no syslog line: $(cat "$T/syslog")" ;; esac
# R83i: one syslog line per failed build, not one per answer, and not again after the service restarts
# (its scratch files are gone, the recorder's failure state is not)
logged() { grep -c 'lw-notify: presence data not shown' "$T/syslog"; }
# failed_build SETTING ID: a real failed build with the id ID (a class change starts one, detached)
failed_build() {
    lw-presence class "$TV" "$1"
    _w=0
    while [ "$(cat /tmp/lw-presence/cache.failid 2>/dev/null)" != "$2" ] && [ "$_w" -lt 20 ]; do sleep 1; _w=$((_w + 1)); done
    lw_expect_eq "$(cat /tmp/lw-presence/cache.failid)" "$2" "the id of the failed build"
    # published: `ready` says the build for this setting failed (2), then both files get the same mtime
    _w=0
    while [ "$(lw-presence ready >/dev/null 2>&1; echo $?)" != 2 ] && [ "$_w" -lt 20 ]; do sleep 1; _w=$((_w + 1)); done
    lw_expect_eq "$(lw-presence ready >/dev/null 2>&1; echo $?)" 2 "the new failure is published"
    same_mtime
}
pb_ask /presence
pb_ask /presence
lw_expect_eq "$(logged)" 1 "three answers after one failed build: one line"
rm -rf /tmp/lw-notify
passes 2   # the first passes only find the update offset again
pb_ask /presence
lw_expect_eq "$(last_text)" '🏠 Presence data cannot be read.' "the answer after a restart of the service"
lw_expect_eq "$(logged)" 1 "a restart of the service: the same failure is not logged again"
# a second failed build, in the same second as the first, is a new failure
failed_build guest 2
pb_ask /presence
pb_ask /presence
lw_expect_eq "$(logged)" 2 "a second failed build: one more line"
# fail, recover, fail: one more line
cp /fw/src/files/usr/share/lw/presence/pass1.awk /usr/share/lw/presence/pass1.awk
lw-presence class "$TV" home
pb_ready
pb_ask /presence
lw_expect_eq "$(logged)" 2 "after a recovery nothing is logged"
printf 'BEGIN { exit 1 }\n' >/usr/share/lw/presence/pass1.awk
failed_build guest 3
pb_ask /presence
pb_ask /presence
lw_expect_eq "$(logged)" 3 "fail, recover, fail: logged again"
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
photo_ok "$PB_M" '🏠 8 nocy w listopadzie, 8 pobytów:
<b>23–24 lis</b>
1 noc, 1 urządzenie
<b>20–21 lis</b>
1 noc, 1 urządzenie
<b>17–18 lis</b>
1 noc, 1 urządzenie
<b>14–15 lis</b>
1 noc, 2 urządzenia
<b>11–12 lis</b>
1 noc, 1 urządzenie
+3 pobyty więcej (CSV)

Krótkie wizyty: 7 lis, 10 lis, 13 lis, +1 więcej.
Brak danych: 16 lis, 19 lis 03–07, 22 lis 22 – 23 lis 07, +2 więcej.
Jeden dzień: /presence 25.11'
lw_expect_eq "$(markup_of "$PB_M")" '{"inline_keyboard":[[{"text":"‹ październik","callback_data":"pr:m:2026-10"},{"text":"Godziny","callback_data":"pr:h"},{"text":"CSV","callback_data":"pr:csv"}],[{"text":"Rok","callback_data":"pr:y"}]]}' \
    "Polish buttons"
lw_expect_eq "$(ppm_dim)" "684 563" "Polish calendar"
tg_tap "$TG_CHAT" "$PB_M" pr:m:2026-09
pass
lw_expect_eq "$(answer_text "$(answers)")" "Brak danych za wrzesień." "the Polish pop-up"
tg_tap "$TG_CHAT" "$PB_M" pr:m:2026-10
pass
case $(last_text) in '🏠 Brak pobytów w październiku'*) ;; *) lw_fail "Polish month without stays: $(last_text)" ;; esac
tg_tap "$TG_CHAT" "$PB_M" pr:h
pass
photo_ok "$(sent)" '🏠 27 paź – 25 lis, godzina po godzinie
Pusto od wczoraj 09:55.
Brak danych: 16 lis, 19 lis 03–07, 22 lis 22 – 23 lis 07, +2 więcej.'
lw_expect_eq "$(ppm_dim)" "684 823" "Polish Hours: the legend wraps to a second row"
pb_ask '/presence 12.11'
photo_ok "$PB_M" '🏠 cz 12 lis · pobyt 11 lis – 12 lis
1 urządzenie przez noc.
1 Całe mieszkanie · 2 iPhone-13 · 3 TV-living-room'
pb_ask '/presence 14.11'
photo_ok "$PB_M" '🏠 sb 14 lis · pobyt 14 lis – 15 lis
1 Całe mieszkanie · 2 iPhone-13 (…00:01) · 3 iPhone-13 (…00:02) · 4 TV-living-room'
lw_expect_eq "$(ppm_dim)" "706 269" "Polish day: the legend wraps to a second row"
pb_ask '/presence 12.11.x'
lw_expect_eq "$(last_text)" '🏠 Podaj dzień jako /presence 7.11 lub /presence 7.11.2026.' "Polish hint"
pb_ask '/presence 30.11'
lw_expect_eq "$(last_text)" '🏠 Brak danych za 30 lis 2025.' "Polish no data for a day"
echo ok >/dev/null
rm -f "$T/qr/pic/last.ppm"

# --- a letter the atlas lacks (R86f): the picture is drawn with English labels and the caption stays in the
# chat's language. A made-up dictionary "xx" (English, with its own captions XXC, XXH and XXD) has, in turn,
# one text that a picture draws end with a letter the atlas lacks; the atlas of this test is the real one
# without that letter, a two-byte letter of the Polish words which the English words do not use. Every view
# that draws the text is asked (the calendar, Hours, one day) and its picture must be the English one.
pb_setup
pb_fixture
# the letter is picked against the English words (every value of the English dictionary, not its
# comments), so the English pictures stay drawable whatever else the dictionaries hold
lost=$(awk -F'\t' 'FNR == NR { if ($1 !~ /^#/) txt = txt $2 "\n"; next }
    $1 == "R16" { r[$2] = 1 } $1 == "B17" { b[$2] = 1 }
    END { for (c in b) if ((c in r) && length(c) == 2 && !index(txt, c)) { print c; exit } }' \
    /usr/share/lw/lang/en.txt /usr/share/lw/presence/glyphs.txt)
[ -n "$lost" ] || lw_fail "no two-byte letter of the atlas that the English words leave out"
grep -v "^[A-Z0-9]*$(printf '\t')$lost$(printf '\t')" /usr/share/lw/presence/glyphs.txt >/tmp/glyphs.fixture
cp /tmp/glyphs.fixture /usr/share/lw/presence/glyphs.txt
ask_kind() { # ask_kind KIND: the view's answer; its message number in M
    case $1 in
        cal) pb_ask /presence; M=$PB_M ;;
        year) pb_ask /presence; tg_tap "$TG_CHAT" "$PB_M" pr:y; pass; M=$(sent) ;;
        hours) pb_ask /presence; tg_tap "$TG_CHAT" "$PB_M" pr:h; pass; M=$(sent) ;;
        day) pb_ask '/presence 14.11'; M=$PB_M ;;
    esac
}
for kind in cal year hours day; do
    ask_kind "$kind"
    lw_expect_eq "$(cat "$G/sent/$M.photoname")" presence.jpg "the English $kind picture"
    cp "$T/qr/pic/last.ppm" "$T/en-$kind.ppm"
done
tab=$(printf '\t')
mkxx() { # mkxx KEY TEXT: xx is English with its own captions and the text of KEY replaced
    awk -F'\t' -v OFS='\t' -v k="$1" -v t="$2" '
        $1 == "lang.name" { print $1, "XX"; next }
        $1 == "pres.head.some" { print $1, "XXC {1} in {2}, across {3}"; next }
        $1 == "pres.hours.head" { print $1, "XXH {1} – {2}"; next }
        $1 == "pres.day.head" { print $1, "XXD {1} · {2}"; next }
        $1 == k { print $1, t; next }
        { print }' /usr/share/lw/lang/en.txt >/usr/share/lw/lang/xx.txt
    uci set lw_state.settings.lang=xx
    uci commit lw_state
}
for variant in time.wdays:cal,year,hours,day time.months:cal,year,hours,day time.monthfull:cal,year,hours,day \
    pres.lg.stay:cal,year pres.lg.nobody:hours pres.lg.notin:day pres.lg.some:hours,day pres.lg.nodata:cal,year,hours,day; do
    key=${variant%%:*}
    # the English text with its last word replaced by the letter the atlas lacks
    text=$(awk -F'\t' -v k="$key" -v l="$lost" '$1 == k { n = split($2, w, " "); w[n] = l; o = w[1]; for (i = 2; i <= n; i++) o = o " " w[i]; print o; exit }' \
        /usr/share/lw/lang/en.txt)
    mkxx "$key" "$text"
    for kind in $(echo "${variant#*:}" | tr , ' '); do
        ask_kind "$kind"
        lw_expect_eq "$(cat "$G/sent/$M.photoname")" presence.jpg "a photo of the $kind view with $lost in $key"
        cmp "$T/qr/pic/last.ppm" "$T/en-$kind.ppm" || lw_fail "$kind view, letter missing in $key: the picture is not the English one"
        case $kind in cal | year) pre=XXC ;; hours) pre=XXH ;; day) pre=XXD ;; esac
        case $(sent_text "$M") in "$pre "*) ;; *) lw_fail "$kind view, letter missing in $key: the caption is not in the chat's language: $(sent_text "$M")" ;; esac
    done
done
# D327: the theme survives the fallback. In dark, a language that cannot be drawn gets the English labels in
# the dark theme: the picture is the one the English dictionary draws in dark, which is not the light one
uci set lw_state.settings.theme=dark
uci set lw_state.settings.lang=en
uci commit lw_state
ask_kind hours
cp "$T/qr/pic/last.ppm" "$T/en-hours-dark.ppm"
! cmp -s "$T/en-hours-dark.ppm" "$T/en-hours.ppm" || lw_fail "the dark English Hours picture is the light one"
text=$(awk -F'\t' -v l="$lost" '$1 == "pres.lg.some" { n = split($2, w, " "); w[n] = l; o = w[1]; for (i = 2; i <= n; i++) o = o " " w[i]; print o; exit }' \
    /usr/share/lw/lang/en.txt)
mkxx pres.lg.some "$text"
ask_kind hours
cmp "$T/qr/pic/last.ppm" "$T/en-hours-dark.ppm" || lw_fail "dark Hours, letter missing: the picture is not the English dark one"
uci set lw_state.settings.theme=light
uci commit lw_state
# the letter is in the atlas, the text is on a line of its own: a "\n" of the dictionary is a line break
# after the lookup, which would split the record of the picture; the language is then one that cannot be
# drawn, and the English labels are used
mkxx pres.lg.some 'a\\nb'
for kind in hours day; do
    ask_kind "$kind"
    lw_expect_eq "$(cat "$G/sent/$M.photoname")" presence.jpg "a photo of the $kind view with a line break in a label"
    cmp "$T/qr/pic/last.ppm" "$T/en-$kind.ppm" || lw_fail "$kind view, line break in a label: the picture is not the English one"
    case $(sent_text "$M") in "XX"*) ;; *) lw_fail "$kind view, line break in a label: the caption is not in the chat's language" ;; esac
done
# the English labels are broken too: no picture, the caption goes as text, one line in the log (R86f)
awk -F'\t' -v OFS='\t' '$1 == "pres.lg.some" { $2 = "a\\nb" } { print }' /fw/src/files/usr/share/lw/lang/en.txt >/usr/share/lw/lang/en.txt
uci set lw_state.settings.lang=en
uci commit lw_state
ask_kind hours
[ ! -f "$G/sent/$M.photo" ] || lw_fail "a photo was sent with labels of two lines"
lw_expect_eq "$(mode_of "$M")" HTML "the caption of the Hours view goes as a text"
lw_expect_eq "$(grep -c 'lw-notify: presence photo not sent: no picture could be made, sent as text' "$T/syslog")" 1 "the log line"
cp /fw/src/files/usr/share/lw/lang/en.txt /usr/share/lw/lang/en.txt
rm -f /usr/share/lw/lang/xx.txt
no_leftovers
echo ok

# R86i (SPEC): the Year button under the month photo opens a picture of the last 12 months (a row per
# month, a column per day) with a caption in the month caption's style and the buttons This month, Hours and
# CSV: one `lw-presence query multi` call; the button, the tap and the gate; the picture decoded (size, the
# day colours, today's frame, the days a month does not have, a leap February); the caption and its limit
# in every shipped dictionary on made-up worst cases; a year with no data; the Polish texts. The real
# lw-presence runs on a made-up history (tests/notify/presence.inc). The English fallback of the picture
# is in presence-views.sh with the other pictures.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/presence.inc
. /fw/tests/notify/presence.inc

CAP_EN='🏠 8 nights in the last 12 months, across 8 stays:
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
photo_ok() { # photo_ok N CAPTION: message N is the JPEG with this caption, HTML
    lw_expect_eq "$(cat "$G/sent/$1.photoname")" presence.jpg "file name of message $1"
    lw_expect_eq "$(cat "$G/sent/$1.phototype")" image/jpeg "photo type of message $1"
    lw_expect_eq "$(sent_text "$1")" "$2" "caption of message $1"
    lw_expect_eq "$(mode_of "$1")" HTML "parse mode of message $1"
}

# every call of the recorder is logged: the year is one `query multi` read (R86)
cat >/tmp/pr-wrap <<'EOF'
#!/bin/sh
echo "$*" >>/tmp/pr-calls
exec /usr/sbin/lw-presence "$@"
EOF
chmod +x /tmp/pr-wrap
export LW_NOTIFY_PRESENCE=/tmp/pr-wrap
queries() { grep -c '^query ' /tmp/pr-calls || :; }

# --- the button and the tap
pb_setup
pb_fixture
pb_ask /presence
lw_expect_eq "$(button_data "$PB_M" 4)" pr:y "the 4th button of the month photo"
lw_expect_eq "$(markup_of "$PB_M")" '{"inline_keyboard":[[{"text":"‹ October","callback_data":"pr:m:2026-10"},{"text":"Hours","callback_data":"pr:h"},{"text":"CSV","callback_data":"pr:csv"}],[{"text":"Year","callback_data":"pr:y"}]]}' \
    "Year on a row of its own under the month's buttons"
lw_expect_eq "$(printf '%s' pr:y | wc -c | tr -d ' ')" 4 "the callback data"
: >/tmp/pr-calls
n=$(pic_n)
a=$(answers)
e=$(edits)
tg_tap "$TG_CHAT" "$PB_M" pr:y
pass
YM=$(sent)
lw_expect_eq "$YM" $((PB_M + 1)) "one new message, the month photo stays"
photo_ok "$YM" "$CAP_EN"
lw_expect_eq "$(answers)" $((a + 1)) "the tap is answered once"
lw_expect_eq "$(edits)" "$e" "the old message is not edited"
lw_expect_eq "$(pic_n)" $((n + 1)) "one picture"
lw_expect_eq "$(queries)" 1 "one query of the recorder for the year"
lw_expect_eq "$(grep '^query ' /tmp/pr-calls)" "query multi calendar:2025-12:12 stays:366 gaps" "the one call"
cmp "$G/sent/$YM.photo" "$T/qr/pic/$(pic_n).jpg" || lw_fail "the photo sent is not the year picture cjpeg wrote"
lw_expect_eq "$(markup_of "$YM")" '{"inline_keyboard":[[{"text":"This month","callback_data":"pr:m:now"},{"text":"Hours","callback_data":"pr:h"},{"text":"CSV","callback_data":"pr:csv"}]]}' \
    "buttons under the year: this month, Hours, CSV"
no_leftovers
expect_all_html
lw_expect_eq "$(grep -c . "$T/syslog")" 0 "syslog after the year"

# --- the picture: 688 x 368 pixels, a title, 31 columns, 12 rows. Row 0 is December 2025, row 11 November
# 2026; the squares are 18 pixels in a 20 pixel step from x = 60, the rows 22 apart from y = 56 (R86i)
lw_expect_eq "$(ppm_dim)" "688 368" "the year picture's size"
lw_expect_eq "$(sed -n 1p "$T/qr/pic/last.ppm")" P3 "PNM kind"
sq() { # sq MONTH_ROW DAY DX DY: the colour DX, DY pixels into the day's square
    ppm_px $((60 + ($2 - 1) * 20 + $3)) $((56 + $1 * 22 + $4))
}
lw_expect_eq "$(sq 11 2 5 5)" "31 95 153" "2 Nov is a stay: #1f5f99"
lw_expect_eq "$(sq 11 7 5 5)" "158 197 232" "7 Nov is a short visit: #9ec5e8"
# D325: an empty day is filled, a day with no data and a day to come are holes (the background with a
# 1 pixel #cad2da frame), no stripes
lw_expect_eq "$(sq 11 19 5 5)" "232 236 240" "19 Nov is empty: #e8ecf0"
lw_expect_eq "$(sq 11 19 0 0)" "232 236 240" "an empty day has no frame of its own"
lw_expect_eq "$(sq 11 1 5 5)" "255 255 255" "1 Nov (no data) is a hole: the background"
lw_expect_eq "$(sq 11 1 0 0)" "202 210 218" "and its frame is #cad2da"
lw_expect_eq "$(sq 11 28 5 5)" "255 255 255" "28 Nov is in the future: a hole, the background"
lw_expect_eq "$(sq 11 28 0 0)" "202 210 218" "and its frame is #cad2da"
lw_expect_eq "$(sq 11 25 0 0)" "23 33 43" "today, 25 Nov, is framed dark"
lw_expect_eq "$(sq 11 25 5 5)" "232 236 240" "inside the frame of today (an empty day)"
lw_expect_eq "$(sq 11 31 0 0)" "255 255 255" "31 Nov is no square"
lw_expect_eq "$(sq 0 1 0 0)" "202 210 218" "1 Dec 2025, before the first sample, is a hole"
lw_expect_eq "$(sq 2 29 0 0)" "255 255 255" "29 Feb 2026 is no square"
lw_expect_eq "$(sq 2 28 0 0)" "202 210 218" "28 Feb has its square (a hole)"
# the text is the atlas's: a title in the text colour with grey levels, month names at the left of the
# rows, the day numbers above the columns and the legend of the calendar under the grid
ppm_has 12 8 250 28 "23 33 43" || lw_fail "no title in the year picture"
[ "$(ppm_box 12 8 250 28 | wc -l)" -ge 6 ] || lw_fail "the title has no grey levels"
ppm_has 10 $((56 + 11 * 22)) 56 $((56 + 11 * 22 + 17)) "51 65 78" || lw_fail "no month name at the left of the November row"
ppm_has 60 34 680 55 "91 107 122" || lw_fail "no day numbers above the columns"
ly=$((368 - 4 - 26))
ppm_has 12 "$ly" 29 $((ly + 17)) "31 95 153" || lw_fail "no swatch of a stay in the legend"
ppm_has 12 "$ly" 680 $((ly + 17)) "158 197 232" || lw_fail "no swatch of a short visit in the legend"
ppm_has 12 "$ly" 680 $((ly + 17)) "202 210 218" || lw_fail "no hole (no data) in the legend"
ppm_has 12 "$ly" 680 $((ly + 17)) "51 65 78" || lw_fail "no legend text"

# --- the buttons under the year picture
# This month: the month photo of the month now, whatever month the tapped message showed
pb_clock '2026-11-26 09:00'
tg_tap "$TG_CHAT" "$YM" pr:m:now
pass
case $(last_text) in '🏠 8 nights in November, across 8 stays'*) ;; *) lw_fail "This month is not the month photo: $(last_text)" ;; esac
lw_expect_eq "$(ppm_dim)" "684 563" "This month: the calendar's picture"
# Hours and CSV work from the year photo as from the month's
n=$(sent)
tg_tap "$TG_CHAT" "$YM" pr:h
pass
lw_expect_eq "$(sent)" $((n + 1)) "Hours answers"
case $(last_text) in '🏠 28 Oct – 26 Nov, hour by hour'*) ;; *) lw_fail "Hours from the year: $(last_text)" ;; esac
n=$(sent)
tg_tap "$TG_CHAT" "$YM" pr:csv
pass
[ "$(sent)" -gt "$n" ] || lw_fail "CSV from the year sent nothing"
no_leftovers
# This month in the next month, before its first sample: the year message was made in November, the
# month now is December and has no data yet. The button shows December as the command does (the no-data
# calendar), not the pop-up of a dated button and not the month of the year message (R86i)
pb_clock '2026-12-02 09:00'
n=$(sent)
a=$(answers)
tg_tap "$TG_CHAT" "$YM" pr:m:now
pass
lw_expect_eq "$(sent)" $((n + 1)) "This month in an empty month sends a message"
lw_expect_eq "$(cat "$G/sent/$(sent).photoname")" presence.jpg "the no-data calendar is a photo"
lw_expect_eq "$(last_text)" '🏠 No data for December' "This month names the new month"
lw_expect_eq "$(ppm_dim)" "684 487" "December 2026's calendar (five weeks)"
lw_expect_eq "$(answers)" $((a + 1)) "one answer"
lw_expect_eq "$(answer_text "$(answers)" 2>/dev/null)" "" "no pop-up text for This month"
# a dated button of a month without data keeps its pop-up
n=$(sent)
tg_tap "$TG_CHAT" "$YM" pr:m:2026-09
pass
lw_expect_eq "$(sent)" "$n" "no message for a dated month without data"
lw_expect_eq "$(answer_text "$(answers)")" "No data for September." "the pop-up of a dated button"
no_leftovers

# --- the gate: the cache is not ready, a tap on Year gets the pop-up and nothing else (R86)
pb_setup
pb_fixture
pb_ask /presence
M1=$PB_M
export LW_PRESENCE_CACHE_FG=
rm -rf /tmp/lw-presence/cache
a=$(answers)
s0=$(sent)
n=$(pic_n)
tg_tap "$TG_CHAT" "$M1" pr:y
pass
lw_expect_eq "$(sent)" "$s0" "no message for Year while the cache is made"
lw_expect_eq "$(answer_text "$(answers)")" '🏠 The presence data are being prepared, try again in a minute.' "the pop-up"
lw_expect_eq "$(pic_n)" "$n" "no picture while the cache is made"
pb_ready
export LW_PRESENCE_CACHE_FG=1
# presence off: the same pop-up as for the other buttons, nothing sent
uci set lw_state.settings.presence=0
uci commit lw_state
tg_tap "$TG_CHAT" "$M1" pr:y
pass
lw_expect_eq "$(answer_text "$(answers)")" '🏠 Presence is off on this router. Turn it on in LuCI: Status › Presence.' "Year with presence off"
lw_expect_eq "$(sent)" "$s0" "no message for Year with presence off"
uci set lw_state.settings.presence=1
uci commit lw_state

# --- a year with no sample at all: a pop-up, no message, no picture (R86b's rule for a month)
pb_setup
pb_ask /presence
M1=$PB_M
s0=$(sent)
n=$(pic_n)
a=$(answers)
tg_tap "$TG_CHAT" "$M1" pr:y
pass
lw_expect_eq "$(sent)" "$s0" "no message for a year without data"
lw_expect_eq "$(answer_text "$(answers)")" "No data for the last 12 months." "the pop-up"
lw_expect_eq "$(answers)" $((a + 1)) "one answer"
lw_expect_eq "$(pic_n)" "$n" "no picture for a year without data"

# --- a year with samples but no stay: the month's "No stays in" heading in the year's words
pb_setup
lease_set "$(pb_colon $TV) 192.168.1.20 TV-living-room"
{
    echo "up 0 00:00 30 14:00"
    echo "on $TV 0 00:00 30 14:00"
} | pr_load
lw-presence class "$TV" home
pb_ask /presence
tg_tap "$TG_CHAT" "$PB_M" pr:y
pass
lw_expect_eq "$(last_text)" '🏠 No stays in the last 12 months
One day: /presence 25.11' "a year without a stay"
lw_expect_eq "$(cat "$G/sent/$(sent).photoname")" presence.jpg "the picture of a year without a stay"

# --- a year across a leap February (R86i): the clock is in March 2028, the 12 months are April 2027 to
# March 2028; a stay over 28 and 29 February and 1 March
d() { echo $((($(date -u -d "$1" +%s) - $(date -u -d 2026-10-26 +%s)) / 86400)); }
pb_setup
pb_clock '2028-03-15 14:00'
lease_set "$(pb_colon $TV) 192.168.1.20 TV-living-room" "$(pb_colon $GA) 192.168.1.21 iPhone-13"
{
    echo "up $(d 2028-02-10) 00:00 $(d 2028-03-15) 14:00"
    echo "on $TV $(d 2028-02-10) 00:00 $(d 2028-03-15) 14:00"
    echo "on $GA $(d 2028-02-27) 20:00 $(d 2028-03-02) 10:00"
} | pr_load
lw-presence class "$TV" home
pb_ask /presence
tg_tap "$TG_CHAT" "$PB_M" pr:y
pass
lw_expect_eq "$(grep '^query ' /tmp/pr-calls | tail -n 1)" "query multi calendar:2027-04:12 stays:366 gaps" "April 2027 is the first month"
case $(last_text) in '🏠 4 nights in the last 12 months, across 1 stay'*) ;; *) lw_fail "the leap year's heading: $(last_text)" ;; esac
case $(last_text) in *'<b>27 Feb – 2 Mar</b>'*) ;; *) lw_fail "the stay over the leap day: $(last_text)" ;; esac
lw_expect_eq "$(ppm_dim)" "688 368" "the leap year's size"
# the February row is the 11th (April is the first), March the 12th
lw_expect_eq "$(sq 10 28 5 5)" "31 95 153" "28 Feb 2028 is a stay"
lw_expect_eq "$(sq 10 29 5 5)" "31 95 153" "29 Feb 2028 is a stay"
lw_expect_eq "$(sq 10 30 0 0)" "255 255 255" "30 Feb is no square"
lw_expect_eq "$(sq 11 1 5 5)" "31 95 153" "1 Mar 2028 is a stay"
lw_expect_eq "$(sq 11 15 0 0)" "23 33 43" "today, 15 Mar 2028, is framed"
lw_expect_eq "$(sq 11 31 0 0)" "202 210 218" "31 Mar 2028 has its square, a future day (a hole)"
rm -f /tmp/pr-calls

# --- the captions of the worst cases stay within the limit in every shipped dictionary (R86i, R86a,
# D234): 5 stays of three-digit nights, 22 devices, a count of 3 digits, 3 short visits and 3 no-data
# entries of the longest form, each with its "+n more", in the longest month names
cp -a /fw/src/files/. /
NT_RUN=/tmp/lw-notify
NT_TAG=lw-notify
mkdir -p "$NT_RUN"
# shellcheck source=src/files/usr/lib/lw/common.sh
. /usr/lib/lw/common.sh
# shellcheck source=src/files/usr/lib/lw/lang.sh
. /usr/lib/lw/lang.sh
# shellcheck source=src/files/usr/lib/lw/notify.sh
. /usr/lib/lw/notify.sh
# shellcheck source=src/files/usr/lib/lw/presence.sh
. /usr/lib/lw/presence.sh
nt_wall() { date +%s; }
NT_CAPTION_MAX=$(sed -n 's/^NT_CAPTION_MAX=//p' /usr/lib/lw/devices.sh)
NT_CB=
{
    echo '## calendar 2025-12 12'
    for m in 2025-12 2026-01 2026-02 2026-03 2026-04 2026-05 2026-06 2026-07 2026-08 2026-09 2026-10 2026-11; do
        printf 'M\t%s\t30\t12\t1\t-\t-\n' "$m"
        printf 'D\t%s-01\tstay\n' "$m"
    done
    echo '## stays 366'
    # the newest stay goes on, the others run across a month border: the longest ranges (D322)
    printf 'S\tstay\t2026-11-29\t\t122\t22\t0\t0\n'
    for i in 1 2 3 4 5 6 7 8 9 10 11; do
        printf 'S\tstay\t2026-%02d-28\t2026-%02d-03\t122\t22\t0\t0\n' "$i" "$((i + 1))"
    done | sort -r
    for i in 1 2 3 4 5; do printf 'S\tvisit\t2026-%02d-29\t2026-%02d-29\t0\t1\t0\t0\n' "$i" "$i"; done | sort -r
    echo '## gaps'
    for i in 1 2 3 4 5; do printf 'G\t2026-%02d-22 22\t2026-%02d-23 06\t9\n' "$i" "$i"; done
} >/tmp/fix.multi
nt_pq() { cat /tmp/fix.multi; }
nt_btn() { printf "{%s,%s}" "$1" "$2"; }
nt_pres_deliver() { CAP=$3; }
for code in $(nt_lang_codes); do
    NT_LANG=$code
    nt_pres_reset
    nt_pres_load
    nt_pres_year
    [ -n "$CAP" ] || lw_fail "$code: no caption for the year"
    # the limit counts bytes with the markup (R51), as busybox does
    n=$(printf '%s' "$CAP" | wc -c | tr -d ' ')
    [ "$n" -le "$NT_CAPTION_MAX" ] || lw_fail "$code: the year caption has $n bytes, the limit is $NT_CAPTION_MAX: $CAP"
    case $CAP in *'+7 '*) ;; *) lw_fail "$code: no '+7 more stays' in the worst case: $CAP" ;; esac
    echo "$code: the worst-case year caption has $n bytes with markup (limit $NT_CAPTION_MAX)" >&2
    CAP=
done

# a stay that began before the window and goes on (no end) is the year's: counted, listed with "now",
# its nights inside the window in the heading (the recorder gives a stay by its overlap with the last 366
# days, a blank end while it goes on)
mkfix() { # mkfix START END: one stay of 7 nights from START to END (blank: it goes on)
    echo '## calendar 2025-12 12'
    for m in 2025-12 2026-01 2026-02 2026-03 2026-04 2026-05 2026-06 2026-07 2026-08 2026-09 2026-10 2026-11; do
        n=0
        [ "$m" != 2025-12 ] || n=5
        printf 'M\t%s\t%s\t1\t1\t-\t-\n' "$m" "$n"
        printf 'D\t%s-01\tstay\n' "$m"
    done
    echo '## stays 366'
    printf 'S\tstay\t%s\t%s\t7\t1\t0\t0\n' "$1" "$2"
    echo '## gaps'
}
mkfix 2025-11-30 '' >/tmp/fix.multi
NT_LANG=en
nt_pres_reset
nt_pres_load
nt_pres_year
case $CAP in '🏠 5 nights in the last 12 months, across 1 stay:
<b>since 30 Nov, ongoing</b>
7 nights, 1 device
'*) ;; *) lw_fail "an open stay from before the window is not the year's: $CAP" ;; esac
CAP=
# a stay that ended before the window is not
mkfix 2025-11-20 2025-11-30 >/tmp/fix.multi
nt_pres_year
case $CAP in '🏠 No stays in the last 12 months'*) ;; *) lw_fail "a stay that ended before the window is counted: $CAP" ;; esac
CAP=

# --- the Polish texts (R91)
pb_setup pl
pb_fixture
pb_ask /presence
lw_expect_eq "$(markup_of "$PB_M")" '{"inline_keyboard":[[{"text":"‹ październik","callback_data":"pr:m:2026-10"},{"text":"Godziny","callback_data":"pr:h"},{"text":"CSV","callback_data":"pr:csv"}],[{"text":"Rok","callback_data":"pr:y"}]]}' \
    "the Polish month buttons"
tg_tap "$TG_CHAT" "$PB_M" pr:y
pass
photo_ok "$(sent)" '🏠 8 nocy w ostatnich 12 miesiącach, 8 pobytów:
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
lw_expect_eq "$(markup_of "$(sent)")" '{"inline_keyboard":[[{"text":"Ten miesiąc","callback_data":"pr:m:now"},{"text":"Godziny","callback_data":"pr:h"},{"text":"CSV","callback_data":"pr:csv"}]]}' \
    "the Polish buttons under the year"
lw_expect_eq "$(ppm_dim)" "688 368" "the Polish year picture's size"
ppm_has 10 $((56 + 11 * 22)) 56 $((56 + 11 * 22 + 17)) "51 65 78" || lw_fail "no Polish month name at the left of the row"
pb_setup pl
pb_ask /presence
tg_tap "$TG_CHAT" "$PB_M" pr:y
pass
lw_expect_eq "$(answer_text "$(answers)")" "Brak danych za ostatnie 12 miesięcy." "the Polish pop-up"
no_leftovers
echo ok

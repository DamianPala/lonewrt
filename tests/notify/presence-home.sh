# R90, R90a (SPEC), D258: Settings has a "Home devices" button while presence is on; a tap sends the
# list of the devices seen in the last 30 days, each a button with its name and its setting (what Auto
# decided, Home, Guest), at most 12, home devices of Auto last, and Cancel; a tap on a device moves it
# to the next setting (Auto, Home, Guest, Auto), stores it in the recorder (`lw-presence class`) and
# edits the list at once; the list stands 10 min in RAM and a button of a list that is gone, replaced
# or too old only gets a pop-up; the calls of `class` are serialised by a lock. The real lw-presence
# runs on a made-up history (tests/notify/presence.inc).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/presence.inc
. /fw/tests/notify/presence.inc

EXPIRED_EN='This button expired, tap 🏠 Home devices again.'
HEAD_EN='🏠 <b>Home devices</b>
Tap a device to change it: Auto, Home, Guest.'

# labels_of N: the labels of the buttons of message N, one per line; data_of N: their data
labels_of() { markup_of "$1" | jsonfilter -e '@.inline_keyboard[*][*].text'; }
data_of() { markup_of "$1" | jsonfilter -e '@.inline_keyboard[*][*].callback_data'; }
# shown_labels N: the buttons the chat shows now (after the edits): the last edit's markup
last_markup() {
    _lm=$(edits)
    if [ "$_lm" = 0 ]; then markup_of "$1"; else edit_markup "$_lm"; fi
}
stored() { sed -n "s/^$1 //p" /etc/lw-presence/classes 2>/dev/null | head -n 1; }
M() { echo "$1" | tr -d ':'; }

# a wrapper that counts the calls of `class` and can fail them
mkdir -p /opt/prwrap
cat >/opt/prwrap/lw-presence <<'EOF'
#!/bin/sh
if [ "$1" = class ]; then
    echo "$*" >>/tmp/class-calls
    # serialised: no second call starts while one runs
    mkdir /tmp/class-busy 2>/dev/null || { echo overlap >>/tmp/class-calls; exit 1; }
    [ ! -f /tmp/class-fail ] || { rmdir /tmp/class-busy; exit 1; }
    /usr/sbin/lw-presence "$@"
    rc=$?
    rmdir /tmp/class-busy
    exit $rc
fi
exec /usr/sbin/lw-presence "$@"
EOF
chmod +x /opt/prwrap/lw-presence
export LW_NOTIFY_PRESENCE=/opt/prwrap/lw-presence

pb_setup
pb_fixture
lw-presence class "$TV" auto
pb_ready

# --- Settings has the button, and a tap on it sends the list
tg_push "$TG_CHAT" /settings
pass
SET=$(sent)
lw_expect_eq "$(data_of "$SET" | tail -n 1)" hd:new "the last Settings button"
lw_expect_eq "$(labels_of "$SET" | tail -n 1)" "🏠 Home devices" "its label"
tg_tap "$TG_CHAT" "$SET" hd:new
pass
L=$(sent)
lw_expect_eq "$(sent_text "$L")" "$HEAD_EN" "the list's text"
lw_expect_eq "$(mode_of "$L")" HTML "the list's mode"
# the devices seen in the last 30 days, newest seen first, the home devices of Auto last, then Cancel
lw_expect_eq "$(labels_of "$L")" "iPhone-13 · Auto (guest)
iPhone-13 · Auto (guest)
Galaxy-A54 · Auto (guest)
TV-living-room · Auto (home)
Cancel" "the buttons of the list"
G1=$(M "$(pb_colon $GC)")
lw_expect_eq "$(data_of "$L" | sed -n 3p)" "hd:$G1" "the data of a device button: its MAC without colons"
lw_expect_eq "$(data_of "$L" | tail -n 1)" hd:no "the data of Cancel"
lw_expect_eq "$(answer_text "$(answers)")" "" "the tap on Home devices is answered without a pop-up"
n=$(sent)

# --- a tap on a device: Auto, Home, Guest, Auto; the list shows the stored setting at once
TVD=hd:$(M "$(pb_colon $TV)")
e=$(edits)
tg_tap "$TG_CHAT" "$L" "$TVD"
pass
lw_expect_eq "$(edits)" $((e + 1)) "the list is edited"
lw_expect_eq "$(edit_msgid "$(edits)")" "$L" "the same message"
lw_expect_eq "$(edit_text "$(edits)")" "$HEAD_EN" "the same text"
case $(edit_markup "$(edits)") in *'"TV-living-room · Home"'*) ;; *) lw_fail "the TV is not Home: $(edit_markup "$(edits)")" ;; esac
lw_expect_eq "$(stored "$TV")" home "the stored setting"
lw_expect_eq "$(sent)" "$n" "no new message"
tg_tap "$TG_CHAT" "$L" "$TVD"
pass
case $(edit_markup "$(edits)") in *'"TV-living-room · Guest"'*) ;; *) lw_fail "the TV is not Guest: $(edit_markup "$(edits)")" ;; esac
lw_expect_eq "$(stored "$TV")" guest "stored: guest"
tg_tap "$TG_CHAT" "$L" "$TVD"
pass
case $(edit_markup "$(edits)") in *'"TV-living-room · Auto (home)"'*) ;; *) lw_fail "the TV is not Auto again: $(edit_markup "$(edits)")" ;; esac
lw_expect_eq "$(stored "$TV")" "" "stored: auto (no entry)"
lw_expect_eq "$(grep -c . /tmp/class-calls)" 3 "one class call per tap"
lw_expect_eq "$(grep -c overlap /tmp/class-calls)" 0 "no two class calls at once"
# a guest phone: Auto (guest) -> Home -> Guest
GAD=hd:$(M "$(pb_colon $GC)")
tg_tap "$TG_CHAT" "$L" "$GAD"
pass
case $(edit_markup "$(edits)") in *'"Galaxy-A54 · Home"'*) ;; *) lw_fail "the phone is not Home: $(edit_markup "$(edits)")" ;; esac
# the views use the stored setting: the phone is a home device now, so no visit on 7 Nov (R79b)
pb_ready
pb_ask /presence
case $(last_text) in *'Short visits: 7 Nov'*) lw_fail "a visit of a home device is still counted: $(last_text)" ;; esac
tg_tap "$TG_CHAT" "$L" "$GAD"
pass
tg_tap "$TG_CHAT" "$L" "$GAD"
pass

# --- Cancel closes the list, and its buttons stop working
e=$(edits)
tg_tap "$TG_CHAT" "$L" hd:no
pass
lw_expect_eq "$(edit_text "$(edits)")" "🏠 Home devices: closed." "the closed list"
lw_expect_eq "$(edit_markup "$(edits)")" '{"inline_keyboard":[]}' "no buttons after Cancel"
a=$(answers)
c=$(grep -c . /tmp/class-calls)
tg_tap "$TG_CHAT" "$L" "$TVD"
pass
lw_expect_eq "$(answer_text "$(answers)")" "$EXPIRED_EN" "a button of a closed list"
lw_expect_eq "$(grep -c . /tmp/class-calls)" "$c" "nothing changed"

# --- a newer list replaces the older one: the old one is closed, its buttons expire
tg_tap "$TG_CHAT" "$SET" hd:new
pass
L2=$(sent)
tg_tap "$TG_CHAT" "$SET" hd:new
pass
L3=$(sent)
lw_expect_eq "$(edit_text "$(edits)")" "🏠 Home devices: closed." "the replaced list is closed"
lw_expect_eq "$(edit_msgid "$(edits)")" "$L2" "the older list"
c=$(grep -c . /tmp/class-calls)
tg_tap "$TG_CHAT" "$L2" "$TVD"
pass
lw_expect_eq "$(answer_text "$(answers)")" "$EXPIRED_EN" "a button of a replaced list"
lw_expect_eq "$(grep -c . /tmp/class-calls)" "$c" "nothing changed by the old list"
# a device that is not in the list
tg_tap "$TG_CHAT" "$L3" hd:aabbccddeeff
pass
lw_expect_eq "$(answer_text "$(answers)")" "$EXPIRED_EN" "a MAC that is not in the list"
tg_tap "$TG_CHAT" "$L3" 'hd:zz'
pass
lw_expect_eq "$(grep -c . /tmp/class-calls)" "$c" "a bad button changes nothing"

# --- the list stands 10 minutes
lw_uptime_add 601
c=$(grep -c . /tmp/class-calls)
tg_tap "$TG_CHAT" "$L3" "$TVD"
pass
lw_expect_eq "$(answer_text "$(answers)")" "$EXPIRED_EN" "a button of a list older than 10 min"
lw_expect_eq "$(grep -c . /tmp/class-calls)" "$c" "nothing changed after 10 min"

# --- the recorder fails: a pop-up, the list stays as it was
tg_tap "$TG_CHAT" "$SET" hd:new
pass
L4=$(sent)
: >/tmp/class-fail
e=$(edits)
tg_tap "$TG_CHAT" "$L4" "$TVD"
pass
lw_expect_eq "$(answer_text "$(answers)")" "⚠️ Could not save the setting, try again." "the pop-up when class fails"
lw_expect_eq "$(edits)" "$e" "the list is not edited"
rm -f /tmp/class-fail
# a recorder that does not answer for long: the lock is held, the call is given up (one at a time)
tg_tap "$TG_CHAT" "$L4" "$TVD"
pass
case $(edit_markup "$(edits)") in *'"TV-living-room · Home"'*) ;; *) lw_fail "the tap after a failure: $(edit_markup "$(edits)")" ;; esac

# --- R83j: a device that was Home when the list opened and is tapped back to Auto shows what Auto
# gives (a guest phone: Auto (guest)), not the class of the setting it had
pb_setup
pb_fixture
lw-presence class "$GC" home
pb_ready
tg_push "$TG_CHAT" /settings
pass
SET=$(sent)
tg_tap "$TG_CHAT" "$SET" hd:new
pass
L5=$(sent)
case $(labels_of "$L5") in *'Galaxy-A54 · Home'*) ;; *) lw_fail "setup: the phone is not Home: $(labels_of "$L5")" ;; esac
GCD=hd:$(M "$(pb_colon $GC)")
tg_tap "$TG_CHAT" "$L5" "$GCD"
pass
case $(edit_markup "$(edits)") in *'"Galaxy-A54 · Guest"'*) ;; *) lw_fail "the phone is not Guest: $(edit_markup "$(edits)")" ;; esac
tg_tap "$TG_CHAT" "$L5" "$GCD"
pass
case $(edit_markup "$(edits)") in *'"Galaxy-A54 · Auto (guest)"'*) ;; *) lw_fail "the phone is not Auto (guest): $(edit_markup "$(edits)")" ;; esac

# --- R83j: the figure Auto gives is refreshed from the table the recorder serves when a tap repaints the
# list. A factory-address device present in the first 3 days and set to Guest is a reference device, so
# the TV (set to Home) is Auto (guest) when the list opens. LuCI sets that device to Auto and the new table
# is made: the TV is Auto (home) now. Two taps (Home, Guest, Auto) with slow rebuilds must show that,
# not the figure of the table the list opened with
REFDEV=00bb00000009
pb_setup
PB_EXTRA="on $REFDEV 0 00:00 2 00:00"
pb_fixture
PB_EXTRA=
lw-presence class "$REFDEV" guest
pb_ready
tg_push "$TG_CHAT" /settings
pass
SET=$(sent)
tg_tap "$TG_CHAT" "$SET" hd:new
pass
L6=$(sent)
case $(labels_of "$L6") in *'TV-living-room · Home'*) ;; *) lw_fail "setup: the TV is not Home: $(labels_of "$L6")" ;; esac
lw-presence class "$REFDEV" auto
pb_ready
TVD6=hd:$(M "$(pb_colon $TV)")
export LW_PRESENCE_CACHE_FG=
echo 4 >"$T/pr/nice-delay"
tg_tap "$TG_CHAT" "$L6" "$TVD6"
pass
case $(edit_markup "$(edits)") in *'"TV-living-room · Guest"'*) ;; *) lw_fail "the TV is not Guest: $(edit_markup "$(edits)")" ;; esac
tg_tap "$TG_CHAT" "$L6" "$TVD6"
pass
case $(edit_markup "$(edits)") in *'"TV-living-room · Auto (home)"'*) ;; *) lw_fail "the TV is not Auto (home): $(edit_markup "$(edits)")" ;; esac
sleep 8
rm "$T/pr/nice-delay"
export LW_PRESENCE_CACHE_FG=1

# --- R83j: a class table larger than one exec string allows (about 128 KiB) still lets a tap repaint the
# list with the stored setting; the refresh of the estimates goes through a file
pb_setup
PB_EXTRA=$(awk 'BEGIN { for (i = 1; i <= 1800; i++) printf "on aaaa0000%04x 25 12:00 25 12:05\n", i }')
pb_fixture
PB_EXTRA=
pb_ready
[ "$(lw-presence query classes 30 | wc -c)" -gt 140000 ] || lw_fail "setup: the table is not larger than an exec string"
tg_push "$TG_CHAT" /settings
pass
SET=$(sent)
tg_tap "$TG_CHAT" "$SET" hd:new
pass
L7=$(sent)
TVD7=hd:$(M "$(pb_colon $TV)")
case $(labels_of "$L7") in *'TV-living-room · Home'*) ;; *) lw_fail "setup: the TV is not Home: $(labels_of "$L7")" ;; esac
tg_tap "$TG_CHAT" "$L7" "$TVD7"
pass
case $(edit_markup "$(edits)") in *'"TV-living-room · Guest"'*) ;; *) lw_fail "the TV is not Guest with a large table: $(edit_markup "$(edits)")" ;; esac
lw_expect_eq "$(stored "$TV")" guest "stored with a large table"

# --- at most 12 devices, Cancel last
pb_setup
PB_EXTRA=
i=1
while [ "$i" -le 14 ]; do
    PB_EXTRA="$PB_EXTRA
on aaaa0000$(printf '%04d' "$i") 25 12:00 25 13:00"
    i=$((i + 1))
done
pb_fixture
lw-presence class "$TV" auto
pb_ready
tg_push "$TG_CHAT" /settings
pass
SET=$(sent)
tg_tap "$TG_CHAT" "$SET" hd:new
pass
lw_expect_eq "$(data_of "$(sent)" | grep -c '^hd:[0-9a-f]\{12\}$')" 12 "12 devices"
lw_expect_eq "$(data_of "$(sent)" | tail -n 1)" hd:no "Cancel is last"
case $(labels_of "$(sent)") in *TV-living-room*) lw_fail "the home device of Auto is not last, it is in the first 12" ;; esac
PB_EXTRA=

# --- presence off and a cold cache
pb_setup
pb_fixture
tg_push "$TG_CHAT" /settings
pass
SET=$(sent)
pb_ready
tg_tap "$TG_CHAT" "$SET" hd:new
pass
L=$(sent)
uci set lw_state.settings.presence=0
uci commit lw_state
c=$(grep -c . /tmp/class-calls)
tg_tap "$TG_CHAT" "$L" "$TVD"
pass
lw_expect_eq "$(answer_text "$(answers)")" "$EXPIRED_EN" "a device button of an open list with presence off"
lw_expect_eq "$(grep -c . /tmp/class-calls)" "$c" "no class call with presence off (R84c)"
n=$(sent)
tg_tap "$TG_CHAT" "$SET" hd:new
pass
lw_expect_eq "$(answer_text "$(answers)")" "$EXPIRED_EN" "the button with presence off"
lw_expect_eq "$(sent)" "$n" "no list with presence off"
uci set lw_state.settings.presence=1
uci commit lw_state
export LW_PRESENCE_CACHE_FG=
pb_ready
rm -r -f /tmp/lw-presence/cache
tg_tap "$TG_CHAT" "$SET" hd:new
pass
lw_expect_eq "$(answer_text "$(answers)")" '🏠 The presence data are being prepared, try again in a minute.' "the cold cache"
lw_expect_eq "$(sent)" "$n" "no list while the cache is made"
export LW_PRESENCE_CACHE_FG=1

# R84e: a tap must bind to its generation before reading the list of devices.
pb_ready
tg_tap "$TG_CHAT" "$SET" hd:new
pass
L=$(sent)
mkdir "$T/pr/bin"
cat >"$T/pr/bin/awk" <<'HOOK'
#!/bin/sh
case "$*" in *'print; exit } /tmp/lw-notify/hd_list.devs')
    : >/lwtest/pr/tap-reading-list
    for i in $(seq 1 20); do
        [ ! -e /lwtest/pr/resume-tap ] || break
        sleep 1
    done
    [ -e /lwtest/pr/resume-tap ] || exit 2
    ;;
esac
exec /bin/busybox awk "$@"
HOOK
chmod +x "$T/pr/bin/awk"
edits_before_tap=$(edits)
tg_tap "$TG_CHAT" "$L" "$TVD"
PATH="$T/pr/bin:$PATH" pass &
tap=$!
for i in $(seq 1 10); do
    [ ! -e "$T/pr/tap-reading-list" ] || break
    sleep 1
done
[ -e "$T/pr/tap-reading-list" ] || lw_fail "the tap did not reach the list read"
lw-presence off
lw-presence on
: >"$T/pr/resume-tap"
wait "$tap"
[ ! -e /etc/lw-presence/classes ] || lw_fail "a tap from the old list wrote into the next generation"
lw_expect_eq "$(edits)" "$edits_before_tap" "a revoked tap does not edit the old list"

# --- no device at all
pb_setup
lw-presence class "$TV" auto 2>/dev/null || :
pb_ready
tg_push "$TG_CHAT" /settings
pass
SET=$(sent)
tg_tap "$TG_CHAT" "$SET" hd:new
pass
lw_expect_eq "$(last_text)" "🏠 No device was seen in the last 30 days." "no device"

# --- Polish
pb_setup pl
pb_fixture
lw-presence class "$TV" auto
pb_ready
tg_push "$TG_CHAT" /settings
pass
SET=$(sent)
lw_expect_eq "$(labels_of "$SET" | tail -n 1)" "🏠 Urządzenia domowe" "the Polish button"
tg_tap "$TG_CHAT" "$SET" hd:new
pass
L=$(sent)
lw_expect_eq "$(sent_text "$L")" '🏠 <b>Urządzenia domowe</b>
Dotknij urządzenia, żeby zmienić: Auto, Dom, Gość.' "the Polish list"
lw_expect_eq "$(labels_of "$L")" "iPhone-13 · Auto (gość)
iPhone-13 · Auto (gość)
Galaxy-A54 · Auto (gość)
TV-living-room · Auto (dom)
Anuluj" "the Polish buttons"
tg_tap "$TG_CHAT" "$L" "$(data_of "$L" | tail -n 2 | head -n 1)"
pass
case $(edit_markup "$(edits)") in *'"TV-living-room · Dom"'*) ;; *) lw_fail "Polish Home: $(edit_markup "$(edits)")" ;; esac
tg_tap "$TG_CHAT" "$L" "$(data_of "$L" | tail -n 2 | head -n 1)"
pass
case $(edit_markup "$(edits)") in *'"TV-living-room · Gość"'*) ;; *) lw_fail "Polish Guest: $(edit_markup "$(edits)")" ;; esac
tg_tap "$TG_CHAT" "$L" hd:no
pass
lw_expect_eq "$(edit_text "$(edits)")" "🏠 Urządzenia domowe: zamknięto." "the Polish close"
tg_tap "$TG_CHAT" "$L" hd:no
pass
lw_expect_eq "$(answer_text "$(answers)")" "Ten przycisk wygasł, dotknij ponownie 🏠 Urządzenia domowe." "the Polish pop-up"
echo ok

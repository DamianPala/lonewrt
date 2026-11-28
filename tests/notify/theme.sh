# R90, R91c, R86c, D327, D319: the theme of the presence pictures is a stored setting, light or dark, changed in
# Settings. It is there only while presence is on; a tap edits the message and sends a short confirmation
# message (as a change of language does) after the theme is stored, and none when it could not be written;
# the next month, Year, Hours and one-day pictures use it (a dark background, light text, no-data hours as
# holes, not hatching); a tap of another chat changes nothing; and the profile's BOT_THEME is only the
# default of a router that has stored none (tests/firstboot/state*.sh).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/presence.inc
. /fw/tests/notify/presence.inc
stored() { uci -q get "lw_state.settings.$1" || echo '<unset>'; }
texts_of() { markup_of "$1" | jsonfilter -e '@.inline_keyboard[*][*].text' | tr '\n' '|'; }
data_of() { markup_of "$1" | jsonfilter -e '@.inline_keyboard[*][*].callback_data' | tr '\n' '|'; }
edit_texts() { edit_markup "$1" | jsonfilter -e '@.inline_keyboard[*][*].text' | tr '\n' '|'; }
state_sum() { find /etc/config -name lw_state -exec md5sum {} +; }

pb_setup
pb_fixture
# --- nothing stored: light, the entry is in Settings (presence is on)
lw_expect_eq "$(stored theme)" '<unset>' "no stored theme"
tg_push "$TG_CHAT" /settings
pass
SET=$(sent)
case $(last_text) in *'🎨 Theme: Light'*) ;; *) lw_fail "Settings without a stored theme: $(last_text)" ;; esac
lw_expect_eq "$(texts_of "$SET")" \
    'English ✓|Polski|2G backup alert: turn off|Someone arrived: turn on|Flat empty again: turn on|Light ✓|Dark|🏠 Home devices|' \
    "buttons"
lw_expect_eq "$(data_of "$SET")" 'st:lang:en|st:lang:pl|st:2g:off|st:arr:on|st:emp:on|st:theme:light|st:theme:dark|hd:new|' \
    "button data"
expect_all_html

# a light picture: a white background
pb_ask /presence
lw_expect_eq "$(ppm_px 2 2)" "255 255 255" "the light picture's background"

# --- a tap of another chat, with a valid theme: nothing is answered, sent, edited or written
before=$(state_sum)
a=$(answers)
e=$(edits)
n=$(sent)
tg_tap "$TG_OTHER" "$SET" st:theme:dark
pass
lw_expect_eq "$(answers)" "$a" "answers to a theme tap of another chat"
lw_expect_eq "$(edits)" "$e" "edits after a theme tap of another chat"
lw_expect_eq "$(sent)" "$n" "messages after a theme tap of another chat"
lw_expect_eq "$(state_sum)" "$before" "flash after a theme tap of another chat"
lw_expect_eq "$(stored theme)" '<unset>' "theme after a tap of another chat"

# --- a tap on Dark: the message is edited, the theme is stored and a short confirmation is sent
a=$(answers)
tg_tap "$TG_CHAT" "$SET" st:theme:dark Alice
pass
lw_expect_eq "$(stored theme)" dark "stored theme"
lw_expect_eq "$(edits)" $((e + 1)) "the message is edited"
lw_expect_eq "$(answers)" $((a + 1)) "the tap is answered once"
lw_expect_eq "$(answer_text "$(answers)")" "" "the answer to the tap has no pop-up text"
lw_expect_eq "$(sent)" $((n + 1)) "one confirmation message"
lw_expect_eq "$(last_text)" '✅ Theme: Dark' "the confirmation"
lw_expect_eq "$(markup_of "$(sent)")" "" "the confirmation carries no keyboard"
case $(edit_text "$(edits)") in *'🎨 Theme: Dark'*) ;; *) lw_fail "text after the tap: $(edit_text "$(edits)")" ;; esac
lw_expect_eq "$(edit_texts "$(edits)")" \
    'English ✓|Polski|2G backup alert: turn off|Someone arrived: turn on|Flat empty again: turn on|Light|Dark ✓|🏠 Home devices|' \
    "buttons after the tap"
passes 3
lw_expect_eq "$(sent)" $((n + 1)) "no second message later"
# the same tap again: redrawn, nothing written, no second confirmation
before=$(state_sum)
tg_tap "$TG_CHAT" "$SET" st:theme:dark
pass
lw_expect_eq "$(state_sum)" "$before" "flash after a tap on the chosen theme"
lw_expect_eq "$(sent)" $((n + 1)) "messages after a tap on the chosen theme"
# a value that is none of the two is ignored
tg_tap "$TG_CHAT" "$SET" st:theme:blue
pass
lw_expect_eq "$(stored theme)" dark "an unknown theme changes nothing"
lw_expect_eq "$(sent)" $((n + 1)) "messages after an unknown theme"

# --- the pictures: month, Hours, Year and one day are dark now (the background #282828)
pb_ask /presence
lw_expect_eq "$(ppm_px 2 2)" "40 40 40" "the dark month picture's background"
lw_expect_eq "$(sed -n 3p "$T/qr/pic/last.ppm")" 255 "PNM maxval"
tg_tap "$TG_CHAT" "$PB_M" pr:h
pass
lw_expect_eq "$(ppm_px 2 2)" "40 40 40" "the dark Hours picture's background"
ppm_has 12 8 200 28 "240 240 240" || lw_fail "no title in the text colour of the dark Hours picture"
# D325: 1 Nov has no data, so its row (the 6th, 23 pixels apart from y = 59) is a row of holes: a 1 pixel
# frame #4a4a4a round the background, 22 x 22 pixels from x = 124, never hatching
lw_expect_eq "$(ppm_px 124 174)" "74 74 74" "dark no-data hour: top left corner of the frame"
lw_expect_eq "$(ppm_px 145 195)" "74 74 74" "dark no-data hour: bottom right corner of the frame"
lw_expect_eq "$(ppm_px 124 185)" "74 74 74" "dark no-data hour: left side"
lw_expect_eq "$(ppm_px 135 174)" "74 74 74" "dark no-data hour: top side"
lw_expect_eq "$(ppm_px 135 195)" "74 74 74" "dark no-data hour: bottom side"
lw_expect_eq "$(ppm_box 125 175 144 194)" "40 40 40" "dark no-data hour: the inside is the background alone"
lw_expect_eq "$(ppm_px 135 196)" "40 40 40" "the gap between two rows"
tg_tap "$TG_CHAT" "$PB_M" pr:y
pass
lw_expect_eq "$(ppm_px 2 2)" "40 40 40" "the dark Year picture's background"
tg_push "$TG_CHAT" '/presence 20.11'
pass
lw_expect_eq "$(ppm_px 2 2)" "40 40 40" "the dark day picture's background"

# --- a write that fails: no confirmation, the message shows the stored theme, nothing stays staged. The
# commit of uci is made to fail by a wrapper that comes first in the PATH
mkdir -p /tmp/ucibin
cat >/tmp/ucibin/uci <<'EOF'
#!/bin/sh
echo "$*" >>/tmp/uci-calls
case " $* " in *" commit "*) [ ! -e /tmp/uci-fail ] || exit 1 ;; esac
case " $* " in *" revert "*) [ ! -e /tmp/uci-revert-fail ] || exit 1 ;; esac
exec /sbin/uci "$@"
EOF
chmod +x /tmp/ucibin/uci
PATH=/tmp/ucibin:$PATH
export PATH
: >/tmp/uci-fail
before=$(state_sum)
n=$(sent)
e=$(edits)
a=$(answers)
tg_push "$TG_CHAT" /settings
pass
SET2=$(sent)
tg_tap "$TG_CHAT" "$SET2" st:theme:light
pass
rm -f /tmp/uci-fail
lw_expect_eq "$(stored theme)" dark "a failed write: the stored theme"
lw_expect_eq "$(state_sum)" "$before" "a failed write: flash"
lw_expect_eq "$(uci -q changes lw_state)" "" "a failed write: nothing is left staged"
lw_expect_eq "$(sent)" "$SET2" "a failed write: no confirmation (only the Settings message was sent)"
case $(edit_text "$(edits)") in *'🎨 Theme: Dark'*) ;; *) lw_fail "a failed write: the redraw shows another theme: $(edit_text "$(edits)")" ;; esac
lw_expect_eq "$(answers)" $((a + 1)) "a failed write: the tap is answered"
lw_expect_eq "$(answer_text "$(answers)")" "" "a failed write: with no success text"
grep -q 'theme not stored' "$T/syslog" || lw_fail "a failed write: no syslog entry"
# the next setting is written without the staged theme: the same tap works again
tg_tap "$TG_CHAT" "$SET2" st:theme:light
pass
lw_expect_eq "$(stored theme)" light "after the write works again"
lw_expect_eq "$(last_text)" '✅ Theme: Light' "the confirmation after the write works again"

# --- another writer has a change staged and holds the lock (D328): the bot cannot write in time, it
# reverts nothing of the other writer's, and the value it did not store never reaches a later commit
LW_STATE_LOCK=/tmp/lw-state.lock
LW_STATE_WAIT=1
export LW_STATE_LOCK LW_STATE_WAIT
rm -f /tmp/b-has-lock
(
    flock -x 4
    : >/tmp/b-has-lock
    /sbin/uci set lw_state.settings.sentinel=1
    sleep 4
    /sbin/uci commit lw_state
) 4>"$LW_STATE_LOCK" &
holder=$!
for _w in 1 2 3 4 5; do
    [ -e /tmp/b-has-lock ] && break
    sleep 1
done
[ -e /tmp/b-has-lock ] || lw_fail "the other writer did not get the lock"
tg_tap "$TG_CHAT" "$SET2" st:theme:dark
pass
lw_expect_eq "$(uci -q changes lw_state)" "lw_state.settings.sentinel='1'" \
    "a write that could not get the lock: the other writer's staged change stays"
lw_expect_eq "$(stored theme)" light "a write that could not get the lock: the stored theme"
wait "$holder"
lw_expect_eq "$(uci -q changes lw_state)" "" "after the other writer's commit nothing is staged"
lw_expect_eq "$(stored sentinel)" 1 "the other writer's change is stored"
lw_expect_eq "$(stored theme)" light "the value that was not stored never reached the commit"
unset LW_STATE_WAIT

# --- a change left staged with no writer (a raw `uci set`, a writer killed before its commit) and the lock
# free: the next write logs it and discards it first, so it is neither committed with a successful write
# nor kept by a failed one
/sbin/uci set lw_state.settings.stale=1
tg_tap "$TG_CHAT" "$SET2" st:theme:dark
pass
lw_expect_eq "$(stored theme)" dark "a write after a stale delta: its own value is stored"
lw_expect_eq "$(stored stale)" '<unset>' "a stale delta is not committed with a later write"
lw_expect_eq "$(uci -q changes lw_state)" "" "a stale delta is not kept"
grep -q 'uncommitted change of lw_state with no writer was discarded' "$T/syslog" || lw_fail "no syslog line for the discarded delta"
grep -q 'stale' "$T/syslog" && lw_fail "the syslog line carries the discarded name or value"
/sbin/uci set lw_state.settings.stale=1
: >/tmp/uci-fail
tg_tap "$TG_CHAT" "$SET2" st:theme:light
pass
rm -f /tmp/uci-fail
lw_expect_eq "$(stored theme)" dark "a failed write after a stale delta: the stored theme"
lw_expect_eq "$(uci -q changes lw_state)" "" "a failed write does not keep a stale delta"
tg_tap "$TG_CHAT" "$SET2" st:theme:light
pass
lw_expect_eq "$(stored theme)" light "the next write after the stale delta"
lw_expect_eq "$(stored stale)" '<unset>' "the stale delta never reached a commit"

# --- the stale delta cannot be discarded (the revert fails): nothing is set or committed, the tap gets
# no success text, and the log does not claim a discard (R84d). The delta stays for a later write.
/sbin/uci set lw_state.settings.stale=1
discards=$(grep -c 'with no writer was discarded' "$T/syslog")
: >/tmp/uci-revert-fail
: >/tmp/uci-calls
n=$(sent)
tg_tap "$TG_CHAT" "$SET2" st:theme:dark
pass
rm -f /tmp/uci-revert-fail
grep -qE '(^| )(set|commit) ' /tmp/uci-calls && lw_fail "a failed revert: a set or commit was attempted: $(cat /tmp/uci-calls)"
lw_expect_eq "$(stored theme)" light "a failed revert: the stored theme"
lw_expect_eq "$(sent)" "$n" "a failed revert: no success text is sent"
grep -q 'could not be discarded' "$T/syslog" || lw_fail "a failed revert: no syslog line"
grep -q 'stale' "$T/syslog" && lw_fail "the failed-revert log line carries the name or value"
lw_expect_eq "$(grep -c 'with no writer was discarded' "$T/syslog")" "$discards" "a failed revert is not logged as a discard"
/sbin/uci revert lw_state
tg_tap "$TG_CHAT" "$SET2" st:theme:dark
pass
lw_expect_eq "$(stored theme)" dark "after the revert works again the write goes through"
tg_tap "$TG_CHAT" "$SET2" st:theme:light
pass
lw_expect_eq "$(stored theme)" light "back to light"

# --- back to Light: the pictures are light again
pb_ask /presence
lw_expect_eq "$(ppm_px 2 2)" "255 255 255" "the light picture again"

# --- Polish: names, buttons and the confirmation
tg_tap "$TG_CHAT" "$SET" st:lang:pl
pass
tg_tap "$TG_CHAT" "$SET" st:theme:dark
pass
lw_expect_eq "$(last_text)" '✅ Motyw: Ciemny' "the Polish confirmation"
case $(edit_text "$(edits)") in *'🎨 Motyw: Ciemny'*) ;; *) lw_fail "Polish text: $(edit_text "$(edits)")" ;; esac
lw_expect_eq "$(edit_texts "$(edits)")" \
    'English|Polski ✓|Alert 2G: wyłącz|Ktoś przyjechał: włącz|Mieszkanie puste: włącz|Jasny|Ciemny ✓|🏠 Urządzenia domowe|' \
    "Polish buttons"

# --- presence off: no theme line or buttons, and a tap on an old message changes nothing
uci set lw_state.settings.presence=0
uci commit lw_state
tg_push "$TG_CHAT" /settings
pass
case $(last_text) in *Motyw* | *Theme*) lw_fail "the theme is in Settings while presence is off: $(last_text)" ;; esac
n=$(sent)
tg_tap "$TG_CHAT" "$SET" st:theme:light
pass
lw_expect_eq "$(stored theme)" dark "a tap while presence is off"
lw_expect_eq "$(sent)" "$n" "no confirmation while presence is off"

# --- a stored value that is neither is light
uci set lw_state.settings.theme=pink
uci set lw_state.settings.presence=1
uci commit lw_state
pb_ask /presence
lw_expect_eq "$(ppm_px 2 2)" "255 255 255" "an unknown stored theme draws the light picture"
echo ok

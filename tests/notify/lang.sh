# R90, R91 to R91e, R37e, R37h, R85, D240, D253, D254: the bot's Settings message and its language.
# English by default; a tap on Polski edits Settings in Polish and sends a short confirmation with the
# Polish keyboard, once; the choice is stored and kept over a restart, and a button reset gives the profile's
# language again; a Polish label and an old English one both run their command; Polish plurals come
# from one rule; a value with & and \ goes into a text as it is; SMS replies stay English; the
# switches of the presence alerts write the stored settings, and only when they change.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
export LW_SMSCTL_MAX=1000
notify_setup 7.50
lw_net up down
wifi_set 1
ADMIN=+48000000001
admins_set "$ADMIN"
passes 2
expect_sent 0

flash_state() {
    find /etc /root -type f -exec ls -li {} + | sort
    find /etc /root -type f -exec md5sum {} + | sort
}
# presence_set 0|1: the stored presence switch as the first start or LuCI leaves it
presence_set() {
    [ -e /etc/config/lw_state ] || (umask 077 && : >/etc/config/lw_state)
    uci -q set lw_state.settings=settings
    uci -q set lw_state.settings.presence="$1"
    uci -q commit lw_state
}
stored() { uci -q get "lw_state.settings.$1" || echo '<unset>'; }
texts_of() { markup_of "$1" | jsonfilter -e '@.inline_keyboard[*][*].text' | tr '\n' '|'; }
data_of() { markup_of "$1" | jsonfilter -e '@.inline_keyboard[*][*].callback_data' | tr '\n' '|'; }
edit_texts() { edit_markup "$1" | jsonfilter -e '@.inline_keyboard[*][*].text' | tr '\n' '|'; }
edit_data() { edit_markup "$1" | jsonfilter -e '@.inline_keyboard[*][*].callback_data' | tr '\n' '|'; }
FE=$(printf '\357\270\217')

# --- Settings in English, presence off: no presence lines or buttons, the way to turn it on instead
tg_push "$TG_CHAT" /settings
pass
lw_expect_eq "$(last_text)" '⚙️ <b>Settings</b>
🌐 Language: English
🔔 2G backup alert: on
🏠 Presence is off. Turn it on in LuCI: Status › Presence.' "Settings, presence off"
lw_expect_eq "$(texts_of 1)" 'English ✓|Polski|2G backup alert: turn off|' "buttons, presence off"
lw_expect_eq "$(data_of 1)" 'st:lang:en|st:lang:pl|st:2g:off|' "button data, presence off"
expect_all_html
# a tap on a presence button of an old message does nothing while presence is off (R84a)
tg_tap "$TG_CHAT" 1 st:arr:on
pass
lw_expect_eq "$(stored alert_arrived)" '<unset>' "alert written with presence off"

# --- presence on: the three lines and buttons; each tap edits the same message to the new state and
# writes flash only when the setting changes
presence_set 1
tg_push "$TG_CHAT" /settings
pass
SET=$(sent)
lw_expect_eq "$(last_text)" '⚙️ <b>Settings</b>
🌐 Language: English
🔔 2G backup alert: on
🏠 Someone arrived: off
🏠 Flat empty again: off
🎨 Theme: Light' "Settings, presence on"
lw_expect_eq "$(texts_of "$SET")" \
    'English ✓|Polski|2G backup alert: turn off|Someone arrived: turn on|Flat empty again: turn on|Light ✓|Dark|🏠 Home devices|' \
    "buttons, presence on"
lw_expect_eq "$(data_of "$SET")" 'st:lang:en|st:lang:pl|st:2g:off|st:arr:on|st:emp:on|st:theme:light|st:theme:dark|hd:new|' "button data"
e=$(edits)
tg_tap "$TG_CHAT" "$SET" st:arr:on Alice
pass
lw_expect_eq "$(edits)" $((e + 1)) "edits after a tap"
lw_expect_eq "$(sent)" "$SET" "messages after a tap (it edits)"
lw_expect_eq "$(stored alert_arrived)" 1 "alert_arrived after the tap"
lw_expect_eq "$(edit_text "$(edits)")" '⚙️ <b>Settings</b>
🌐 Language: English
🔔 2G backup alert: on
🏠 Someone arrived: on
🏠 Flat empty again: off
🎨 Theme: Light' "text after the tap"
lw_expect_eq "$(edit_data "$(edits)")" 'st:lang:en|st:lang:pl|st:2g:off|st:arr:off|st:emp:on|st:theme:light|st:theme:dark|hd:new|' "data after the tap"
# the same old button again: nothing is written
before=$(flash_state)
tg_tap "$TG_CHAT" "$SET" st:arr:on
pass
lw_expect_eq "$(flash_state)" "$before" "flash after a tap that changes nothing"
# the 2G switch of Settings is the one of /alerts (R37c, R37d)
tg_tap "$TG_CHAT" "$SET" st:2g:off
pass
[ -e /etc/lw-notify/no-2g ] || lw_fail "the Settings tap did not switch the 2G message off"
tg_push "$TG_CHAT" /alerts
pass
case $(last_text) in
    *'❌ 2G backup'*'✅ Someone arrived'*'⬜ Flat empty again'*) ;;
    *) lw_fail "/alerts with presence on: $(last_text)" ;;
esac
tg_tap "$TG_CHAT" "$SET" st:2g:on
tg_tap "$TG_CHAT" "$SET" st:emp:on
pass
lw_expect_eq "$(stored alert_empty)" 1 "alert_empty after the tap"
[ ! -e /etc/lw-notify/no-2g ] || lw_fail "the Settings tap did not switch the 2G message on"

# --- /presence: "alerts on|off" for both alerts (R85); the views have tests/notify/presence-*.sh
tg_push "$TG_CHAT" '/presence alerts off'
pass
lw_expect_eq "$(stored alert_arrived)$(stored alert_empty)" 00 "both alerts after off"
tg_push "$TG_CHAT" '/presence alerts on'
pass
lw_expect_eq "$(stored alert_arrived)$(stored alert_empty)" 11 "both alerts after on"
tg_push "$TG_CHAT" /presence
pass
# no history and no cache yet: the answer is the short "being prepared" text, at once (R86)
lw_expect_eq "$(last_text)" '🏠 The presence data are being prepared, try again in a minute.' \
    "/presence with presence on and a cold cache"
tg_push "$TG_CHAT" /help
pass
expect_last '/alerts lists them.'
presence_set 0
tg_push "$TG_CHAT" '🏠 Presence'
pass
lw_expect_eq "$(last_text)" '🏠 Presence is off on this router. Turn it on in LuCI: Status › Presence.' \
    "/presence with presence off"
# a tap from another chat is ignored: no answer, no change
a=$(answers)
tg_tap "$TG_OTHER" "$SET" st:lang:pl
pass
lw_expect_eq "$(answers)" "$a" "answers to a tap of another chat"
lw_expect_eq "$(stored lang)" '<unset>' "language after a tap of another chat"

# --- the language: a tap on Polski edits Settings in Polish and sends a short confirmation with the
# Polish keyboard (not the greeting, R91e); the choice is stored; no second message later (R37h)
presence_set 1
before_sent=$(sent)
tg_tap "$TG_CHAT" "$SET" st:lang:pl Alice
pass
lw_expect_eq "$(stored lang)" pl "stored language"
lw_expect_eq "$(sent)" $((before_sent + 1)) "the confirmation after the tap"
lw_expect_eq "$(edit_text "$(edits)")" '⚙️ <b>Ustawienia</b>
🌐 Język: Polski
🔔 Alert o łączu 2G: włączony
🏠 Alert „Ktoś przyjechał”: włączony
🏠 Alert „Mieszkanie znów puste”: włączony
🎨 Motyw: Jasny' "Settings in Polish"
lw_expect_eq "$(edit_texts "$(edits)")" \
    'English|Polski ✓|Alert 2G: wyłącz|Ktoś przyjechał: wyłącz|Mieszkanie puste: wyłącz|Jasny ✓|Ciemny|🏠 Urządzenia domowe|' "buttons in Polish"
GREET=$(sent)
lw_expect_eq "$(last_text)" '✅ Język: polski' "confirmation in Polish, not the greeting"
KB=$(markup_of "$GREET")
lw_expect_eq "$(printf '%s\n' "$KB" | jsonfilter -e '@.keyboard[*][*].text' | tr '\n' '|')" \
    "🟢 Stan|📶 Wi-Fi|📱 Urządzenia|🏠 Obecność|⚡ Prędkość|💶 Saldo|✉$FE SMS|⚙$FE Ustawienia|🔄 Restart|❓ Pomoc|" \
    "Polish keyboard"
lw_expect_eq "$(printf '%s\n' "$KB" | jsonfilter -e '@.keyboard[*]' | wc -l | tr -d ' ')" 3 "rows"
passes 3
lw_expect_eq "$(sent)" "$GREET" "messages after more passes (no greeting after the confirmation)"
# a tap on the language already chosen changes nothing and sends nothing
before=$(flash_state)
tg_tap "$TG_CHAT" "$SET" st:lang:pl
pass
lw_expect_eq "$(flash_state)" "$before" "flash after a tap on the chosen language"
lw_expect_eq "$(sent)" "$GREET" "messages after a tap on the chosen language"

# --- after a restart of the router it is still Polish, and nothing is greeted again
reboot_sim 90
ntp_on
passes 2
lw_expect_eq "$(sent)" "$GREET" "messages after a restart"
tg_push "$TG_CHAT" /status
pass
expect_last '🟢 <b>Internet działa</b>'
expect_last '📱 Wi-Fi: 1 urządzenie połączone'
expect_last 'Tech: brak danych'
expect_all_html

# --- every label of the Polish keyboard, and the English ones of the keyboards that were there
# before, run their command; typed commands are the same in every language (R91e)
press() { # press TEXT WANT: the text as a message; the answer holds WANT
    _n=$(sent)
    tg_push "$TG_CHAT" "$1"
    pass
    [ "$(sent)" -gt "$_n" ] || lw_fail "no answer to '$1'"
    case $(sent_text $((_n + 1))) in
        *"$2"*) ;;
        *) lw_fail "'$1' did not give '$2': $(sent_text $((_n + 1)))" ;;
    esac
}
# the cache of the presence data is made by now (the first /presence started it): the views answer
_w=0
until lw-presence ready || [ "$_w" -ge 20 ]; do sleep 1; _w=$((_w + 1)); done
press '🟢 Stan' 'Internet działa'
press '📶 Wi-Fi' 'Wi-Fi'
press '📱 Urządzenia' 'Urządzenia'
press '🏠 Obecność' 'Brak danych za'
press '💶 Saldo' 'Zapytano operatora'
press '✉ SMS' 'SMS'
press "✉$FE SMS" 'SMS'
press '⚙ Ustawienia' '<b>Ustawienia</b>'
press "⚙$FE Ustawienia" '<b>Ustawienia</b>'
press '🔄 Restart' 'ponownie'
press '❓ Pomoc' 'Co robią przyciski'
press '🟢 Status' 'Internet działa'
press '📱 Devices' 'Urządzenia'
press '🏠 Presence' 'Brak danych za'
press "⚙$FE Settings" '<b>Ustawienia</b>'
press '🔔 Alerts' 'Wiadomości automatyczne'
press '❓ Help' 'Co robią przyciski'
press '/alerts' 'Wiadomości automatyczne'
press '/help' 'Co robią przyciski'
lw_expect_eq "$(markup_of "$(sent)")" "$KB" "keyboard with /help in Polish"

# --- one rule for the plural forms: 1, 2 to 4 (not 12 to 14), the rest (R91)
for pair in 1:urządzenie:połączone 2:urządzenia:połączone 4:urządzenia:połączone \
    5:urządzeń:połączonych 12:urządzeń:połączonych 14:urządzeń:połączonych 22:urządzenia:połączone \
    25:urządzeń:połączonych 112:urządzeń:połączonych 0:urządzeń:połączonych; do
    n=${pair%%:*}
    rest=${pair#*:}
    wifi_set "$n"
    tg_push "$TG_CHAT" /status
    pass
    case $(last_text) in
        *"📱 Wi-Fi: $n ${rest%%:*} ${rest#*:}"*) ;;
        *) lw_fail "plural of $n: $(last_text)" ;;
    esac
done

# --- a value with & and \ and what looks like a placeholder goes into the text as it is, escaped for
# HTML and not read as a part of the template
sms_in 1 +38200000001 '11/07/26 10:00:00' 'R&D \\1 {2} \\n & x\\ {1}'
passes 2
case $(last_text) in
    *'R&amp;D \1 {2} \n &amp; x\ {1}'*) ;;
    *) lw_fail "SMS text with & and backslash: $(last_text)" ;;
esac
expect_all_html

# --- the SMS replies stay English ASCII with a Polish chat (R91d)
sms_cmd "$ADMIN" STATUS
reply=$(sms_body "$(sms_out)")
case $reply in
    *'Internet'* | *'internet'*) ;;
    *) lw_fail "SMS reply in a Polish chat: $reply" ;;
esac
case $reply in *Działa* | *Sygnał* | *połączon*) lw_fail "Polish in an SMS reply: $reply" ;; esac
[ -z "$(printf '%s' "$reply" | tr -d '\040-\176')" ] || lw_fail "SMS reply is not ASCII: $reply"

# --- a button reset gives the profile's language again: the stored settings and the state of the
# bot are gone; the first start writes BOT_LANG, here English
rm -f /etc/config/lw_state
rm -r -f /etc/lw-notify /tmp/lw-notify
mkdir -p /tmp/lw-notify
pass
expect_last '🤖 The router bot is ready.'
lw_expect_eq "$(markup_of "$(sent)" | jsonfilter -e '@.keyboard[0][*].text' | tr '\n' '|')" \
    "🟢 Status|📶 Wi-Fi|📱 Devices|🏠 Presence|" "English keyboard after the reset"
tg_push "$TG_CHAT" /help
pass
expect_last 'What the buttons do'
echo ok

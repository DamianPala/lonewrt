# R91e, R37h: after a change of language the chat gets the short confirmation with the new keyboard. A
# confirmation that could not be sent stays due, with the keyboard it was for, and is sent again as the
# confirmation, never as the greeting; a keyboard that changed for another reason (an upgrade) gets
# the greeting.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''
passes 2
tg_push "$TG_CHAT" /settings
pass
expect_sent 1

# the tap, with sendMessage failing (a server error: the network of the bot is not right)
echo "sendMessage 500" >"$G/refuse"
tg_tap "$TG_CHAT" 1 st:lang:pl
passes 3
expect_sent 1
lw_expect_eq "$(uci -q get lw_state.settings.lang)" pl "stored language"

# the link comes back: the confirmation, in Polish, with the Polish keyboard, and no greeting
rm -f "$G/refuse"
passes 3
expect_sent 2
lw_expect_eq "$(last_text)" '✅ Język: polski' "confirmation after the failed one"
lw_expect_eq "$(markup_of 2 | jsonfilter -e '@.keyboard[0][*].text' | tr '\n' '|')" \
    "🟢 Stan|📶 Wi-Fi|📱 Urządzenia|🏠 Obecność|" "Polish keyboard with the late confirmation"
passes 4
expect_sent 2

# the way back, with the same failure: the confirmation is due again, for the English keyboard
echo "sendMessage 500" >"$G/refuse"
tg_tap "$TG_CHAT" 1 st:lang:en
passes 2
expect_sent 2
rm -f "$G/refuse"
passes 3
expect_sent 3
lw_expect_eq "$(last_text)" '✅ Language: English' "confirmation after the way back"

# the language reversed before the first confirmation succeeds: PL (fails), then back to EN (fails),
# then the link: the English confirmation comes, though the English keyboard was the last one the chat
# got, and no greeting
echo "sendMessage 500" >"$G/refuse"
tg_tap "$TG_CHAT" 1 st:lang:pl
passes 2
tg_tap "$TG_CHAT" 1 st:lang:en
passes 2
expect_sent 3
rm -f "$G/refuse"
passes 3
expect_sent 4
lw_expect_eq "$(last_text)" '✅ Language: English' "confirmation after PL then EN while down"
passes 3
expect_sent 4

# a keyboard the image changed (the flag of another keyboard on flash, as after an upgrade) gets the
# greeting
printf 'old-keyboard\n' >/etc/lw-notify/keyboard
rm -f /tmp/lw-notify/keyboard
passes 2
expect_sent 5
expect_last '🤖 The router bot is ready.'
echo ok

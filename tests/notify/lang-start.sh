# R37h, R91c, R91e: the greeting with the keyboard comes once when the stored keyboard (its buttons or
# its language) is not the image's, and not again; the stored language that no file serves is English
# without a fuss; the words of times (today, yesterday, a date) come from the language's dictionary.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup 7.50
lw_net up down
passes 2
expect_sent 0

# the stored language is set by the first start or a tap, here by hand as a flash that keeps settings
# leaves it: the keyboard mark of the router says English, so the Polish image's keyboard is new
set_lang() {
    [ -e /etc/config/lw_state ] || (umask 077 && : >/etc/config/lw_state)
    uci -q set lw_state.settings=settings
    uci -q set lw_state.settings.lang="$1"
    uci -q commit lw_state
}
keys_of() { markup_of "$1" | jsonfilter -e '@.keyboard[0][*].text' | tr '\n' '|'; }

set_lang pl
pass
expect_sent 1
lw_expect_eq "$(keys_of 1)" "🟢 Stan|📶 Wi-Fi|📱 Urządzenia|🏠 Obecność|" "Polish keyboard after the change"
expect_last '🤖 Bot routera jest gotowy.'
passes 3
expect_sent 1
reboot_sim 90
ntp_on
passes 3
expect_sent 1

# back to English: the same, once
set_lang en
pass
expect_sent 2
lw_expect_eq "$(keys_of 2)" "🟢 Status|📶 Wi-Fi|📱 Devices|🏠 Presence|" "English keyboard after the change"
passes 3
expect_sent 2

# the RAM mark is gone after a restart and the flash mark stays: still no second greeting (R37h)
reboot_sim 90
ntp_on
passes 3
expect_sent 2

# a code nobody ships, or one that is no code: English, and no greeting because of it
set_lang xx
passes 2
expect_sent 2
set_lang '../en'
passes 2
expect_sent 2
tg_push "$TG_CHAT" /help
pass
expect_last 'What the buttons do'
set_lang en

# the words of times in Polish: today, yesterday, a date with the month's short name (R91)
set_lang pl
pass
n=$(sent)
wall_set '2026-11-07 11:20'
sms_in 1 +38200000001 '11/07/26 10:00:00' 'a'
sms_in 2 +38200000002 '11/06/26 10:00:00' 'b'
sms_in 3 +38200000003 '11/05/26 10:00:00' 'c'
passes 3
all=
i=$((n + 1))
while [ "$i" -le "$(sent)" ]; do
    all="$all
$(sent_text "$i")"
    i=$((i + 1))
done
for want in '<b>+38200000001</b> · dziś 10:00' '<b>+38200000002</b> · wczoraj 10:00' \
    '<b>+38200000003</b> · 5 lis 10:00'; do
    case $all in *"$want"*) ;; *) lw_fail "no '$want' in: $all" ;; esac
done
# the same in English
set_lang en
pass
sms_in 4 +38200000004 '11/07/26 10:00:00' 'd'
sms_in 5 +38200000005 '11/06/26 10:00:00' 'e'
sms_in 6 +38200000006 '11/05/26 10:00:00' 'f'
passes 3
all=
i=$((n + 1))
while [ "$i" -le "$(sent)" ]; do
    all="$all
$(sent_text "$i")"
    i=$((i + 1))
done
for want in '<b>+38200000004</b> · today 10:00' '<b>+38200000005</b> · yesterday 10:00' \
    '<b>+38200000006</b> · 5 Nov 10:00'; do
    case $all in *"$want"*) ;; *) lw_fail "no '$want' in: $all" ;; esac
done

# an update from 0.7.0 that kept the bot's state: its keyboard flag is empty, so the keyboard of this
# image is new to the chat and the greeting comes once, without the reset note (R37h)
n=$(sent)
: >/etc/lw-notify/keyboard
rm -f /tmp/lw-notify/keyboard
pass
expect_sent $((n + 1))
expect_last '🤖 The router bot is ready.'
passes 3
expect_sent $((n + 1))
echo ok

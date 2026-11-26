# R91b, R91e (the de.txt scenario), D238: a language that lacks a key, or gives it other placeholders
# than en.txt, shows the English text of that key and puts one ASCII entry per key into syslog for a
# service start. The made-up dictionary is a fixture of this test (a copy of en.txt with changes
# and a name), it is not in the image; the language list of Settings comes from the files.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup 7.50
lw_net up down
wifi_set 3
D=/usr/share/lw/lang
# de.txt: a German label for the status button, a changed placeholder set in st.wifi.few (a second
# value), no help.head at all, and the language's own name
awk -F'\t' -v OFS='\t' '
    $1 == "lang.name" { print $1, "Deutsch"; next }
    $1 == "kb.status" { print $1, "🟢 Zustand"; next }
    $1 == "st.wifi.few" { print $1, "📱 WLAN: {1} Geräte {2}"; next }
    $1 == "st.wifi.many" { print $1, "📱 WLAN: {1} Geräte"; next }
    $1 == "help.head" { next }
    { print }' $D/en.txt >$D/de.txt
[ ! -f /fw/src/files/usr/share/lw/lang/de.txt ] || lw_fail "the fixture is in the source tree"
printf 'config settings settings\n\toption lang de\n' | (umask 077 && cat >/etc/config/lw_state)
passes 2
# the first start with the language: the greeting and the keyboard in it
lw_expect_eq "$(sent)" 1 "greeting"
lw_expect_eq "$(markup_of 1 | jsonfilter -e '@.keyboard[0][0].text')" "🟢 Zustand" "label of de"

# Settings names the language by its file, in the order of the file names
tg_push "$TG_CHAT" /settings
pass
lw_expect_eq "$(markup_of 2 | jsonfilter -e '@.inline_keyboard[0][*].text' | tr '\n' '|')" \
    'Deutsch ✓|English|Polski|' "language buttons"

# the missing key: English text, one syslog line however often it is asked for
: >"$T/syslog"
tg_push "$TG_CHAT" /help
pass
expect_last '❓ <b>What the buttons do</b>'
tg_push "$TG_CHAT" /help
pass
lw_expect_eq "$(grep -c 'key help.head' "$T/syslog" || :)" 1 "syslog entries for help.head"
lw_expect_grep "$T/syslog" "lw-notify: dictionary de: key help.head is missing or has other placeholders"
# the pressed label of the German keyboard works
tg_push "$TG_CHAT" '🟢 Zustand'
pass
expect_last 'Wi-Fi'

# a key with other placeholders: the English text of it, one entry; the other form is German
tg_push "$TG_CHAT" /status
pass
expect_last '📱 Wi-Fi: 3 devices connected'
case $(last_text) in *WLAN*) lw_fail "a text with other placeholders was used: $(last_text)" ;; esac
tg_push "$TG_CHAT" /status
pass
lw_expect_eq "$(grep -c 'key st.wifi.few' "$T/syslog" || :)" 1 "syslog entries for st.wifi.few"
wifi_set 5
tg_push "$TG_CHAT" /status
pass
expect_last '📱 WLAN: 5 Geräte'
lw_expect_eq "$(grep -c 'key st.wifi.many' "$T/syslog" || :)" 0 "syslog entries for st.wifi.many"

# every entry is ASCII and names the key, never the text
[ -z "$(tr -d '\011\012\040-\176' <"$T/syslog")" ] || lw_fail "syslog is not ASCII: $(cat "$T/syslog")"
case $(cat "$T/syslog") in *"What the buttons"*) lw_fail "syslog holds the text of a message" ;; esac

# a new service start logs the key again (the marks are in RAM)
rm -r -f /tmp/lw-notify/langmiss
: >"$T/syslog"
tg_push "$TG_CHAT" /help
pass
lw_expect_eq "$(grep -c 'key help.head' "$T/syslog" || :)" 1 "syslog entries after a new start"
echo ok

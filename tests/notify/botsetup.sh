# R37i: after the first contact the bot sets its command list for the configured chat, in the chat's
# language, and again after a language change in Settings; when the bot has no profile photo and the
# group has none, and the bot may change the group's info, it sets both from the one JPEG of the image.
# At most two calls of the setup per pass (a photo read and its write), once per boot, and none of it sends a message to the chat.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''
echo 0 >"$G/botphoto"
echo none >"$G/chatphoto"

# calls METHOD: how often the fake Bot API saw it
calls() { grep -c "^$1\$" "$G/calls" 2>/dev/null || :; }
# setup_total: the calls of the setup so far, all methods
setup_total() {
    grep -cE '^(setMyCommands|getUserProfilePhotos|setMyProfilePhoto|getChatMember|getChat|setChatPhoto)$' \
        "$G/calls" 2>/dev/null || :
}
cmd_names() { jsonfilter -e '@[*].command' <"$G/commands/$1.json" | tr '\n' ' '; }
cmd_text() { jsonfilter -e "@[$2].description" <"$G/commands/$1.json"; }
# settle: passes until the setup is through, two calls at most in each of them (a photo read and its write)
settle() {
    _n=0
    while [ "$_n" -lt "$1" ]; do
        _before=$(setup_total)
        pass
        [ "$(($(setup_total) - _before))" -le 2 ] || lw_fail "more than two calls of the setup in one pass"
        _n=$((_n + 1))
    done
}

# the first pass only makes contact (it confirms what waits on the server), so nothing is set yet
pass
lw_expect_eq "$(calls setMyCommands)" 0 "setMyCommands before the first contact was complete"
pass
lw_expect_eq "$(calls setMyCommands)" 1 "setMyCommands after the first contact"
lw_expect_eq "$(cmd_names 1)" "status wifi devices presence speedtest balance sms settings reboot help " \
    "commands of an image without Tailscale, in the order of the keyboard"
lw_expect_eq "$(cmd_text 1 0)" "Is the internet OK" "English text of /status"
lw_expect_eq "$(cmd_text 1 9)" "What the buttons do" "English text of /help"
lw_expect_eq "$(jsonfilter -e '@.type' <"$G/commands/1.scope")" chat "scope type"
lw_expect_eq "$(jsonfilter -e '@.chat_id' <"$G/commands/1.scope")" "$TG_CHAT" "scope chat"
# the whole request: exactly the two fields, no language_code on the outside (that would limit the list
# to the users whose app speaks that language; the chat's language is the bot's own setting)
lw_expect_eq "$(tr '&' '\n' <"$G/commands/1.body" | cut -d= -f1 | tr '\n' ' ')" "commands scope " \
    "fields of the setMyCommands request"
case $(cat "$G/commands/1.scope") in *language*) lw_fail "scope has a language" ;; esac

# the photos: the bot's read and upload in one pass, then the group's rights in one, and its read and
# upload in the next; the same JPEG the image ships
lw_expect_eq "$(calls setMyProfilePhoto)" 0 "photo in the pass of the commands"
# the group: the rights pass makes no read and no write of the photo; the next idle pass makes both,
# one right after the other (no getUpdates, so no poll and no other work between the read and the write)
_n=0
until [ "$(calls getChatMember)" -ge 1 ]; do
    settle 1
    _n=$((_n + 1))
    [ "$_n" -lt 8 ] || lw_fail "the group's rights were never read"
done
lw_expect_eq "$(calls getChat)$(calls setChatPhoto)" 00 "photo calls in the rights pass"
settle 1
lw_expect_eq "$(calls getChat)$(calls setChatPhoto)" 11 "photo calls in the pass after the rights"
lw_expect_eq "$(grep -nE '^(getChat|setChatPhoto)$' "$G/calls" | cut -d: -f1 | tr '\n' ' ' |
    awk '{ print ($2 == $1 + 1) ? "adjacent" : "apart" }')" adjacent "getChat and setChatPhoto not back to back"
settle 3
lw_expect_eq "$(calls getUserProfilePhotos)" 1 "getUserProfilePhotos"
lw_expect_eq "$(calls setMyProfilePhoto)" 1 "setMyProfilePhoto"
lw_expect_eq "$(calls getChatMember)" 1 "getChatMember"
lw_expect_eq "$(calls getChat)" 1 "getChat"
lw_expect_eq "$(calls setChatPhoto)" 1 "setChatPhoto"
lw_expect_eq "$(cat "$G/setphoto/1.method")" setMyProfilePhoto "first upload"
lw_expect_eq "$(cat "$G/setphoto/2.method")" setChatPhoto "second upload"
cmp -s "$G/setphoto/1.bytes" /usr/share/lw/bot-photo.jpg || lw_fail "bot photo differs from the image's JPEG"
cmp -s "$G/setphoto/2.bytes" /usr/share/lw/bot-photo.jpg || lw_fail "group photo differs from the image's JPEG"
lw_expect_eq "$(cat "$G/setphoto/1.json")" '{"type":"static","photo":"attach://pic"}' "InputProfilePhoto"
lw_expect_eq "$(cat "$G/setphoto/2.chat")" "$TG_CHAT" "chat of the group photo"
lw_expect_eq "$(cat "$G/setphoto/1.type")" image/jpeg "content type"
lw_expect_grep "$T/syslog" "lw-notify: bot profile photo set"
lw_expect_grep "$T/syslog" "lw-notify: group photo set"
# the rights come before the group's photo is read: getChatMember is the first call of the group
grep -nE '^(getChatMember|getChat|setChatPhoto)$' "$G/calls" | cut -d: -f2 | tr '\n' ' ' >"$T/order"
lw_expect_eq "$(cat "$T/order")" "getChatMember getChat setChatPhoto " "order of the group's calls"

# once per boot: more passes change nothing, and nothing went to the chat
passes 5
lw_expect_eq "$(calls setMyCommands)" 1 "setMyCommands again without a reason"
lw_expect_eq "$(calls setMyProfilePhoto)" 1 "setMyProfilePhoto again"
lw_expect_eq "$(calls setChatPhoto)" 1 "setChatPhoto again"
expect_sent 0
# the request bodies are for root only (R34i): the stand-in records their modes
lw_expect_no_grep "$G/body-modes" '^-rw-r'

# a language change in Settings: the list again, in Polish, once
tg_push "$TG_CHAT" /settings
pass
lw_expect_eq "$(sent)" 1 "Settings message"
tg_tap "$TG_CHAT" 1 st:lang:pl
passes 3
lw_expect_eq "$(calls setMyCommands)" 2 "setMyCommands after the language change"
lw_expect_eq "$(cmd_text 2 0)" "Czy internet działa" "Polish text of /status"
lw_expect_eq "$(cmd_names 2)" "$(cmd_names 1)" "the same commands in Polish"
passes 3
lw_expect_eq "$(calls setMyCommands)" 2 "setMyCommands again in Polish"
# a tap on the language already chosen changes nothing
tg_tap "$TG_CHAT" 1 st:lang:pl
passes 2
lw_expect_eq "$(calls setMyCommands)" 2 "setMyCommands after a tap on the same language"

# the way back, in the same boot: the confirmation and the keyboard in English, and the list in English
# again (the Polish list replaced it at Telegram): EN, PL, EN is three writes
tg_tap "$TG_CHAT" 1 st:lang:en
passes 3
lw_expect_eq "$(last_text)" '✅ Language: English' "confirmation in English"
lw_expect_eq "$(markup_of "$(sent)" | jsonfilter -e '@.keyboard[0][*].text' | tr '\n' '|')" \
    "🟢 Status|📶 Wi-Fi|📱 Devices|🏠 Presence|" "English keyboard with the confirmation"
lw_expect_eq "$(calls setMyCommands)" 3 "setMyCommands after the way back"
lw_expect_eq "$(cmd_text 3 0)" "Is the internet OK" "English text after the way back"
passes 3
lw_expect_eq "$(calls setMyCommands)" 3 "setMyCommands again in English"

# a reboot forgets the markers: the list goes once more (in English, as stored) and the photos are
# looked at again, but they exist at Telegram now, so no upload comes
reboot_sim 90
ntp_on
passes 2
settle 8
lw_expect_eq "$(calls setMyCommands)" 4 "setMyCommands after a reboot"
lw_expect_eq "$(cmd_text 4 0)" "Is the internet OK" "stored language after the reboot"
lw_expect_eq "$(calls getUserProfilePhotos)" 2 "the bot's photos asked again after the reboot"
lw_expect_eq "$(calls getChat)" 2 "the group asked again after the reboot"
lw_expect_eq "$(calls setMyProfilePhoto)" 1 "setMyProfilePhoto after a reboot"
lw_expect_eq "$(calls setChatPhoto)" 1 "setChatPhoto after a reboot"

# the tailscale image's list has the /tailscale entry between /sms and /settings (R69c)
ts_on
reboot_sim 90
ntp_on
passes 3
lw_expect_eq "$(cmd_names 5)" \
    "status wifi devices presence speedtest balance sms tailscale settings reboot help " \
    "commands of a tailscale image"
echo ok

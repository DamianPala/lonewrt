# R37i: the photos are set only where there is none and Telegram allows it: never over a photo the owner
# set (the bot's or the group's), not in a private chat, not when the bot is no administrator or may
# not change the info. A group the bot may not change gets one syslog line; the rest nothing.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''

calls() { grep -c "^$1\$" "$G/calls" 2>/dev/null || :; }

# start_service: a restart of the service (RAM state gone), then passes until every stage had its turn
start_service() {
    reboot_sim 90
    ntp_on
    : >"$G/calls"
    rm -r -f "$G/setphoto"
    : >"$T/syslog"
    passes 12
}

# the bot has a photo, the group has none: only the group gets one (rights first, then the chat)
echo 1 >"$G/botphoto"
echo none >"$G/chatphoto"
start_service
lw_expect_eq "$(calls getUserProfilePhotos)" 1 "the bot's photos asked"
lw_expect_eq "$(calls setMyProfilePhoto)" 0 "a photo the owner set must stay"
lw_expect_eq "$(calls setChatPhoto)" 1 "group photo"
lw_expect_eq "$(cat "$G/setphoto/1.method")" setChatPhoto "only upload"

# the bot has none, the group has one: only the bot gets one
echo 0 >"$G/botphoto"
echo set >"$G/chatphoto"
start_service
lw_expect_eq "$(calls setMyProfilePhoto)" 1 "bot photo"
lw_expect_eq "$(calls setChatPhoto)" 0 "a group photo the owner set must stay"
lw_expect_eq "$(calls getChat)" 1 "the group's photo state read"

# a chat the bot cannot even name as a group (a positive id: a private chat): the bot's photo, and
# no call about a group at all, no log line
echo 0 >"$G/botphoto"
echo none >"$G/chatphoto"
uci -q set lonewrt.notify.chat=555000111
uci -q commit lonewrt
start_service
lw_expect_eq "$(calls setMyProfilePhoto)" 1 "bot photo in a private chat"
lw_expect_eq "$(calls getChatMember)$(calls getChat)$(calls setChatPhoto)" 000 "calls about a group for a private chat"
lw_expect_no_grep "$T/syslog" "group photo"
uci -q set lonewrt.notify.chat="$TG_CHAT"
uci -q commit lonewrt
# a chat that Telegram says is private although its id looks like a group's: nothing is set
echo private >"$G/chattype"
start_service
lw_expect_eq "$(calls getChat)" 1 "the chat read"
lw_expect_eq "$(calls setChatPhoto)" 0 "group photo for a private chat"
echo supergroup >"$G/chattype"

# a photo that appears while the rights are read: the state is read after the rights, just before
# the upload, so the owner's photo (set during the rights lookup) stays
echo 1 >"$G/botphoto"
echo none >"$G/chatphoto"
echo "getChatMember 3" >"$G/hold"
reboot_sim 90
ntp_on
: >"$G/calls"
rm -r -f "$G/setphoto"
(
    until grep -q '^getChatMember$' "$G/calls"; do sleep 1; done
    echo owner >"$G/chatphoto"
) &
watcher=$!
passes 12
wait "$watcher"
lw_expect_eq "$(calls getChatMember)" 1 "rights asked"
lw_expect_eq "$(calls setChatPhoto)" 0 "a photo that appeared during the rights lookup was replaced"
rm -f "$G/hold"

# an outage between the group's rights and its photo: nothing is carried from the rights to the photo
# step but "the bot may", the photo is read in the pass that writes it. The owner sets a photo during the
# outage (an SMS that cannot be sent keeps the loop busy), and when Telegram is back it stays
echo 1 >"$G/botphoto"
echo none >"$G/chatphoto"
reboot_sim 90
ntp_on
: >"$G/calls"
rm -r -f "$G/setphoto"
_n=0
until [ "$(calls getChatMember)" -ge 1 ]; do
    pass
    _n=$((_n + 1))
    [ "$_n" -lt 12 ] || lw_fail "the group's rights were never read"
done
echo down >"$G/net"
sms_put +48000000001 hello
passes 3
echo owner >"$G/chatphoto"
echo up >"$G/net"
passes 12
lw_expect_eq "$(calls setChatPhoto)" 0 "a photo set during the outage was replaced"
lw_expect_eq "$(calls getChat)" 1 "the group's photo read once, after the outage"

# a plain member: nothing, and one line that says what is missing
echo 1 >"$G/botphoto"
echo none >"$G/chatphoto"
echo member >"$G/member"
start_service
lw_expect_eq "$(calls getChatMember)" 1 "rights asked"
lw_expect_eq "$(calls setChatPhoto)" 0 "group photo by a member"
lw_expect_eq "$(grep -c 'lw-notify: the bot may not set a group photo' "$T/syslog")" 1 "log lines for a member"

# an administrator without can_change_info: the same
echo noinfo >"$G/member"
start_service
lw_expect_eq "$(calls setChatPhoto)" 0 "group photo by an administrator without the right"
lw_expect_eq "$(grep -c 'lw-notify: the bot may not set a group photo' "$T/syslog")" 1 "log lines without the right"
lw_expect_no_grep "$T/syslog" "$TG_TOKEN"

# the line is ASCII and has no chat id
LC_ALL=C grep -q '[^ -~]' "$T/syslog" && lw_fail "non-ASCII in syslog"
lw_expect_no_grep "$T/syslog" "$TG_CHAT"
# nothing went to the chat but the one SMS of the outage test
expect_sent 1
echo ok

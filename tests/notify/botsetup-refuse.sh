# R37i: a call of the setup that Telegram refuses (400, 403) is logged once, in ASCII with no token,
# and not tried again until the router restarts; the rest of the setup goes on where it can, and a refusal
# is no lost link (R34c): the queue and the commands work as before.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''

calls() { grep -c "^$1\$" "$G/calls" 2>/dev/null || :; }
logged() { grep -c "lw-notify: Telegram refused $1" "$T/syslog" || :; }

# start_service REFUSALS: a restart of the service with the refusals ("METHOD STATUS" lines), the bot
# without a photo and a group without one
start_service() {
    printf '%s' "$1" >"$G/refuse"
    echo 0 >"$G/botphoto"
    echo none >"$G/chatphoto"
    reboot_sim 90
    ntp_on
    : >"$G/calls"
    : >"$T/syslog"
    rm -r -f "$G/setphoto" "$G/commands"
    passes 14
}

# the command list: 400 once, then nothing more, not even after a language change; the photos go on
start_service 'setMyCommands 400
'
lw_expect_eq "$(calls setMyCommands)" 1 "setMyCommands tried after a 400"
lw_expect_eq "$(logged setMyCommands)" 1 "log lines for the refused list"
lw_expect_grep "$T/syslog" "setMyCommands (HTTP 400), not tried again until the router restarts"
lw_expect_eq "$(calls setMyProfilePhoto)" 1 "photos after a refused list"
tg_push "$TG_CHAT" /settings
pass
tg_tap "$TG_CHAT" 1 st:lang:pl
passes 4
lw_expect_eq "$(calls setMyCommands)" 1 "setMyCommands after a language change, the list was refused"
# the refusal is no lost link: no "unreachable" entry, and the chat's commands still work
lw_expect_no_grep "$T/syslog" "Telegram unreachable"
tg_push "$TG_CHAT" /help
pass
expect_last 'Co robią przyciski'

# 403 is a refusal too
start_service 'setMyCommands 403
'
lw_expect_eq "$(calls setMyCommands)" 1 "setMyCommands tried after a 403"
lw_expect_eq "$(logged setMyCommands)" 1 "log lines for the 403"
lw_expect_no_grep "$T/syslog" "Telegram unreachable"

# each call of the photo stage, refused: one line, and the stage never repeats within the start
for m in getUserProfilePhotos setMyProfilePhoto getChat getChatMember setChatPhoto; do
    start_service "$m 400
"
    lw_expect_eq "$(calls "$m")" 1 "$m tried again after a 400"
    # also after the cooldown of an interrupted sequence: a refusal ends the sequence for the boot
    lw_uptime_add 700
    passes 6
    lw_expect_eq "$(calls "$m")" 1 "$m tried again after a 400, past the cooldown"
    lw_expect_eq "$(logged "$m")" 1 "log lines for $m"
    lw_expect_eq "$(calls setMyCommands)" 1 "the list with $m refused"
done
# a refusal of the bot's photo does not stop the group's
start_service 'setMyProfilePhoto 400
'
lw_expect_eq "$(calls setChatPhoto)" 1 "group photo after a refused bot photo"

# no token in any entry; ASCII only
lw_expect_no_grep "$T/syslog" "$TG_TOKEN"
LC_ALL=C grep -q '[^ -~]' "$T/syslog" && lw_fail "non-ASCII in syslog"
echo ok

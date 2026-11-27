# R37i: a service that dies and is respawned on a healthy link (procd restarts it without limit) does
# not repeat the setup: the markers live in RAM that survives a restart of the process but not a reboot,
# are written before the call, and are named by the bot, the chat and, for the list, the language. A new
# language or a new chat is set up again, and a reboot sets everything up again.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''
export LW_NOTIFY_CLOCK=/proc/uptime LW_NOTIFY_POLL=1 LW_NOTIFY_LONGPOLL=1
echo 0 >"$G/botphoto"
echo none >"$G/chatphoto"

calls() { grep -c "^$1\$" "$G/calls" 2>/dev/null || :; }
# totals: the six methods of the setup in one string, in a fixed order
totals() {
    for m in setMyCommands getUserProfilePhotos setMyProfilePhoto getChatMember getChat setChatPhoto; do
        printf '%s ' "$(calls "$m")"
    done
}
# run_for SECONDS: the service runs that long and dies like a killed process (no cleanup)
run_for() {
    lw-notify run </dev/null >/dev/null 2>&1 &
    _svc=$!
    sleep "$1"
    kill -9 "$_svc"
    wait "$_svc" 2>/dev/null || :
}
# run_until METHOD COUNT: the service runs until that method was seen COUNT times (at most 60 s)
run_until() {
    lw-notify run </dev/null >/dev/null 2>&1 &
    _svc=$!
    _w=0
    while [ "$(calls "$1")" -lt "$2" ] && [ "$_w" -lt 60 ]; do
        sleep 1
        _w=$((_w + 1))
    done
    kill -9 "$_svc"
    wait "$_svc" 2>/dev/null || :
}
set_lang() {
    [ -e /etc/config/lw_state ] || (umask 077 && : >/etc/config/lw_state)
    uci -q set lw_state.settings=settings
    uci -q set lw_state.settings.lang="$1"
    uci -q commit lw_state
}

: >"$G/calls"
# the first run goes through the whole setup
run_until setChatPhoto 1
lw_expect_eq "$(totals)" "1 1 1 1 1 1 " "calls of the first run"

# the next three starts on the same boot: nothing again, though the photos are set (so nothing could
# be repeated by mistake) and a refusal or a half-done setup would count too
for _i in 1 2 3; do
    run_for 6
    lw_expect_eq "$(totals)" "1 1 1 1 1 1 " "calls after restart $_i on the same boot"
done

# a kill in the middle of the photo sequence (the bot's photo read is held and the process dies in
# it): rapid respawns do not read again while that sequence is in flight; once the cooldown has
# passed a later run begins it again with fresh reads and completes it
reboot_sim 90
ntp_on
echo 0 >"$G/botphoto"
echo none >"$G/chatphoto"
echo "getUserProfilePhotos 60" >"$G/hold"
: >"$G/calls"
run_until getUserProfilePhotos 1
rm -f "$G/hold"
for _i in 1 2 3; do
    run_for 6
done
lw_expect_eq "$(totals)" "1 1 0 1 1 1 " "calls after kills in the middle of the bot's sequence (the group's goes on)"
export LW_BOTSETUP_COOLDOWN=2
run_until setMyProfilePhoto 1
lw_expect_eq "$(totals)" "1 2 1 1 1 1 " "calls after the cooldown: the sequence completes with fresh reads"
for _i in 1 2; do
    run_for 6
    lw_expect_eq "$(totals)" "1 2 1 1 1 1 " "calls after a restart of the completed sequence"
done
export LW_BOTSETUP_COOLDOWN=600

# a kill in the group's rights call: the same
reboot_sim 90
ntp_on
echo 0 >"$G/botphoto"
echo none >"$G/chatphoto"
echo "getChatMember 60" >"$G/hold"
: >"$G/calls"
run_until getChatMember 1
rm -f "$G/hold"
run_for 6
lw_expect_eq "$(calls getChatMember)" 1 "rights asked again inside the cooldown"
export LW_BOTSETUP_COOLDOWN=2
run_until setChatPhoto 1
lw_expect_eq "$(calls setChatPhoto)" 1 "group photo after the cooldown"
lw_expect_eq "$(calls setMyProfilePhoto)" 1 "bot photo uploaded once"
export LW_BOTSETUP_COOLDOWN=600

# a kill in the group's photo read after an aged rights grant: the rights call takes 10 s (so the grant
# is older than the cooldown when the photo pass comes), the process dies in the held getChat. The
# in-flight time is that of the read, so an immediate restart is suppressed (the grant, 10 s old, would
# not be), and after the new cooldown the reads are fresh and the photo is set
reboot_sim 90
ntp_on
echo 1 >"$G/botphoto"
echo none >"$G/chatphoto"
export LW_NOTIFY_HTTP_LIMIT=12
printf 'getChatMember 10\ngetChat 60\n' >"$G/hold"
: >"$G/calls"
run_until getChat 1
rm -f "$G/hold"
export LW_BOTSETUP_COOLDOWN=8
run_for 4
lw_expect_eq "$(calls getChatMember)" 1 "rights asked again right after a kill in the photo read"
run_for 6
run_until setChatPhoto 1
lw_expect_eq "$(calls getChatMember)" 2 "rights read again after the new cooldown"
lw_expect_eq "$(calls getChat)" 2 "photo read again after the new cooldown"
lw_expect_eq "$(calls setChatPhoto)" 1 "group photo after the new cooldown"
export LW_BOTSETUP_COOLDOWN=600 LW_NOTIFY_HTTP_LIMIT=2

# a new language: the list again, and only the list
set_lang pl
: >"$G/calls"
run_for 8
lw_expect_eq "$(calls setMyCommands)" 1 "list for a new language"
lw_expect_eq "$(calls getUserProfilePhotos)" 0 "photos for a new language"
run_for 6
lw_expect_eq "$(calls setMyCommands)" 1 "list again in the same language"

# a new chat: the list and the group's steps again (the bot's own photo is the bot's, not the chat's,
# but its marker is named by the bot and the chat, so it is looked at once more)
uci -q set lonewrt.notify.chat=-1009876543210
uci -q commit lonewrt
: >"$G/calls"
run_for 10
lw_expect_eq "$(calls setMyCommands)" 1 "list for a new chat"
lw_expect_eq "$(calls getChatMember)" 1 "rights for a new chat"

# a reboot: everything again
reboot_sim 90
ntp_on
: >"$G/calls"
run_for 14
lw_expect_eq "$(calls setMyCommands)" 1 "list after a reboot"
lw_expect_eq "$(calls getUserProfilePhotos)" 1 "bot photo asked after a reboot"
echo ok

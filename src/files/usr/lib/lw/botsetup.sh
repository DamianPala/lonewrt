# The bot sets itself up (SPEC R37i, D318): the command list Telegram shows after "/", the bot's profile
# photo and the group's photo, so a person who made a new bot with BotFather's bare minimum gets a
# finished one. Sourced by /usr/sbin/lw-notify after notify.sh, lang.sh and settings.sh; POSIX sh for
# busybox ash; every name has the nt_bs_ prefix.
#
# At most ONE step of the setup per pass of the service loop, and only when nothing else waits: the
# list read of the modem is done, no message is queued and no presence alert is pending. A step is
# one call, except a photo, whose read and write run back to back in the same pass (so no decision
# about a photo outlives the pass it was made in: there is nothing to go stale). So a pass makes at
# most two setup calls, each limited to NT_HTTP_LIMIT + 2 s (17 s): the worst case is about 34 s,
# under the 60 s of an SMS reply (R46), and an SMS or an alert is never behind more than that (no
# worker process, D318). It starts only after the first successful contact (the offset file of
# nt_updates) and while the link is not failing.
#
# State: $NT_BS_DIR (RAM, survives a restart of the service, not a reboot), per bot and chat:
#   - cmd.<bot>.<chat> holds the language of the command list last sent (or "refused"); the list is
#     due when it differs from the chat's language, so EN, PL, EN is three writes and a restart in the
#     same language none. It is written BEFORE the call, so a service that keeps dying cannot repeat
#     the traffic.
#   - bot.<bot> and grp.<bot>.<chat>, one per photo sequence, hold the time the sequence began (in
#     flight); <name>.done says it ended: nothing to do, refused (400, 403), or the write was started
#     (written BEFORE the upload). A kill leaves only the in-flight mark, which ages out after
#     NT_BS_COOLDOWN s and lets a later run begin again with fresh reads; the write that may have
#     reached Telegram is not repeated.
#   $NT_RUN (cleared at every start): bs_grp_ok (the bot's rights were read, for the group's next
#   step; a stale "has rights" is harmless, Telegram refuses the set without them) and bs_stop after
#   a network failure.
#
# The photos are best-effort: the Bot API has no conditional set, so the window in which an owner's
# photo could be replaced is the time between the read and the write of one pass (two requests).

NT_BS_PHOTO=/usr/share/lw/bot-photo.jpg
NT_BS_DIR=${LW_BOTSETUP_DIR:-/tmp/lw-botsetup}
NT_BS_COOLDOWN=${LW_BOTSETUP_COOLDOWN:-600}

# nt_bs_add COMMAND TEXT: one entry of the JSON list in NT_BS_LIST.
nt_bs_add() {
    NT_BS_LIST="$NT_BS_LIST${NT_BS_LIST:+,}{\"command\":\"$1\",\"description\":\"$(nt_json "$2")\"}"
}

# nt_bs_list: the commands in the order of the keyboard, the texts in the chat's language (R91a). Not
# listed: /alerts (its switches are in Settings, R90) and /start (the first-contact alias of /help).
# /tailscale only in an image that has the service (R69c).
nt_bs_list() {
    NT_BS_LIST=
    nt_bs_add status "$(nt_t cmd.status)"
    nt_bs_add wifi "$(nt_t cmd.wifi)"
    nt_bs_add devices "$(nt_t cmd.devices)"
    nt_bs_add presence "$(nt_t cmd.presence)"
    nt_bs_add speedtest "$(nt_t cmd.speedtest)"
    nt_bs_add balance "$(nt_t cmd.balance)"
    nt_bs_add sms "$(nt_t cmd.sms)"
    ! nt_ts_image || nt_bs_add tailscale "$(nt_t cmd.tailscale)"
    nt_bs_add settings "$(nt_t cmd.settings)"
    nt_bs_add reboot "$(nt_t cmd.restart)"
    nt_bs_add help "$(nt_t cmd.help)"
}

# nt_bs_scope: the configured chat as the scope of the list. A scope of a chat beats the bot's default
# list in that chat, and with no language_code it serves every member whatever their app speaks,
# which is the chat's language (R91c). A chat id that is no number (@name) goes in as a string.
nt_bs_scope() {
    case $NT_CHAT in
        '' | *[!0-9-]*) printf '{"type":"chat","chat_id":"%s"}' "$(nt_json "$NT_CHAT")" ;;
        *) printf '{"type":"chat","chat_id":%s}' "$NT_CHAT" ;;
    esac
}

# nt_bs_init: the bot's id (the number before the colon of its token: no getMe call to fail or to
# count) in NT_BS_ID, and the name of this bot and chat in NT_BS_K; fails for a token of another shape.
nt_bs_init() {
    [ -z "${NT_BS_K-}" ] || return 0
    NT_BS_ID=${NT_TOKEN%%:*}
    case $NT_BS_ID in '' | *[!0-9]*) return 1 ;; esac
    NT_BS_K=$NT_BS_ID.$(printf '%s' "$NT_CHAT" | tr -c 'A-Za-z0-9' _)
}

# nt_bs_idle: nothing else waits for the loop (R37i): no list read of the modem is due, no message
# is queued and no presence alert is pending.
nt_bs_idle() {
    [ ! -e "$NT_RUN/need_recv" ] && [ "$(nt_queued)" = 0 ] || return 1
    if nt_presence_on && grep -q "${NT_TAB}pending${NT_TAB}" "$NT_PR_FLASH/events" 2>/dev/null; then
        return 1
    fi
    return 0
}

# nt_bs_fail CALL NAME: the call of the setup failed; the caller ends the step. Telegram answering
# 400 or 403 (NT_REJECT, which nt_post sets for a 403 only while NT_BS_ON is set) is a refusal: one
# syslog entry (ASCII, no token, no text), return 0, and the caller marks the sequence done for this
# boot. Any other failure (network, 5xx, 429) logs nothing the link entries of R34c do not already
# say, takes the marks of the sequence back so a later start reads again, ends the setup for this
# start (bs_stop) and returns 1.
nt_bs_fail() {
    if [ -n "$NT_REJECT" ]; then
        lw_log "$NT_TAG" "Telegram refused $1 (HTTP $NT_HTTP), not tried again until the router restarts"
        return 0
    fi
    rm -f "$NT_BS_DIR/$2" "$NT_BS_DIR/$2.done"
    : >"$NT_RUN/bs_stop"
    return 1
}

# nt_bs_flight NAME, nt_bs_done NAME: the photo sequence began (in flight, with its time) / ended.
nt_bs_flight() {
    mkdir -p "$NT_BS_DIR"
    nt_now >"$NT_BS_DIR/$1"
}
nt_bs_done() {
    mkdir -p "$NT_BS_DIR"
    : >"$NT_BS_DIR/$1.done"
}

# nt_bs_due NAME: a photo sequence may begin: it has not ended, and it is not in flight or its
# flight is older than the cooldown (a kill left it).
nt_bs_due() {
    [ ! -e "$NT_BS_DIR/$1.done" ] || return 1
    _bd=$(head -n 1 "$NT_BS_DIR/$1" 2>/dev/null) || _bd=
    [ -z "$_bd" ] || [ "$(($(nt_now) - _bd))" -ge "$NT_BS_COOLDOWN" ]
}

# nt_bs_commands: setMyCommands in the chat's language, when the list Telegram has is for another.
nt_bs_commands() {
    _bsn=cmd.$NT_BS_K
    mkdir -p "$NT_BS_DIR"
    echo "$NT_LANG" >"$NT_BS_DIR/$_bsn"
    nt_bs_list
    _bsb="commands=$(nt_urlencode "[$NT_BS_LIST]")&scope=$(nt_urlencode "$(nt_bs_scope)")"
    nt_api setMyCommands "$_bsb" && return 0
    # a refused list is not asked again, in any language
    ! nt_bs_fail setMyCommands "$_bsn" || echo refused >"$NT_BS_DIR/$_bsn"
}

# nt_bs_cmd_due: the list at Telegram is not the one for the chat's language, and was not refused.
nt_bs_cmd_due() {
    _bl=$(head -n 1 "$NT_BS_DIR/cmd.$NT_BS_K" 2>/dev/null) || _bl=
    [ "$_bl" != "$NT_LANG" ] && [ "$_bl" != refused ]
}

# nt_bs_json FIELD: one value of the last answer, empty when it is not there.
nt_bs_json() { printf '%s\n' "$NT_RESP" | jsonfilter -e "@.result.$1" 2>/dev/null; }

# nt_bs_refused CALL NAME: the call failed: a refusal ends the sequence for this boot, anything
# else is handled by nt_bs_fail (marks taken back, setup stopped).
nt_bs_refused() {
    if nt_bs_fail "$1" "$2"; then nt_bs_done "$2"; fi
}

# nt_bs_upload METHOD FIELD NAME DONE STEP: the photo the image ships to Telegram as the file FIELD
# of METHOD, shown as NAME; DONE is the syslog entry for success. The sequence is marked done BEFORE
# the call, so a kill during it does not repeat a write that may have landed. The one text field of
# the body is the chat or, when the caller set NT_UP_FIELD, that field (the InputProfilePhoto of the
# bot's own photo, which points at the file with attach://, the Bot API's way for a profile photo).
nt_bs_upload() {
    nt_bs_done "$5"
    if nt_upload "$1" "$2" "$NT_BS_PHOTO" "$3" image/jpeg '' ''; then
        lw_log "$NT_TAG" "$4"
    else
        nt_bs_fail "$1" "$5" || :
    fi
    NT_UP_FIELD=
}

# The bot's own photo: one read (getUserProfilePhotos), and in the same pass, when total_count is 0,
# the upload; any other answer leaves the photo alone, so an owner's photo is never replaced.
nt_bs_bot() {
    _bsn=bot.$NT_BS_ID
    nt_bs_flight "$_bsn"
    nt_api getUserProfilePhotos "user_id=$NT_BS_ID&limit=1" ||
        { nt_bs_refused getUserProfilePhotos "$_bsn"; return 0; }
    if [ "$(nt_bs_json total_count)" != 0 ]; then
        nt_bs_done "$_bsn"
        return 0
    fi
    NT_UP_FIELD=photo NT_UP_VALUE='{"type":"static","photo":"attach://pic"}'
    nt_bs_upload setMyProfilePhoto pic bot.jpg "bot profile photo set" "$_bsn"
}

# The group's photo, in two passes: the bot's rights (an administrator with can_change_info; a bot
# that has none is told once in syslog), then, in the next idle pass, the chat (a group or
# supergroup without a photo; Telegram allows no photo for a private chat) and at once the upload.
nt_bs_group_perm() {
    _bsn=grp.$NT_BS_K
    nt_bs_flight "$_bsn"
    nt_api getChatMember "chat_id=$(nt_urlencode "$NT_CHAT")&user_id=$NT_BS_ID" ||
        { nt_bs_refused getChatMember "$_bsn"; return 0; }
    _bsm=$(nt_bs_json status)
    if [ "$_bsm" != administrator ] || [ "$(nt_bs_json can_change_info)" != true ]; then
        lw_log "$NT_TAG" "the bot may not set a group photo" \
            "(it needs to be an administrator with the right to change group info)"
        nt_bs_done "$_bsn"
        return 0
    fi
    : >"$NT_RUN/bs_grp_ok"
}

nt_bs_group_set() {
    _bsn=grp.$NT_BS_K
    rm -f "$NT_RUN/bs_grp_ok"
    # the in-flight time is the time of this read: the pass may come long after the rights read
    # (an outage, work ahead of the setup), and a kill in here must leave a current mark
    nt_bs_flight "$_bsn"
    nt_api getChat "chat_id=$(nt_urlencode "$NT_CHAT")" ||
        { nt_bs_refused getChat "$_bsn"; return 0; }
    case $(nt_bs_json type) in group | supergroup) ;; *) nt_bs_done "$_bsn"; return 0 ;; esac
    if [ -n "$(nt_bs_json photo.small_file_id)" ]; then
        nt_bs_done "$_bsn"
        return 0
    fi
    nt_bs_upload setChatPhoto photo chat.jpg "group photo set" "$_bsn"
}

# nt_bs_group_chat: the chat can be a group (a negative id, or a name): a private chat has no photo
# to set and costs no call.
nt_bs_group_chat() {
    case $NT_CHAT in -* | @*) return 0 ;; *) return 1 ;; esac
}

# nt_bs_next: the one step that is due, as the name of its function in NT_BS_NEXT, empty when none
# is: the group's second step, then a list that is due, then the next photo sequence. Plain file
# tests only: it runs in every pass.
nt_bs_next() {
    NT_BS_NEXT=
    if [ -e "$NT_RUN/bs_grp_ok" ]; then
        NT_BS_NEXT=nt_bs_group_set
    elif nt_bs_cmd_due; then
        NT_BS_NEXT=nt_bs_commands
    elif [ ! -r "$NT_BS_PHOTO" ]; then
        :
    elif nt_bs_due "bot.$NT_BS_ID"; then
        NT_BS_NEXT=nt_bs_bot
    elif nt_bs_group_chat && nt_bs_due "grp.$NT_BS_K"; then
        NT_BS_NEXT=nt_bs_group_perm
    fi
}

# nt_bs_tick: the setup's step of this pass, when it is due and nothing else waits (R37i).
# Always returns 0: setup never makes a pass count as failed.
nt_bs_tick() {
    [ "$NT_TG" = 1 ] && [ -s "$NT_RUN/offset" ] || return 0
    [ ! -e "$NT_RUN/fail_since" ] && [ ! -e "$NT_RUN/down" ] && [ ! -e "$NT_RUN/bs_stop" ] || return 0
    nt_bs_init || return 0
    nt_bs_next
    [ -n "$NT_BS_NEXT" ] || return 0
    nt_bs_idle || return 0
    NT_BS_ON=1
    "$NT_BS_NEXT"
    NT_BS_ON=
    # the loop looks at the inbox before it polls again (nt_pass)
    NT_BS_RAN=1
    return 0
}

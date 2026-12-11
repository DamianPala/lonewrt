# Restart of the router from the chat, confirmed with a button (SPEC R45, R45a, D60): the code
# behind /reboot. Sourced by /usr/sbin/lw-notify after notify.sh. POSIX sh for busybox ash; every
# name has the nt_rb_ prefix.
#
# /reboot sends a question with two buttons and remembers it in $NT_RUN (RAM) as three lines: a
# nonce that only this question's buttons carry, the id of the message and the uptime of the ask.
# The restart happens only on a tap of "Restart" with that nonce, inside NT_RB_TTL seconds, from the
# configured chat. nt_rb_go below is the only place in the notification code that restarts the
# router (R37a); the SMS command REBOOT of smsctl.sh (R46b) calls it too.
#
# Before the restart one record goes to flash ($NT_RB: name, time, boot id, channel); the first pass
# after the boot sends "Router back" and deletes it (R45a, R46b). A restart nobody asked for has no
# record.
# shellcheck disable=SC2153  # NT_* are set by notify.sh and /usr/sbin/lw-notify

# nt_rb_get KEY: a value of the record on flash.
nt_rb_get() { sed -n "s/^$1=//p" "$NT_RB" 2>/dev/null | head -n 1; }

nt_boot_id() { head -n 1 "$NT_BOOT_ID" 2>/dev/null; }

# nt_rb_pending: the record on flash belongs to a restart that really happened (another boot).
nt_rb_pending() {
    [ -f "$NT_RB" ] && [ "$(nt_rb_get boot)" != "$(nt_boot_id)" ]
}

# nt_rb_load: the open question into NT_RB_NONCE, NT_RB_MSG, NT_RB_AT; fails when there is none.
nt_rb_load() {
    [ -f "$NT_RUN/reboot_req" ] || return 1
    {
        read -r NT_RB_NONCE
        read -r NT_RB_MSG
        read -r NT_RB_AT
    } <"$NT_RUN/reboot_req"
    case $NT_RB_AT in '' | *[!0-9]*) return 1 ;; esac
    [ -n "$NT_RB_NONCE" ]
}

# nt_rb_age: seconds since the question was asked.
nt_rb_age() { echo $(($(nt_now) - NT_RB_AT)); }

# nt_rb_close TEXT: the question is over: forget it and show TEXT in its message, without buttons.
nt_rb_close() {
    rm -f "$NT_RUN/reboot_req"
    [ -z "$NT_RB_MSG" ] || nt_edit "$NT_RB_MSG" "$1" "$NT_NOKB" || :
}

# nt_rb_expire: the open question, if any, ends as "not confirmed" (the time is up, a newer question
# replaces it, or the service started again).
nt_rb_expire() {
    ! nt_rb_load || nt_rb_close "$(nt_t rb.notconf)"
}

# nt_reboot_cmd (R45): ask, with two buttons.
nt_reboot_cmd() {
    nt_rb_expire
    _rn=$(head -c 4 /dev/urandom | hexdump -v -e '/1 "%02x"')
    _rj="{\"inline_keyboard\":[[$(nt_btn "$(nt_t rb.b.go)" "rb:$_rn:go"),"
    _rj="$_rj$(nt_btn "$(nt_t b.cancel)" "rb:$_rn:no")]]}"
    nt_send "$(nt_t rb.ask)" "$(nt_markup "$_rj")" || return 0
    printf '%s\n%s\n%s\n' "$_rn" "$NT_MSGID" "$(nt_now)" >"$NT_RUN/reboot_req"
}

# nt_rb_tick: every pass; the question that nobody answered ends after NT_RB_TTL s (R45).
nt_rb_tick() {
    nt_rb_load || return 0
    [ "$(nt_rb_age)" -lt "$NT_RB_TTL" ] || nt_rb_close "$(nt_t rb.notconf)"
}

# nt_rb_wait_cap WAIT: WAIT, or less when the open question ends sooner, so the loop does not sleep
# through its end.
nt_rb_wait_cap() {
    if nt_rb_load; then
        _rr=$((NT_RB_TTL - $(nt_rb_age)))
        [ "$_rr" -ge 1 ] || _rr=1
        [ "$1" -le "$_rr" ] || set -- "$_rr"
    fi
    echo "$1"
}

# nt_rb_name: who tapped, as one short line.
nt_rb_name() {
    _rm=$(nt_clean "$NT_CBNAME" | cut -c1-40)
    # printf, not echo: a name "-n" is text; no time marker from a first name (R39f)
    nt_defuse "${_rm:-$(nt_t w.someone)}"
    printf '%s\n' "$NT_DEF"
}

# nt_rb_record NAME [VIA]: the one write to flash before the restart (R45a). The wall time counts
# only when ntpd had synced the clock. VIA is "sms" for a restart by an SMS command (R46b), where
# NAME is the sender's number; the chat message names the channel.
nt_rb_record() {
    mkdir -p "$NT_DIR"
    _rk=0
    ! nt_clock_ok || _rk=1
    printf 'name=%s\nwall=%s\nntp=%s\nboot=%s\nup=%s\nvia=%s\n' "$1" "$(nt_wall)" "$_rk" \
        "$(nt_boot_id)" "$(lw_uptime)" "${2:-tg}" | lw_write_atomic "$NT_RB"
}

# nt_rb_go CHANNEL NAME: the restart itself, the only one in the notification code (R37a). The data counters and
# the DHCP names go to flash first (R44a, R44b).
nt_rb_go() {
    nt_data_commit
    nt_names_save force
    lw_link_restart "$@" || :
    sync
    if ! reboot; then rm -f "$LW_LINK_RESTART"; fi
}

# nt_reboot_tap (R45): a tap on a button of the question. A button of a question that is gone, was
# replaced or ran out gets the pop-up and changes nothing.
nt_reboot_tap() {
    _rt=${NT_CBDATA#rb:}
    _ra=${_rt##*:}
    _rt=${_rt%:*}
    if ! nt_rb_load || [ "$_rt" != "$NT_RB_NONCE" ] || [ "$(nt_rb_age)" -ge "$NT_RB_TTL" ]; then
        nt_answer "$NT_CB" "&show_alert=true&text=$(nt_urlencode "$(nt_t rb.expired)")"
        return 0
    fi
    _rw=$(nt_rb_name)
    case $_ra in
        go)
            rm -f "$NT_RUN/reboot_req"
            nt_answer "$NT_CB"
            nt_rb_record "$_rw"
            nt_edit "$NT_CBMSG" "$(nt_t rb.now "$(nt_h "$_rw")")" "$NT_NOKB" || :
            nt_rb_go tg "$_rw"
            ;;
        no)
            nt_answer "$NT_CB"
            nt_rb_close "$(nt_t rb.cancelled)"
            ;;
        *) nt_answer "$NT_CB" ;;
    esac
}

# nt_rb_span SECONDS: "50 s", "1 min 50 s", "5 min"; longer breaks as nt_span.
nt_rb_span() {
    if [ "$1" -ge 3600 ]; then
        nt_span "$1"
    else
        if [ "$1" -lt 60 ]; then
            nt_t span.s "$1"
        elif [ $(($1 % 60)) -ne 0 ]; then
            nt_t span.minsec "$(($1 / 60))" "$(($1 % 60))"
        else
            nt_t span.min "$(($1 / 60))"
        fi
    fi
}

# nt_rb_back_tick (R45a): the first pass with Telegram after the restart somebody asked for sends
# "Router back" once and deletes the record. It waits for ntpd, so the break can be measured; after
# NT_RB_WAIT s of uptime it goes out with an estimate and "~". The same boot id means the restart
# has not happened (yet): shutdown takes a few seconds, and a restart that failed leaves the record
# only until nt_rb_check_stale removes it.
nt_rb_back_tick() {
    nt_rb_pending || return 0
    nt_clock_ok || [ "$(lw_uptime)" -ge "$NT_RB_WAIT" ] || return 0
    _rw=$(nt_rb_get wall)
    _rd=$(($(lw_uptime) + NT_RB_GAP))
    _rl='~'
    case $_rw in '' | *[!0-9]*) _rw= ;; esac
    if [ -n "$_rw" ] && [ "$(nt_rb_get ntp)" = 1 ] && nt_clock_ok; then
        _rd=$(($(nt_wall) - _rw))
        _rl=
    fi
    [ "$_rd" -ge 0 ] || _rd=0
    _rc=0
    _rwho=$(nt_rb_get name)
    if [ "$(nt_rb_get via)" = sms ]; then
        _rwho=$(nt_t rb.by.sms "$(nt_h "$_rwho")")
    else
        _rwho=$(nt_t rb.by.tg "$(nt_h "$_rwho")")
    fi
    nt_send "$(nt_t rb.back "$_rwho" "$_rl$(nt_rb_span "$_rd")")" || _rc=$?
    case $_rc in
        0 | 2) rm -f "$NT_RB" ;;
        *) return 1 ;;
    esac
}

# nt_rb_check_stale: a record of this very boot that is old: the restart never came (R45a).
nt_rb_check_stale() {
    [ -f "$NT_RB" ] && [ "$(nt_rb_get boot)" = "$(nt_boot_id)" ] || return 0
    _ru=$(nt_rb_get up)
    case $_ru in '' | *[!0-9]*) _ru=0 ;; esac
    [ $(($(lw_uptime) - _ru)) -ge 300 ] || return 0
    rm -f "$NT_RB"
}

# nt_guard_tick (R146): the first pass with Telegram after the change guard put the settings back sends one
# message and deletes the mark, as nt_rb_back_tick does for a restart from the chat. The guard writes the
# mark before its restart with the boot id of that boot; the message waits for the next boot, so the router
# that is going down does not send it. A message Telegram did not take stays marked for the next pass; an
# `undo` by hand writes no mark. Keys: guard.undone ({1} is the minutes), guard.undone.boot, guard.failed.
nt_guard_tick() {
    [ -f "$NT_GUARD_MARK" ] || return 0
    [ "$(lw_link_get boot "$NT_GUARD_MARK")" != "$(nt_boot_id)" ] || return 0
    _gm=$(lw_link_get min "$NT_GUARD_MARK")
    case $_gm in '' | *[!0-9]*) _gm=0 ;; esac
    case $(lw_link_get kind "$NT_GUARD_MARK") in
        deadline) _gt=$(nt_t guard.undone "$_gm") ;;
        boot) _gt=$(nt_t guard.undone.boot) ;;
        failed) _gt=$(nt_t guard.failed) ;;
        *)
            rm -f "$NT_GUARD_MARK"
            return 0
            ;;
    esac
    _gc=0
    nt_send "$_gt" || _gc=$?
    case $_gc in
        0 | 2) rm -f "$NT_GUARD_MARK" ;;
        *) return 1 ;;
    esac
}

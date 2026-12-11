# R113b-c: one router-wide reading and one pending query. The latter and all SMS keys are boot-local.
# shellcheck shell=sh
# shellcheck disable=SC3043  # BusyBox ash supports local.
# shellcheck disable=SC2034  # The bot and action read these shared values.
BAL_RUN=/tmp/lw-balance
BAL_DIR=/etc/lw-balance
BAL_LAST=$BAL_DIR/lastbal
BAL_LOCK=/tmp/lw-balance.lock
BAL_COOLDOWN=120
BAL_WINDOW=600
BAL_POLL=15
# R113b: allow the last read across the normal polling interval and one skipped pass.
BAL_FINAL_GRACE=30

bal_prepare() { mkdir -p "$BAL_RUN/accepted" "$NT_RUN"; }

bal_pending() {
    BAL_SENT='' BAL_CHANNEL='' BAL_MCC='' BAL_AGE=''
    if read -r BAL_SENT BAL_CHANNEL BAL_MCC 2>/dev/null <"$BAL_RUN/pending"; then
        case $BAL_SENT in '' | *[!0-9]*) return 1 ;; esac
        BAL_AGE=$(($(nt_now) - BAL_SENT))
        [ "$BAL_AGE" -ge 0 ]
    else
        return 1
    fi
}

bal_window() {
    bal_pending && [ "$(nt_get "$BAL_RUN/final")" != "$BAL_SENT" ] || return 1
    [ "$BAL_AGE" -le "$((BAL_WINDOW + BAL_FINAL_GRACE))" ] || bal_final_retry
}

# R113b: a reader still waiting on a busy modem can finish after the initial final-read interval.
bal_final_retry() {
    local generation tried
    read -r generation tried 2>/dev/null <"$BAL_RUN/final_try" || return 1
    case $tried in '' | *[!0-9]*) return 1 ;; esac
    # R113b: a modem that stays busy ends the final read 2 min after the window.
    [ "$BAL_AGE" -le "$((BAL_WINDOW + 4 * BAL_FINAL_GRACE))" ] || return 1
    [ "$generation" = "$BAL_SENT" ] && [ "$(($(nt_now) - tried))" -le "$BAL_FINAL_GRACE" ]
}

bal_read_started() {
    BAL_READ=0 BAL_FINAL=0
    bal_window || return 0
    [ "$BAL_MCC" = "$NT_MCC" ] || return 0
    BAL_READ=1
    if [ "$BAL_AGE" -gt "$BAL_WINDOW" ]; then
        printf '%s %s\n' "$BAL_SENT" "$(nt_now)" | lw_write_atomic "$BAL_RUN/final_try"
    fi
}

# R113b: a read that completes just across the deadline is the final read.
bal_read_completed() {
    if [ "$BAL_READ" = 1 ] && [ "$(($(nt_now) - BAL_SENT))" -gt "$BAL_WINDOW" ]; then
        BAL_FINAL=1
    fi
}

bal_read_done() {
    [ "$BAL_FINAL" = 1 ] || return 0
    printf '%s\n' "$BAL_SENT" | lw_write_atomic "$BAL_RUN/final"
}

# R113b: fingerprint both snapshots and live messages alike, including a reused modem index.
bal_key() {
    printf '%s|%s|%s|%s' "$NT_IDX" "$NT_FROM" "$NT_TS" "$NT_TEXT" | md5sum | cut -c1-16
}

bal_snapshot() {
    local message
    printf '%s\n' "$1" | jsonfilter -e '@.msg[*]' |
        while IFS= read -r message; do
            nt_fields "$message"
            bal_key
        done
}

# bal_lock FD DEADLINE: take a lock at once (DEADLINE empty, LuCI, R113a) or wait for it until the
# shared deadline. The child flock shares the open file description, so the lock outlives it.
bal_lock() {
    local left
    [ -n "$2" ] || { flock -n "$1"; return; }
    left=$(($2 - $(nt_now)))
    [ "$left" -gt 0 ] && timeout "$left" flock "$1"
}

# R113c: both locks span snapshot and send. The AT lock also excludes the ordinary inbox and cleanup.
# R35/R37: the bot's queries (channel chat) wait for both locks and the send within one NT_SEND_LIMIT,
# as the send alone waited before, so a briefly busy modem does not drop the weekly query. A query
# that waited behind a click joins its window (rate_limited) when the click's SMS went out.
bal_query() (
    local deadline=''
    # R135e: a balance query waits for the end of a USSD walk of remote SIM control: it is not sent in
    # the middle of one, and a caller that cannot wait is told so (the weekly check waits, nt_weekly)
    [ ! -e "$NT_RUN/ussd/walk" ] || { echo busy; return; }
    # R134c: an sms of an admin waits for the locks as the bot does; only LuCI's click does not (R113a)
    [ "$1" = luci ] || deadline=$(($(nt_now) + NT_SEND_LIMIT))
    bal_prepare || { echo state_error; return; }
    exec 7>"$BAL_LOCK" || { echo state_error; return; }
    if ! bal_lock 7 "$deadline"; then
        bal_rate_limited || echo busy
        return
    fi
    bal_query_locked "$1" "$deadline"
)

# R113c: the atomic pending record also answers a join while another caller is reading the store.
bal_rate_limited() {
    bal_pending && [ "$BAL_AGE" -lt "$BAL_COOLDOWN" ] || return 1
    printf 'rate_limited|%s|%s\n' "$((BAL_COOLDOWN - BAL_AGE))" "$BAL_SENT"
}

bal_query_locked() {
    local channel="$1" deadline="$2" blocked
    bal_load_cached >&2
    if [ -n "$NT_MCC" ] && ! nt_preset_ok; then echo no_preset; return; fi
    bal_rate_limited && return
    blocked=$(nt_get "$BAL_RUN/sending" 0)
    if [ "$blocked" -gt "$(nt_now)" ]; then echo busy; return; fi
    exec 9>"$LW_AT_LOCK" || { echo state_error; return; }
    bal_lock 9 "$deadline" || { echo modem_busy; return; }
    [ -n "$deadline" ] || deadline=$(($(nt_now) + NT_SEND_LIMIT))
    if [ -z "$NT_MCC" ] && ! bal_identify; then return; fi
    bal_send "$channel" "$deadline"
}

# R113: an uncached SIM is identified only on a click or by the bot's existing preset reader.
bal_identify() {
    local imsi
    imsi=$(lw_at_reply timeout "$NT_AT_LIMIT" sms_tool -d "$LW_AT_PORT" at 'AT+CIMI' |
        awk '/^[0-9]+$/ && length($0) >= 6 && length($0) <= 15 { print substr($0,1,5); exit }')
    [ -n "$imsi" ] || { echo sim_unknown; return 1; }
    if ! printf '%s\n' "$imsi" | lw_write_atomic "$NT_RUN/mccmnc"; then
        echo state_error
        return 1
    fi
    nt_preset_load "$imsi" >&2
    nt_preset_ok || { echo no_preset; return 1; }
}

bal_send() {
    local channel="$1" deadline="$2" json sent limit
    json=$(bal_read_modem) || { echo read_failed; return; }
    bal_snapshot "$json" >"$BAL_RUN/snapshot.next" || { echo state_error; return; }
    # R113c: a killed sender may have handed the SMS to the modem before publishing the window.
    if ! printf '%s\n' "$(($(nt_now) + NT_SEND_LIMIT + BAL_COOLDOWN))" |
        lw_write_atomic "$BAL_RUN/sending"; then
        echo state_error
        return
    fi
    limit=$((deadline - $(nt_now)))
    if [ "$limit" -le 0 ]; then
        NT_SEND_RC=124
    else
        if [ "$channel" = sms ]; then
            # R134c, R137: the SMS of an admin's sms command is counted as every SMS of remote SIM control
            rs_send_balance "$limit" || :
        else
            nt_sms_send "$NT_P_QTO" "$NT_P_QTEXT" locked "$limit" || :
        fi
    fi
    if [ "$NT_SEND_RC" != 0 ]; then
        rm -f "$BAL_RUN/sending" "$BAL_RUN/snapshot.next"
        printf 'send_failed|%s\n' "$NT_SEND_RC"
        return
    fi
    sent=$(nt_now)
    exec 9>&-
    if ! { printf '%s %s %s\n' "$sent" "$channel" "$NT_MCC"; cat "$BAL_RUN/snapshot.next"; } |
        lw_write_atomic "$BAL_RUN/pending"; then
        echo state_error
        return
    fi
    rm -f "$BAL_RUN/sending" "$BAL_RUN/snapshot.next"
    bal_prune
    printf 'ok|0|%s\n' "$sent"
}

# R12a/R34h: callers hold the AT lock, and a repaired list is shared with the bot.
bal_read_modem() {
    local json
    json=$(timeout "$NT_AT_LIMIT" sms_tool -d "$LW_AT_PORT" -s ME -j recv </dev/null 2>/dev/null) ||
        return 1
    lw_sms_list "$json"
}

bal_load_cached() {
    local mcc
    [ -z "$NT_MCC" ] || return 0
    mcc=$(head -n 1 "$NT_RUN/mccmnc" 2>/dev/null)
    case $mcc in
        [0-9][0-9][0-9][0-9][0-9]) nt_preset_load "$mcc" "${1:-}" ;;
    esac
}

bal_prune() {
    local path entry
    for path in "$BAL_RUN"/accepted/*; do
        [ -f "$path" ] || continue
        entry=${path##*/}
        grep -Fxq "${entry#*-}" "$BAL_RUN/pending" || rm -f "$path"
    done
}

# R113d: retain the qualification independently of the bot's seen list. A helper that read first
# must not eat the bot's answer or warning, including when it was the final read.
bal_accept() {
    local key="$1" amount="$2" accepted
    accepted=$BAL_RUN/accepted/$NT_MCC-$key
    BAL_REPLY=$(nt_get "$accepted")
    [ -z "$BAL_REPLY" ] || return 0
    nt_mp_part && return 1
    [ "$BAL_READ" = 1 ] && ! grep -Fxq "$key" "$BAL_RUN/pending" || return 1
    nt_note_balance "$amount" "$NT_TS" || return 2
    if [ "$(nt_get "$BAL_RUN/answer")" != "$BAL_SENT" ]; then
        printf '%s\n%s\n' "$BAL_SENT" "$3" | lw_write_atomic "$BAL_RUN/answer" || return 2
    fi
    printf '%s\n' "$BAL_SENT" | lw_write_atomic "$accepted" || return 2
    BAL_REPLY=$BAL_SENT
}

# R113: a single atomic record supplies both readers and keeps a different SIM's currency out.
bal_reading() {
    BAL_AMOUNT='' BAL_DATE='' BAL_CUR='' BAL_OPERATOR=''
    [ -f "$BAL_LAST" ] || return 0
    IFS='|' read -r BAL_AMOUNT BAL_DATE BAL_CUR BAL_OPERATOR <"$BAL_LAST"
    if [ -n "$NT_MCC" ] && [ "$BAL_OPERATOR" != "$NT_MCC" ]; then
        BAL_AMOUNT='' BAL_DATE='' BAL_CUR=''
    fi
}

bal_write() {
    mkdir -p "$BAL_DIR" &&
        printf '%s|%s|%s|%s\n' "$1" "$2" "$NT_P_CUR" "$NT_MCC" | lw_write_atomic "$BAL_LAST"
}

# R37: request time is independent of send time when the chat joins a LuCI or weekly query.
bal_request_read() {
    BAL_REQUEST='' BAL_REQUEST_TIME='' BAL_MSGID=''
    [ -f "$BAL_RUN/request" ] || return 1
    read -r BAL_REQUEST BAL_REQUEST_TIME BAL_MSGID <"$BAL_RUN/request" || return 1
    case $BAL_REQUEST_TIME in '' | *[!0-9]*) return 1 ;; esac
    case $BAL_MSGID in *[!0-9]*) BAL_MSGID='' ;; esac
}

bal_request_write() {
    printf '%s %s %s\n' "$1" "$2" "$3" | lw_write_atomic "$BAL_RUN/request"
}

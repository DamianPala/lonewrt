# Remote SIM control by SMS, forwarding (SPEC R133, R133a, R133c, R133e, R133g, R133h, R134a, R137c,
# R137d): the commands forward, forward on, forward off and forward last, the queue of forwarded
# SMS, the state of forwarding and of the window of R134a on flash, and their end. Sourced by
# /usr/sbin/lw-notify after remote.sh and remote-text.sh. POSIX sh for busybox ash; every name has the
# rs_ prefix. NT_* come from notify.sh, SC_* from smsctl.sh, RS_* and rs_send from remote.sh.
# shellcheck disable=SC2034,SC2153  # settings read by /usr/sbin/lw-notify; NT_* come from notify.sh
#
# The flow: nt_absorb (and nt_mp_flush for an SMS in parts) calls rs_collect for each new SMS; one
# that R133 forwards goes to a queue in RAM ($NT_RUN/rs/fwq, one directory each) with the number
# forwarding goes to at that moment, and rs_tick, called by every pass after the inbox, sends the
# queue. The queue is not on flash: a crash between the write of the handled list and the send loses
# that forward, which R133 allows (a failed forward is not repeated). The order in which the scan
# first saw the SMS is a RAM file too ($NT_RUN/rs/order), for forward last (R133g); after a restart
# of the service it is rebuilt from the handled list on flash.
#
# The state on flash, /etc/lw-notify/fwd (R133c), is a file of lines "key=value": num, end, boot for
# forwarding (the admin number with "+", the wall clock time it ends, the boot it was written in) and
# wnum, wend, wboot for the window of R134a. It is written only when a value changes, and is not on
# a keep list: a flash ends forwarding. The end is compared with the wall clock; after a restart of
# the router without NTP time that clock can be behind (D65), so then the end is also reached when
# the router has run RS_BOOT_CAP s since its start, whichever comes first (R133c).
# A window (R134a) is the number of an sms send or of a walk, which forwarding goes to above the
# forwarding of R133a. The send and the walk start it with rs_window_start, the walk ends it with
# rs_window_end; both tell the admin number whose forwarding they move with rs_move_notice (R133h).

RS_FWD=$NT_DIR/fwd
RS_DIR=$NT_RUN/rs
# R133c: the longest forwarding or window that runs on after a restart of the router without NTP time
RS_BOOT_CAP=${LW_REMOTE_BOOT_CAP:-1800}
# R134a: a window ends this long after the send or the walk
RS_WIN=${LW_REMOTE_WINDOW:-600}

# rs_walking: a USSD walk is running (R135e): forwarded SMS and every other command wait for its end.
# rs_act_ussd writes this file before it returns, rs_ussd_finish removes it.
rs_walking() { [ -e "$NT_RUN/ussd/walk" ]; }

# rs_fwd_load: the state file into RS_FN, RS_FE, RS_FB (forwarding: number, end, boot) and RS_WN,
# RS_WE, RS_WB (window). Values are cut to the characters they may hold; a number with no end is none.
rs_fwd_load() {
    RS_FN='' RS_FE='' RS_FB='' RS_WN='' RS_WE='' RS_WB=''
    [ -f "$RS_FWD" ] || return 0
    while IFS='=' read -r _rfk _rfv; do
        case $_rfk in
            num | wnum) _rfv=$(printf '%s' "$_rfv" | tr -cd '0-9+') ;;
            end | wend) _rfv=$(printf '%s' "$_rfv" | tr -cd '0-9') ;;
            boot | wboot) _rfv=$(printf '%s' "$_rfv" | tr -cd 'A-Za-z0-9-') ;;
            *) continue ;;
        esac
        case $_rfk in
            num) RS_FN=$_rfv ;;
            end) RS_FE=$_rfv ;;
            boot) RS_FB=$_rfv ;;
            wnum) RS_WN=$_rfv ;;
            wend) RS_WE=$_rfv ;;
            wboot) RS_WB=$_rfv ;;
        esac
    done <"$RS_FWD"
    [ -n "$RS_FN" ] && [ -n "$RS_FE" ] || { RS_FN='' RS_FE='' RS_FB=''; }
    [ -n "$RS_WN" ] && [ -n "$RS_WE" ] || { RS_WN='' RS_WE='' RS_WB=''; }
    return 0
}

# rs_fwd_save: RS_F* and RS_W* to flash, only when they differ from the file; a state with nothing
# in it removes the file.
rs_fwd_save() {
    _rfc=''
    [ -z "$RS_FN" ] || _rfc="num=$RS_FN
end=$RS_FE
boot=$RS_FB
"
    [ -z "$RS_WN" ] || _rfc="${_rfc}wnum=$RS_WN
wend=$RS_WE
wboot=$RS_WB
"
    if [ -z "$_rfc" ]; then
        [ ! -e "$RS_FWD" ] || rm -f "$RS_FWD"
        return 0
    fi
    _rfo=$(cat "$RS_FWD" 2>/dev/null; printf x)
    [ "${_rfo%x}" != "$_rfc" ] || return 0
    mkdir -p "$NT_DIR"
    printf '%s' "$_rfc" | lw_write_atomic "$RS_FWD" ||
        lw_log "$RS_TAG" "remote: the state of forwarding cannot be saved, it ends at a restart"
    return 0
}

# rs_expired END BOOT (R133c): the wall clock has reached END, or this boot is not the one that
# wrote the state (BOOT), there is no NTP time and the router has run RS_BOOT_CAP s.
rs_expired() {
    [ "$(nt_wall)" -lt "$1" ] || return 0
    if ! nt_clock_ok && [ -n "$2" ] && [ "$2" != "$(nt_boot_id)" ] &&
        [ "$(nt_now)" -ge "$RS_BOOT_CAP" ]; then
        return 0
    fi
    return 1
}

rs_f_active() { [ -n "$RS_FN" ] && ! rs_expired "$RS_FE" "$RS_FB"; }
rs_w_active() { [ -n "$RS_WN" ] && ! rs_expired "$RS_WE" "$RS_WB"; }

# rs_fwd_tick: forwarding or a window whose end has passed ends, with one syslog entry (R137b).
rs_fwd_tick() {
    rs_fwd_load
    _rfch=0
    if [ -n "$RS_FN" ] && rs_expired "$RS_FE" "$RS_FB"; then
        rs_log forward "$RS_FN" '' 'ended, time is up'
        RS_FN='' RS_FE='' RS_FB=''
        _rfch=1
    fi
    if [ -n "$RS_WN" ] && rs_expired "$RS_WE" "$RS_WB"; then
        rs_log window "$RS_WN" '' 'ended, time is up'
        RS_WN='' RS_WE='' RS_WB=''
        _rfch=1
    fi
    [ "$_rfch" = 0 ] || rs_fwd_save
    return 0
}

# rs_target: where a new SMS is forwarded now, in RS_TO, and its counting kind in RS_TKIND (R134a, R137d):
# the window's number, whose SMS count toward the 30 only (o), else the number of forwarding, whose
# SMS count toward the 20 as well (f). Fails when forwarding is off.
rs_target() {
    rs_fwd_load
    RS_TO='' RS_TKIND=''
    if rs_w_active; then
        RS_TO=$RS_WN RS_TKIND=o
    elif rs_f_active; then
        RS_TO=$RS_FN RS_TKIND=f
    fi
    [ -n "$RS_TO" ]
}

# rs_forward_end WHY: the daily limit ends forwarding (R137c, R137f), with its entry; a window is not
# forwarding of R133a and runs on (R137d), though after the 30 nothing goes out.
rs_forward_end() {
    rs_fwd_load
    [ -n "$RS_FN" ] || return 0
    rs_log forward "$RS_FN" '' 'ended, daily limit'
    RS_FN='' RS_FE='' RS_FB=''
    rs_fwd_save
}

# rs_router_shape TEXT (R133, R46): TEXT has the shape of a router's reply, so it is not forwarded
# and no answer goes round: it starts with this router's name, or looks like the reply of another.
rs_router_shape() {
    _rfl=$(printf '%s' "$1" | tr '\r\n\t' '   ' | sed 's/^ *//; s/ *$//')
    _rfl=$(nt_lower "$_rfl")
    case $_rfl in "$(nt_lower "$NT_NAME")"*) return 0 ;; esac
    sc_other_reply "$_rfl"
}

# rs_order_ensure: the order file exists; a new one starts from the handled list on flash.
rs_order_ensure() {
    mkdir -p "$RS_DIR"
    [ -f "$RS_DIR/order" ] || cat "$NT_DIR/seen" >"$RS_DIR/order" 2>/dev/null || : >"$RS_DIR/order"
}

# rs_rank KEY...: the highest line number of the keys in the order file, 0 when none is there.
rs_rank() {
    _rfr=0
    for _rfx in "$@"; do
        _rfy=$(grep -nxF -- "$_rfx" "$RS_DIR/order" | tail -n 1 | cut -d: -f1)
        [ "${_rfy:-0}" -le "$_rfr" ] || _rfr=$_rfy
    done
    echo "$_rfr"
}

# rs_queue TO KIND: the SMS in NT_FROM, NT_TS and NT_TEXT into the queue, one directory per SMS.
rs_queue() {
    _rfq=$(($(nt_get "$RS_DIR/seq" 0) + 1))
    echo "$_rfq" >"$RS_DIR/seq"
    _rfd=$RS_DIR/fwq/$(printf '%08d' "$_rfq")
    mkdir -p "$_rfd"
    printf '%s' "$NT_FROM" >"$_rfd/from"
    printf '%s' "$NT_TS" >"$_rfd/ts"
    printf '%s %s' "$1" "$2" >"$_rfd/to"
    printf '%s' "$NT_TEXT" >"$_rfd/txt"
}

# rs_collect KEY...: the new SMS in NT_FROM, NT_TS and NT_TEXT, whose modem keys are KEY... (one, or
# one for each part of a long SMS). One that R133 forwards, which is not from an admin and has not the
# shape of a router's reply, goes into the order of forward last and, while forwarding is on, into the
# queue. The first scan after a flash records only (nt_absorb does not call this then).
rs_collect() {
    [ "${NT_REMOTE:-0}" = 1 ] || return 0
    sc_is_admin "$NT_FROM" && return 0
    rs_router_shape "$NT_TEXT" && return 0
    rs_order_ensure
    _rfnew=0
    for _rfkey in "$@"; do
        grep -qxF -- "$_rfkey" "$RS_DIR/order" || { echo "$_rfkey" >>"$RS_DIR/order"; _rfnew=1; }
    done
    # a key seen before is an SMS the balance rule gave back (R104k): it is not forwarded twice
    [ "$_rfnew" = 1 ] || return 0
    [ "$(grep -c '' "$RS_DIR/order")" -le 400 ] ||
        { tail -n 300 "$RS_DIR/order" >"$RS_DIR/order.t" && mv "$RS_DIR/order.t" "$RS_DIR/order"; }
    rs_target || return 0
    rs_queue "$RS_TO" "$RS_TKIND"
}

# rs_deliver TO KIND SENDER TIMESTAMP FILE: one forwarded SMS (R133, R133d, R133f) to TO, as counted
# KIND (f outside a window, o in a window or by forward last, R137d), in the parts that still fit
# the day's counts (R137e). Fails at the first SMS that does not go out, which is not tried again.
# A 6th argument dated (forward last) shows the date of an SMS of an earlier day (R133g).
rs_deliver() {
    _rflo=$((RS_MAX - $(rs_used all)))
    if [ "$2" = f ]; then
        _rfl2=$((RS_FWD_MAX - $(rs_used f)))
        [ "$_rfl2" -ge "$_rflo" ] || _rflo=$_rfl2
    fi
    [ "$_rflo" -gt 0 ] || return 1
    [ "$_rflo" -le 3 ] || _rflo=3
    _rfpk=$RS_DIR/pack
    _rfn=$(rs_fwd_text "$3" "$(rs_when "$4" "${6:-}")" "$5" | rs_pack "$_rflo" "$_rfpk")
    _rfn=${_rfn%% *}
    _rfp=1
    while [ "$_rfp" -le "$_rfn" ]; do
        rs_send "$1" "$(cat "$_rfpk/$_rfp")" "$2" || return 1
        _rfp=$((_rfp + 1))
    done
    return 0
}

# rs_tick: called by every pass after the inbox: forwarding and windows that ran out end, and the
# queue goes out, oldest first, unless a walk runs (R135e).
rs_tick() {
    [ "${NT_REMOTE:-0}" = 1 ] || return 0
    # R135: the reply of a walk goes out at once, and a finished walk ends its record, first of all, so
    # the forwarded SMS below wait for the walk's end and not longer
    rs_ussd_tick
    rs_cut_tick
    rs_warn_tick
    rs_fwd_tick
    [ -d "$RS_DIR/fwq" ] || return 0
    rs_walking && return 0
    for _rfd in "$RS_DIR"/fwq/*; do
        [ -d "$_rfd" ] || continue
        _rfto='' _rfkind=''
        read -r _rfto _rfkind <"$_rfd/to" || :
        [ -n "$_rfto" ] || { rm -rf "$_rfd"; continue; }
        rs_deliver "$_rfto" "$_rfkind" "$(cat "$_rfd/from")" "$(cat "$_rfd/ts")" "$_rfd/txt" || :
        rm -rf "$_rfd"
    done
    return 0
}

# rs_mins END: the minutes from now to END, rounded up, at least 1.
rs_mins() {
    _rfm=$((($1 - $(nt_wall) + 59) / 60))
    [ "$_rfm" -ge 1 ] || _rfm=1
    echo "$_rfm"
}

# rs_left KIND: the SMS the day still allows: for f the lower of the 20 and the 30 (R133e), else the 30.
rs_left() {
    _rfa=$((RS_MAX - $(rs_used all)))
    if [ "$1" = f ]; then
        _rfb=$((RS_FWD_MAX - $(rs_used f)))
        [ "$_rfb" -ge "$_rfa" ] || _rfa=$_rfb
    fi
    [ "$_rfa" -ge 0 ] || _rfa=0
    echo "$_rfa"
}

# rs_win_move ADMIN (R133h): what a window for ADMIN would move away from, as "<number> <moved|back>",
# nothing when it moves nothing. A running window of another number is replaced and that number is
# told "moved"; with none, forwarding of another number goes away for a while and is told "back". A
# window of the number that forwarding also goes to returns to it, so it is told "back" too.
rs_win_move() {
    rs_fwd_load
    if rs_w_active; then
        [ "$RS_WN" != "$1" ] || return 0
        if rs_f_active && [ "$RS_FN" = "$RS_WN" ]; then echo "$RS_WN back"; else echo "$RS_WN moved"; fi
    elif rs_f_active && [ "$RS_FN" != "$1" ]; then
        echo "$RS_FN back"
    fi
    return 0
}

# rs_move_text NEW KIND (R133h): the notice that forwarding went to NEW.
rs_move_text() {
    case $2 in
        back)
            printf '%s: forwarding moved to ...%s for a while, then back to you.' "$NT_NAME" "$(rs_tail3 "$1")"
            ;;
        *) printf '%s: forwarding moved to ...%s.' "$NT_NAME" "$(rs_tail3 "$1")" ;;
    esac
}

# rs_move_notice NEW: the one SMS R133h gives the number whose forwarding or window NEW moved (RS_MOVE,
# left by rs_window_start or forward on), counted as a reply; the command calls it after its own reply.
rs_move_notice() {
    [ -n "${RS_MOVE:-}" ] || return 0
    _rfmo=${RS_MOVE% *}
    _rfmk=${RS_MOVE#* }
    RS_MOVE=''
    rs_reply "$_rfmo" "$(rs_move_text "$1" "$_rfmk")" || :
}

# rs_window_start ADMIN [SECONDS] (R134a): the window of ADMIN begins and runs SECONDS (default
# RS_WIN, 10 min), so the operator's answer to an sms comes back to ADMIN. A walk calls it with the
# longest it may run plus RS_WIN and then rs_window_end. The number it moves forwarding away from is
# left in RS_MOVE for rs_move_notice.
rs_window_start() {
    RS_MOVE=$(rs_win_move "$1")
    rs_fwd_load
    RS_WN=$1
    RS_WE=$(($(nt_wall) + ${2:-$RS_WIN}))
    RS_WB=$(nt_boot_id)
    rs_fwd_save
    rs_log window "$1" '' 'started'
}

# rs_window_end ADMIN (R134a): the walk of ADMIN has ended; its window runs RS_WIN more from now.
rs_window_end() {
    rs_fwd_load
    [ "$RS_WN" = "$1" ] && rs_w_active || return 0
    RS_WE=$(($(nt_wall) + RS_WIN))
    rs_fwd_save
}

# rs_window_cancel ADMIN: the walk of ADMIN did not run (R136b): its window is not wanted.
rs_window_cancel() {
    rs_fwd_load
    [ "$RS_WN" = "$1" ] || return 0
    RS_WN='' RS_WE='' RS_WB=''
    rs_fwd_save
}

# rs_act_forward ADMIN ACTION ARG (R132): forward status, on [ARG minutes], off, last [ARG].
rs_act_forward() {
    case $2 in
        status) rs_fwd_status "$1" ;;
        on) rs_fwd_on "$1" "$3" ;;
        off) rs_fwd_off "$1" ;;
        last) rs_fwd_last "$1" "$3" ;;
    esac
}

# rs_unzero N: N without its leading zeros ("007" is 7, "000" is empty).
rs_unzero() { printf '%s' "${1#"${1%%[!0]*}"}"; }

# rs_fwd_on ADMIN MINUTES (R133a, R133h): forwarding to ADMIN for MINUTES (default 30, 1 to 240),
# replacing any other number.
rs_fwd_on() {
    _rfmin=$(rs_unzero "${2:-30}")
    case $_rfmin in
        '' | *[!0-9]*) _rfmin=0 ;;
    esac
    if [ "$_rfmin" -lt 1 ] || [ "$_rfmin" -gt 240 ]; then
        rs_reply "$1" "$NT_NAME: forward on takes 1 to 240 min." || :
        rs_log forward "$1" "on ${2:-}" 'refused, minutes'
        return 0
    fi
    rs_fwd_load
    _rfold=''
    ! rs_f_active || [ "$RS_FN" = "$1" ] || _rfold=$RS_FN
    RS_FN=$1
    RS_FE=$(($(nt_wall) + _rfmin * 60))
    RS_FB=$(nt_boot_id)
    rs_fwd_save
    rs_reply "$1" "$NT_NAME: forwarding on for $_rfmin min to this number." || :
    rs_log forward "$1" "on $_rfmin" 'started'
    if [ -n "$_rfold" ]; then
        RS_MOVE="$_rfold moved"
        rs_move_notice "$1"
    fi
}

# rs_fwd_off ADMIN (R133a): forwarding of any number ends; a window runs on (R134a).
rs_fwd_off() {
    rs_fwd_load
    _rfres='was off'
    ! rs_f_active || _rfres=ended
    RS_FN='' RS_FE='' RS_FB=''
    rs_fwd_save
    rs_reply "$1" "$NT_NAME: forwarding off." || :
    rs_log forward "$1" off "$_rfres"
}

# rs_fwd_status ADMIN (R133e, R134a): the reply of a bare forward. With a window running it names the
# window's number and the minutes until forwarding to that number ends.
rs_fwd_status() {
    rs_fwd_load
    _rfn=''
    if rs_w_active; then
        _rfn=$RS_WN
        _rfe=$RS_WE
        if rs_f_active && [ "$RS_FN" = "$RS_WN" ] && [ "$RS_FE" -gt "$_rfe" ]; then _rfe=$RS_FE; fi
    elif rs_f_active; then
        _rfn=$RS_FN
        _rfe=$RS_FE
    fi
    if [ -n "$_rfn" ]; then
        rs_reply "$1" "$NT_NAME: forwarding on for $(rs_mins "$_rfe") more min to ...$(rs_tail3 "$_rfn"), $(rs_left f) forwarded SMS left today." || :
        rs_log forward "$1" '' 'status, on'
    else
        rs_reply "$1" "$NT_NAME: forwarding off, $(rs_left o) SMS left today. Send forward on to turn it on." || :
        rs_log forward "$1" '' 'status, off'
    fi
}

# rs_last_cand DIR KEY...: the message in NT_FROM, NT_TS and NT_TEXT, with the modem keys KEY..., is a
# candidate of forward last when the scan saw it and R133 would forward it; filed under its rank.
rs_last_cand() {
    _rfdir=$1
    shift
    _rfrk=$(rs_rank "$@")
    [ "$_rfrk" -gt 0 ] || return 0
    sc_is_admin "$NT_FROM" && return 0
    rs_router_shape "$NT_TEXT" && return 0
    _rfcd=$_rfdir/c/$(printf '%08d' "$_rfrk")
    mkdir -p "$_rfcd"
    printf '%s' "$NT_FROM" >"$_rfcd/from"
    printf '%s' "$NT_TS" >"$_rfcd/ts"
    printf '%s' "$NT_TEXT" >"$_rfcd/txt"
}

# rs_fwd_last ADMIN COUNT (R133g): the COUNT (default 3, 1 to 5) newest SMS that R133 would forward, by
# the order the scan first saw them, go to ADMIN again, oldest first, counted as o (R137d). The store
# is read now; an SMS in parts counts as one, joined as R34g says. Forwarding is not changed.
rs_fwd_last() {
    _rfcnt=$(rs_unzero "${2:-3}")
    case $_rfcnt in '' | *[!0-9]*) _rfcnt=0 ;; esac
    if [ "$_rfcnt" -lt 1 ] || [ "$_rfcnt" -gt 5 ]; then
        rs_reply "$1" "$NT_NAME: forward last takes 1 to 5." || :
        rs_log forward "$1" "last ${2:-}" 'refused, count'
        return 0
    fi
    if ! _rfj=$(nt_store_json); then
        rs_reply "$1" "$NT_NAME: could not read the SMS list, send forward last again in a minute." || :
        rs_log forward "$1" "last $_rfcnt" 'not done, the SMS list cannot be read'
        return 0
    fi
    _rfw=$RS_DIR/last
    rm -rf "$_rfw"
    mkdir -p "$_rfw/c"
    rs_order_ensure
    printf '%s\n' "$_rfj" | jsonfilter -e '@.msg[*]' >"$_rfw/msgs"
    while IFS= read -r _rfm; do
        nt_fields "$_rfm"
        _rfk=$(bal_key)
        if nt_mp_part; then
            nt_mp_add "$_rfw/g" "$_rfk"
            continue
        fi
        rs_last_cand "$_rfw" "$_rfk"
    done <"$_rfw/msgs"
    if [ -f "$_rfw/g/order" ]; then
        while IFS= read -r _rfg; do
            nt_mp_join "$_rfw/g" "$_rfg"
            # shellcheck disable=SC2046  # the keys are hex words
            rs_last_cand "$_rfw" $(cat "$_rfw/g/$_rfg/keys")
        done <"$_rfw/g/order"
    fi
    # shellcheck disable=SC2012  # the names are 8 digits
    _rfsel=$(ls "$_rfw/c" | sort | tail -n "$_rfcnt")
    if [ -z "$_rfsel" ]; then
        rs_reply "$1" "$NT_NAME: no SMS to forward." || :
        rs_log forward "$1" "last $_rfcnt" 'nothing to send'
        rm -rf "$_rfw"
        return 0
    fi
    _rfsent=0
    for _rfi in $_rfsel; do
        rs_deliver "$1" o "$(cat "$_rfw/c/$_rfi/from")" "$(cat "$_rfw/c/$_rfi/ts")" "$_rfw/c/$_rfi/txt" dated ||
            break
        _rfsent=$((_rfsent + 1))
    done
    rs_log forward "$1" "last $_rfcnt" "sent $_rfsent"
    rm -rf "$_rfw"
}

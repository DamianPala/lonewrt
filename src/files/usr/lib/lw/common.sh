# Shared helpers for the image's scripts. Sourced, never executed. POSIX sh for busybox ash.
# Tests override the LW_* paths; on the router the defaults apply.

LW_AT_PORT=${LW_AT_PORT:-/dev/ttyUSB2}
LW_AT_LOCK=${LW_AT_LOCK:-/tmp/lw-at.lock}
LW_UPTIME_FILE=${LW_UPTIME_FILE:-/proc/uptime}

# lw_at SECONDS COMMAND: one AT command on the scripts' port. The limit includes the wait for the
# shared lock (SPEC R12b): coreutils timeout kills flock together with sms_tool, measured on the
# router 2026-11-06 (exit 124, no orphan). Prints response lines without CR and blank lines.
# Returns 124 on timeout, otherwise the sms_tool exit code.
lw_at() {
    lw_at_reply timeout "$1" flock "$LW_AT_LOCK" sms_tool -d "$LW_AT_PORT" at "$2"
}

lw_at_reply() {
    # shellcheck disable=SC3043  # BusyBox ash supports local variables.
    local _lw_rc=0 _lw_out
    _lw_out=$("$@" </dev/null 2>/dev/null) || _lw_rc=$?
    printf '%s\n' "$_lw_out" | tr -d '\r' | sed '/^$/d'
    return "$_lw_rc"
}

# lw_at_err SECONDS COMMAND: lw_at for a caller that needs the error line. Without its debug flag -D
# sms_tool prints no `+CME ERROR`, `ERROR` or `COMMAND NOT SUPPORT` line, only exits 1, and with it
# the tool also prints the final `OK`, which is dropped here (R18, measured on the router 2026-12-10:
# a pulled SIM answers `+CME ERROR: SIM not inserted`). Same lock, limit and exit codes as lw_at.
lw_at_err() {
    # shellcheck disable=SC3043  # BusyBox ash supports local variables.
    local _lw_rc=0 _lw_out
    _lw_out=$(timeout "$1" flock "$LW_AT_LOCK" sms_tool -d "$LW_AT_PORT" -D at "$2" </dev/null 2>/dev/null) ||
        _lw_rc=$?
    printf '%s\n' "$_lw_out" | tr -d '\r' | sed -e '/^$/d' -e '/^OK$/d'
    return "$_lw_rc"
}

# lw_at_nowait SECONDS COMMAND: like lw_at, but returns 75 at once when the lock is busy, for
# callers that must not wait on a modem suspected of hanging (SPEC R20a).
lw_at_nowait() {
    _lw_rc=0
    _lw_out=$(timeout "$1" flock -n "$LW_AT_LOCK" sms_tool -d "$LW_AT_PORT" at "$2" </dev/null 2>/dev/null) ||
        _lw_rc=$?
    [ "$_lw_rc" = 1 ] && [ -z "$_lw_out" ] && _lw_rc=75
    printf '%s\n' "$_lw_out" | tr -d '\r' | sed '/^$/d'
    return "$_lw_rc"
}

# lw_sms_list JSON: the message list of `sms_tool -j recv` on stdout, readable by jsonfilter, exit
# 0; exit 1 when it still is not. The tool prints the "sender" field as the network gave it, without
# escaping `"` and `\`, and a text sender ID may hold both, so one such message makes the whole list
# invalid JSON and stops everything that reads it (R34h, D71). Only that field is repaired, and only
# when the list is unreadable as it is, so a valid list passes unchanged. A sender cannot hold the
# 15 characters that end the field (`","timestamp":"`), so the first one after its start is the end,
# unless the start of the next entry comes first (a cut-off entry), and then the field is left
# alone. Its 19 characters (`{"index":` and `"sender":"`) do not fit in a sender of 11, its 10 do.
# The list is one record, because the GSM alphabet has a line break.
lw_sms_list() {
    if printf '%s\n' "$1" | jsonfilter -e '@.msg' >/dev/null 2>&1; then
        printf '%s\n' "$1"
        return 0
    fi
    _lw_fx=$(printf '%s\n' "$1" | awk '{ all = (NR > 1) ? all "\n" $0 : $0 }
    END {
        out = ""; rest = all
        while ((i = index(rest, "\"sender\":\"")) > 0) {
            out = out substr(rest, 1, i + 9)
            rest = substr(rest, i + 10)
            j = index(rest, "\",\"timestamp\":\"")
            if (j == 0) break
            s = substr(rest, 1, j - 1); e = ""
            # no boundary of its own (a cut-off entry): the next message must not be taken as its sender
            if (j > 64 || (index(s, "{\"index\":") > 0 && index(s, "\"sender\":\"") > 0)) continue
            for (k = 1; k <= length(s); k++) {
                c = substr(s, k, 1)
                if (c == "\"" || c == "\\") e = e "\\"
                e = e c
            }
            out = out e; rest = substr(rest, j)
        }
        print out rest }')
    printf '%s\n' "$_lw_fx"
    # jsonfilter's own exit code for a parse error is not 1
    printf '%s\n' "$_lw_fx" | jsonfilter -e '@.msg' >/dev/null 2>&1 || return 1
}

# lw_imsi SECONDS [nowait]: the SIM's IMSI (AT+CIMI through lw_at, so on the scripts' port under the
# shared lock, SPEC R12) on stdout; fails without a line of 6 to 15 digits. With "nowait" a busy lock
# fails at once (lw_at_nowait). The operator preset reads it this way (R47); /usr/lib/lw/lw-apn still
# has its own copy of the digit check, with its retry loop around it.
lw_imsi() {
    if [ "${2:-}" = nowait ]; then
        _lw_im=$(lw_at_nowait "$1" 'AT+CIMI') || return 1
    else
        _lw_im=$(lw_at "$1" 'AT+CIMI') || return 1
    fi
    _lw_im=$(printf '%s\n' "$_lw_im" | grep -E '^[0-9]{6,15}$' | head -n 1)
    [ -n "$_lw_im" ] || return 1
    printf '%s\n' "$_lw_im"
}

# lw_uptime: whole seconds since boot.
lw_uptime() {
    cut -d. -f1 "$LW_UPTIME_FILE"
}

# lw_log TAG MESSAGE: syslog entry at daemon.notice; with DRYRUN=1 marked and echoed (SPEC R21b).
lw_log() {
    _lw_tag=$1
    shift
    if [ "${DRYRUN:-0}" = 1 ]; then
        logger -t "$_lw_tag" -p daemon.notice "[DRY-RUN] $*"
        echo "[DRY-RUN] $*"
    else
        logger -t "$_lw_tag" -p daemon.notice "$*"
    fi
}

# lw_is_debug: true when the profile asked for detailed logs (uci lonewrt.log.level, R29c). The level
# is read once per process, which is enough for a service: a changed level takes effect at its next
# start. Tests may preset LW_LOG_LEVEL.
lw_is_debug() {
    [ -n "${LW_LOG_LEVEL+x}" ] || LW_LOG_LEVEL=$(uci -q get lonewrt.log.level)
    [ "$LW_LOG_LEVEL" = debug ]
}

# lw_debug TAG MESSAGE: like lw_log at daemon.debug, written only at the debug level (R29c).
lw_debug() {
    lw_is_debug || return 0
    _lw_tag=$1
    shift
    if [ "${DRYRUN:-0}" = 1 ]; then
        logger -t "$_lw_tag" -p daemon.debug "[DRY-RUN] $*"
    else
        logger -t "$_lw_tag" -p daemon.debug "$*"
    fi
}

# R14f, R14g: the directory of the family files (the mark of a negotiating start, the IPv6
# result of the checks). Restart decisions read them, so it lies under root's run directory
# (/var/run is /tmp/run on OpenWrt, root 0755, made at boot), never in the public /tmp.
LW_FAMILY_DIR=${LW_FAMILY_DIR:-/var/run/lw-family}

# R49j: the reservation of lw-linkwatch's bounded reconnect. One file in the watcher's run directory
# (R14h) with one number, the uptime second until which wwan-recover leaves its own `ifup wwan` steps
# alone: written once per reconnect as uptime at writing + LW_V4_RESERVE, never extended. The
# constant is the bound a reader believes, so a value further ahead than that is no reservation.
# shellcheck disable=SC2034  # read by lw-linkwatch and wwan-recover
LW_V4_RESERVE=${LW_LINKWATCH_V4_RESERVE:-60}
LW_V4_RESERVE_FILE=${LW_LINKWATCH_RUN:-/var/run/lw-linkwatch}/v4reserve

# lw_v4_reserved: exit 0 while a reservation holds: the file is in a directory of root, is no link, is one
# plain number of at most 9 digits with no leading zero, and the uptime read now (not at the start of
# the caller's cycle) is below it and not more than LW_V4_RESERVE under it. Anything else, a damaged
# or linked file, an expired deadline and a far-future one included, is no reservation. A builtin
# test when there is no file.
lw_v4_reserved() {
    [ -e "$LW_V4_RESERVE_FILE" ] || [ -L "$LW_V4_RESERVE_FILE" ] || return 1
    lw_state_dir_ok "${LW_V4_RESERVE_FILE%/*}" && [ -f "$LW_V4_RESERVE_FILE" ] &&
        [ ! -L "$LW_V4_RESERVE_FILE" ] || return 1
    _lw_rd='' _lw_rx='' _lw_rt=''
    { read -r _lw_rd _lw_rx && ! IFS= read -r _lw_rt && [ -z "$_lw_rt" ]; } <"$LW_V4_RESERVE_FILE" || return 1
    [ -z "$_lw_rx" ] || return 1
    case $_lw_rd in '' | 0* | *[!0-9]*) return 1 ;; esac
    [ "${#_lw_rd}" -le 9 ] || return 1
    _lw_rn=$(lw_uptime)
    case $_lw_rn in '' | *[!0-9]*) return 1 ;; esac
    [ "$_lw_rd" -gt "$_lw_rn" ] && [ $((_lw_rd - _lw_rn)) -le "$LW_V4_RESERVE" ]
}

# R136a, R136d, R136f: the hold of the link repair while a USSD walk runs. One file in a directory of
# root in RAM, one line `END TAIL`: END is the uptime second at which the hold ends, TAIL the second
# until which wwan-recover and watchcat's family check also leave the break alone, so the first cycle
# after the walk, before the data call is back (R136c gives it 2 min), starts no failure. Only a walk
# that ended and gave the mode back (lw_ussd_hold_clear) leaves a tail; a hold that runs out at its
# deadline has none (TAIL = END), so a killed walk has the repair acting within 7 min (R136d). Every
# reader believes the bounds, not the file: an END more than LW_USSD_HOLD_MAX ahead of the uptime
# read now, a TAIL not between END and END + LW_USSD_TAIL, a link, a file of another owner, or
# anything but a single plain line is no hold and no tail, so a walk killed at any point ends its hold
# by its deadline (R136d). The walk writes it with lw_ussd_hold_set and ends it with
# lw_ussd_hold_clear (slice 4b); the session watcher, LTE quality and Auto-APN read lw_ussd_hold,
# wwan-recover and watchcat lw_ussd_hold_tail.
# shellcheck disable=SC2034  # read by the scripts that source this file
LW_USSD_HOLD_MAX=${LW_USSD_HOLD_MAX:-420}
LW_USSD_TAIL=${LW_USSD_TAIL:-120}
LW_USSD_DIR=${LW_USSD_DIR:-/var/run/lw-ussd}
LW_USSD_HOLD_FILE=$LW_USSD_DIR/hold
# R136i: written by wwan-recover one cycle before a restart the limit does not hold back
LW_USSD_WARN_FILE=$LW_USSD_DIR/restart-warn

# lw_ussd_read: the file read and checked; exit 0 with _lw_ue (end of the hold), _lw_ut (end of the
# tail) and _lw_un (the uptime of this moment) set. A builtin test when there is no file.
lw_ussd_read() {
    [ -e "$LW_USSD_HOLD_FILE" ] || [ -L "$LW_USSD_HOLD_FILE" ] || return 1
    lw_state_dir_ok "$LW_USSD_DIR" && [ -f "$LW_USSD_HOLD_FILE" ] && [ ! -L "$LW_USSD_HOLD_FILE" ] || return 1
    _lw_ue='' _lw_ut='' _lw_ux='' _lw_uy=''
    { read -r _lw_ue _lw_ut _lw_ux && ! IFS= read -r _lw_uy && [ -z "$_lw_uy" ]; } <"$LW_USSD_HOLD_FILE" || return 1
    [ -z "$_lw_ux" ] || return 1
    case $_lw_ue in '' | 0* | *[!0-9]*) return 1 ;; esac
    case $_lw_ut in '' | 0* | *[!0-9]*) return 1 ;; esac
    [ "${#_lw_ue}" -le 9 ] && [ "${#_lw_ut}" -le 9 ] || return 1
    _lw_un=$(lw_uptime)
    case $_lw_un in '' | *[!0-9]*) return 1 ;; esac
    [ $((_lw_ue - _lw_un)) -le "$LW_USSD_HOLD_MAX" ] || return 1
    [ "$_lw_ut" -ge "$_lw_ue" ] && [ $((_lw_ut - _lw_ue)) -le "$LW_USSD_TAIL" ]
}

# lw_ussd_hold: exit 0 while a hold holds (the uptime read now is below END).
lw_ussd_hold() {
    lw_ussd_read && [ "$_lw_ue" -gt "$_lw_un" ]
}

# lw_ussd_hold_tail: exit 0 while a hold holds or its tail runs (the uptime is below TAIL).
lw_ussd_hold_tail() {
    lw_ussd_read && [ "$_lw_ut" -gt "$_lw_un" ]
}

# lw_ussd_put END TAIL: the file written whole by a rename; exit 1 when the directory is not root's or
# the write failed. The caller has checked END and TAIL.
lw_ussd_put() {
    (umask 077 && mkdir -p "$LW_USSD_DIR") 2>/dev/null && lw_state_dir_ok "$LW_USSD_DIR" || return 1
    printf '%s %s\n' "$1" "$2" | lw_write_atomic "$LW_USSD_HOLD_FILE"
}

# lw_ussd_hold_set [SECONDS]: the hold starts now and ends in SECONDS (default and at most
# LW_USSD_HOLD_MAX, the 7 min of R136a), counted from this call and not from the wait of R136b. No
# tail: one comes only with lw_ussd_hold_clear.
lw_ussd_hold_set() {
    _lw_hs=${1:-$LW_USSD_HOLD_MAX}
    case $_lw_hs in '' | 0* | *[!0-9]*) return 1 ;; esac
    [ "${#_lw_hs}" -le 9 ] && [ "$_lw_hs" -le "$LW_USSD_HOLD_MAX" ] || _lw_hs=$LW_USSD_HOLD_MAX
    _lw_hn=$(lw_uptime)
    case $_lw_hn in '' | *[!0-9]*) return 1 ;; esac
    lw_ussd_put $((_lw_hn + _lw_hs)) $((_lw_hn + _lw_hs))
}

# lw_ussd_hold_clear: the hold ends now and its tail of LW_USSD_TAIL seconds starts (R136f). The file
# stays, so the readers of the tail see it; it is no hold from this moment.
lw_ussd_hold_clear() {
    _lw_hn=$(lw_uptime)
    case $_lw_hn in '' | *[!0-9]*) return 1 ;; esac
    lw_ussd_put "$_lw_hn" $((_lw_hn + LW_USSD_TAIL))
}

# lw_ussd_restart_warn KEY: R136i. The flag that tells the service answering SMS commands that the link
# repair restarts the router one cycle from now: one line `KEY UPTIME`, KEY the repair's restart count,
# written once per KEY (a file that already holds the KEY is left alone, so the service can remove it
# after it sent the warning). Exit 1 when the directory is not root's or the write failed.
lw_ussd_restart_warn() {
    if [ -f "$LW_USSD_WARN_FILE" ] && [ ! -L "$LW_USSD_WARN_FILE" ] && lw_state_dir_ok "$LW_USSD_DIR"; then
        _lw_wk='' _lw_wu=''
        read -r _lw_wk _lw_wu <"$LW_USSD_WARN_FILE" || :
        [ "$_lw_wk" != "$1" ] || return 0
    fi
    (umask 077 && mkdir -p "$LW_USSD_DIR") 2>/dev/null && lw_state_dir_ok "$LW_USSD_DIR" || return 1
    printf '%s %s\n' "$1" "$(lw_uptime)" | lw_write_atomic "$LW_USSD_WARN_FILE"
}

# lw_negotiation_deadline FILE NOW: active setup deadline on the uptime clock (R14f, R49a).
lw_negotiation_deadline() {
    lw_state_dir_ok "${1%/*}" && [ -f "$1" ] && [ ! -L "$1" ] || return 1
    _lw_neg_deadline=''
    read -r _lw_neg_deadline <"$1" || return 1
    case $_lw_neg_deadline in '' | *[!0-9]*) return 1 ;; esac
    _lw_neg_max=$(($2 + 60))
    if [ "${#_lw_neg_deadline}" -gt 9 ] || [ "$_lw_neg_deadline" -gt "$_lw_neg_max" ]; then
        _lw_neg_deadline=$_lw_neg_max
    fi
    [ "$2" -lt "$_lw_neg_deadline" ] || return 1
    printf '%s\n' "$_lw_neg_deadline"
}

# lw_state_dir_ok DIR: DIR is a directory of root and no symlink. Every writer and reader of the
# family files checks it first: with another directory nothing is written and nothing in it is
# believed, which is the state with no files (stock watchcat timing, IPv6 kept).
lw_state_dir_ok() {
    [ -d "$1" ] && [ ! -L "$1" ] || return 1
    # shellcheck disable=SC2046  # the fields of ls are split on purpose
    set -- $(ls -ldn "$1" 2>/dev/null)
    [ "${3:-}" = 0 ]
}

# lw_write_atomic FILE: stdin to FILE via a temp file and rename, so an interrupted write leaves
# either the old or the new content (SPEC R21c). A write that fails (a full overlay) removes its temp
# file and returns 1, so a cron job does not leave one temp file per run behind (R104k).
lw_write_atomic() {
    if cat >"$1.tmp.$$" && mv -f "$1.tmp.$$" "$1"; then
        return 0
    fi
    rm -f "$1.tmp.$$"
    return 1
}

LW_STATE_LOCK=${LW_STATE_LOCK:-/tmp/lw-state.lock}
LW_STATE_WAIT=${LW_STATE_WAIT:-10}

# R84c/D328: the absolute package path excludes staged UCI changes from the switch read.
lw_presence_committed() { uci -q get /etc/config/lw_state.settings.presence; }

# lw_state_set OPTION VALUE [DEFAULT]: stores one setting of /etc/config/lw_state (R84d, D261, D328).
# Flash is written only when the value changes, an option that is not there counting as DEFAULT. Every
# runtime writer of the file (the bot, the LuCI action, `lw-presence on|off`) comes through here, and
# the whole read, set and commit runs under one lock, so no other cooperating writer has anything
# staged while this one does. uci stages in /tmp/.uci for every process, and `uci -t DIR` does not give
# a private area (measured on the 25.12.6 rootfs: the shared delta is still read and committed with
# it). So a delta that is there once the lock is taken has no live owner (a raw `uci set`, a writer
# killed between set and commit): it is logged (no values) and reverted before anything else, so it is
# neither committed with this write nor kept; when the revert itself fails nothing is set or committed and
# the call returns 1 (another log line). A set or commit that fails is reverted whole, which is
# safe for the same reason. A write that cannot get the lock in time touches nothing. Returns 1 when
# the value is not stored; the file is made on the first write when the first start did not (mode
# 0600). The log line carries the tag LW_STATE_TAG, NT_TAG or `lw-state`.
lw_state_set() {
    (
        timeout "$LW_STATE_WAIT" flock -x 4 || exit 1
        if [ -n "$(uci -q changes lw_state)" ]; then
            # R84d: a delta that cannot be discarded would be committed with this value, so nothing is set
            if uci -q revert lw_state; then
                lw_log "${LW_STATE_TAG:-${NT_TAG:-lw-state}}" "an uncommitted change of lw_state with no writer was discarded"
            else
                lw_log "${LW_STATE_TAG:-${NT_TAG:-lw-state}}" "an uncommitted change of lw_state with no writer could not be discarded, nothing was written"
                exit 1
            fi
        fi
        _lw_cur=$(uci -q get "lw_state.settings.$1") || _lw_cur=
        [ "${_lw_cur:-${3-}}" != "$2" ] || exit 0
        if [ ! -f /etc/config/lw_state ]; then
            (umask 077 && : >/etc/config/lw_state) || exit 1
        fi
        uci -q set lw_state.settings=settings &&
            uci -q set "lw_state.settings.$1=$2" &&
            uci -q commit lw_state && exit 0
        uci -q revert lw_state || :
        exit 1
    ) 4>"$LW_STATE_LOCK"
}

# R148, R141a: outside keep.d and the guard snapshot; RAM covers a failed flash write.
LW_DATA_DIR=${LW_DATA_DIR:-/etc/lw-data}
LW_DATA_RAM=/var/run/lw-data-off
lw_data_off() {
    [ -f "$LW_DATA_RAM" ] || {
        [ ! -L "$LW_DATA_DIR" ] && [ -f "$LW_DATA_DIR/off" ] &&
            [ ! -L "$LW_DATA_DIR/off" ] && [ "$(cat "$LW_DATA_DIR/off")" = off ]
    }
}

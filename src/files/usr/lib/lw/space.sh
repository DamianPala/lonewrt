# The silent overlay guard (SPEC R104 to R104q, D364 to D377): frees space on the overlay by itself,
# with no message to the owner, and keeps the persistent log in small compressed pieces. Sourced by
# /usr/sbin/lw-space after /usr/lib/lw/common.sh. POSIX sh for busybox ash; every name has the sp_
# prefix. Tests move the paths and limits through LW_SPACE_*.
#
# Every run first archives the rotated log into a gzip piece (R104o). Below SP_LOW free KiB it removes
# things in a fixed order, the least valuable first, and measures again after each one: level 1
# (target SP_TARGET1) stale temp files, the oldest log pieces, an unarchived rotated log, the SMS
# archive down to 5 dumps, old presence months; level 2, only when level 1 left less than SP_CRIT
# (target SP_TARGET2) the active log emptied in place, old nlbwmon files, the old recovery snapshot.
# Above SP_LOW it writes nothing to flash except the piece of a new rotated log. What it never
# touches: /etc/config, /etc/dropbear, /etc/tailscale, the bot's devnames, seen, names and outage
# and outage-sent files, the SMS counters (sms-replies, sms-reboots, sms-remote, fwd, under 1 KB each),
# /etc/lw-link.outage, the current presence month and the current nlbwmon month. Guard markers live
# in RAM.
# shellcheck disable=SC2034  # the constants are read by lw-space and the tests

SP_TAG=lw-space
SP_FS=${LW_SPACE_FS:-/overlay}
SP_LOW=768
SP_TARGET1=1024
SP_CRIT=384
SP_TARGET2=768
SP_COOLDOWN=${LW_SPACE_COOLDOWN:-21600}    # R104i: seconds of uptime without a new attempt
SP_TMP_AGE=10                              # R104d: minutes after which a temp file is stale anyway
SP_ARCH_KEEP=5                             # R104e: SMS dumps kept under pressure
SP_ETC=${LW_SPACE_ETC:-/etc}
SP_ROOT=${LW_SPACE_ROOT:-/root}
SP_ARCH=${LW_SPACE_ARCH:-$SP_ROOT/sms-archive}
SP_LOGDIR=${LW_SPACE_LOGDIR:-$SP_ROOT/log}   # R104o: the gzip pieces of the rotated log
SP_TS_BIN=${LW_TS_BIN:-/usr/sbin/lw-tailscale}  # R104p: only a tailscale image has it
SP_CAP_TS=1024                             # R104p: KiB of pieces with Tailscale
SP_CAP_PLAIN=3072                          # R104p: KiB of pieces without it
SP_PRESENCE=${LW_SPACE_PRESENCE:-/usr/sbin/lw-presence}
SP_RUN=${LW_SPACE_RUN:-/tmp}
SP_COOL_FILE=$SP_RUN/lw-space.cooldown     # "<uptime> <free KiB after cleanup>" (read by /status, R104l)
SP_FLAG_DF=$SP_RUN/lw-space.df-logged
SP_FLAG_LOW=$SP_RUN/lw-space.low-logged
SP_FLAG_ARCH=$SP_RUN/lw-space.arch-logged

SP_FREE=
SP_REMOVED=
SP_FAIL=0
SP_TARGET=0

# sp_free: SP_FREE becomes the free KiB of the overlay; fails when df does not give a number (R104a).
# The column counted from the end survives a device name that df wraps onto its own line.
sp_free() {
    _sp_v=$(df -k "$SP_FS" 2>/dev/null | awk 'NR > 1 { v = $(NF - 2) } END { print v }')
    case $_sp_v in '' | *[!0-9]*) return 1 ;; esac
    [ "${#_sp_v}" -le 9 ] || return 1
    SP_FREE=$_sp_v
}

# sp_once FLAG TEXT: one syslog entry per boot for the condition of FLAG (the flag is in RAM)
sp_once() {
    [ ! -e "$1" ] || return 0
    : >"$1" 2>/dev/null || :
    lw_log "$SP_TAG" "$2"
}

# sp_measure: sync, then read the free space again; after a deletion UBIFS gives the space back only
# once the journal is written. A df that fails stops the run (SP_FAIL).
sp_measure() {
    sync
    sp_free || SP_FAIL=1
}

# sp_note TOKEN: what a step removed, in the order of the removals, for the syslog entry (R104j)
sp_note() { SP_REMOVED="$SP_REMOVED${SP_REMOVED:+ }$1"; }

# sp_more: more to free: the target is not reached and the last measure worked
sp_more() { [ "$SP_FAIL" = 0 ] && [ "$SP_FREE" -lt "$SP_TARGET" ]; }

# sp_stale FILE: FILE is the temp file `<name>.tmp.<pid>` of a writer that is gone, or older than
# SP_TMP_AGE minutes (R104d). A name that does not end in digits is not one.
sp_stale() {
    _sp_pid=${1##*.tmp.}
    case $_sp_pid in '' | *[!0-9]*) return 1 ;; esac
    kill -0 "$_sp_pid" 2>/dev/null || return 0
    [ -n "$(find "$1" -mmin +"$SP_TMP_AGE" 2>/dev/null)" ]
}

# sp_tmp: R104d, the temp files of lw_write_atomic and the presence writes that a failed write
# left behind, in the places the image writes with them
sp_tmp() {
    _sp_n=0
    for _sp_f in "$SP_ETC"/lw-*.tmp.* "$SP_ETC"/wwan-recover.state.tmp.* "$SP_ETC"/lw-*/*.tmp.* \
        "$SP_ETC"/lw-*/.tmp.* "$SP_ETC"/lw-*/*/*.tmp.* "$SP_ARCH"/*.tmp.* "$SP_LOGDIR"/*.tmp.* \
        "$SP_ROOT"/wwan-recover-snapshot.txt.tmp.*; do
        [ -f "$_sp_f" ] && [ ! -L "$_sp_f" ] || continue
        sp_stale "$_sp_f" || continue
        rm -f "$_sp_f" && _sp_n=$((_sp_n + 1))
    done
    [ "$_sp_n" -gt 0 ] || return 0
    sp_note "tmp=$_sp_n"
    sp_measure
}

# sp_log_file: the persistent log of syslog, from the system settings (never a fixed path, R104c)
sp_log_file() { uci -q get 'system.@system[0].log_file'; }

# sp_pieces: R104c, the oldest pieces of the log archive, one at a time (the names carry the order,
# so the clock does not matter, R104o)
sp_pieces() {
    _sp_n=0
    for _sp_f in "$SP_LOGDIR"/log-[0-9][0-9][0-9][0-9][0-9][0-9].gz; do
        sp_more || break
        [ -f "$_sp_f" ] || continue
        rm -f "$_sp_f" || continue
        _sp_n=$((_sp_n + 1))
        sp_measure
    done
    [ "$_sp_n" -eq 0 ] || sp_note "pieces=$_sp_n"
}

# sp_logold: R104c, a rotated log that could not be archived, the guard's own copy (older) first;
# logread writes only the active file, so it notices nothing
sp_logold() {
    _sp_l=$(sp_log_file)
    [ -n "$_sp_l" ] || return 0
    _sp_n=0
    for _sp_f in "$_sp_l.old.arch" "$_sp_l.old"; do
        sp_more || break
        [ -f "$_sp_f" ] || continue
        rm -f "$_sp_f" || continue
        _sp_n=1
        sp_measure
    done
    [ "$_sp_n" = 0 ] || sp_note log.old
}

# sp_trim_pieces: R104p, the oldest pieces go until the total fits the cap; the newest stays
sp_trim_pieces() {
    _sp_cap=$SP_CAP_PLAIN
    [ ! -x "$SP_TS_BIN" ] || _sp_cap=$SP_CAP_TS
    _sp_cap=$((_sp_cap * 1024))
    _sp_tot=0
    _sp_cnt=0
    for _sp_f in "$SP_LOGDIR"/log-[0-9][0-9][0-9][0-9][0-9][0-9].gz; do
        [ -f "$_sp_f" ] || continue
        _sp_tot=$((_sp_tot + $(wc -c <"$_sp_f")))
        _sp_cnt=$((_sp_cnt + 1))
    done
    for _sp_f in "$SP_LOGDIR"/log-[0-9][0-9][0-9][0-9][0-9][0-9].gz; do
        [ "$_sp_tot" -gt "$_sp_cap" ] && [ "$_sp_cnt" -gt 1 ] || break
        [ -f "$_sp_f" ] || continue
        _sp_sz=$(wc -c <"$_sp_f")
        rm -f "$_sp_f" || break
        _sp_tot=$((_sp_tot - _sp_sz))
        _sp_cnt=$((_sp_cnt - 1))
    done
}

# sp_next_piece: SP_PIECE becomes the name of the next piece, one number above the highest. The
# number is zero-padded, so the glob order is the order of the history whatever the clock says
sp_next_piece() {
    _sp_hi=0
    for _sp_f in "$SP_LOGDIR"/log-[0-9][0-9][0-9][0-9][0-9][0-9].gz; do
        [ -f "$_sp_f" ] || continue
        _sp_b=${_sp_f##*/log-}
        _sp_b=${_sp_b%.gz}
        while [ "${_sp_b#0}" != "$_sp_b" ]; do _sp_b=${_sp_b#0}; done
        _sp_hi=${_sp_b:-0}
    done
    SP_PIECE=$(printf 'log-%06d' $((_sp_hi + 1)))
}

# sp_pack FILE: R104q, FILE becomes the next piece: gzip writes to a temp file, the temp file is
# renamed, and only then FILE goes; when a step fails FILE stays and the temp file goes. An empty FILE
# goes with no piece
sp_pack() {
    [ -s "$1" ] || { rm -f "$1"; return 0; }
    sp_next_piece
    _sp_t=$SP_LOGDIR/$SP_PIECE.tmp.$$
    if gzip -c "$1" >"$_sp_t" 2>/dev/null && mv "$_sp_t" "$SP_LOGDIR/$SP_PIECE.gz" 2>/dev/null; then
        rm -f "$1" || { rm -f "$SP_LOGDIR/$SP_PIECE.gz"; return 1; }
        return 0
    fi
    rm -f "$_sp_t"
    return 1
}

# sp_archive: R104o, R104q, the rotated log becomes one gzip piece. It is first renamed to the guard's
# own name <log>.old.arch, so a rotation by logread during the gzip makes a new .old and loses
# nothing; a copy left by a run that failed or stopped is older history and is packed first. A full
# flash loses nothing here, and the guard below deals with the space
sp_archive() {
    _sp_l=$(sp_log_file)
    [ -n "$_sp_l" ] || return 0
    _sp_a=$_sp_l.old.arch
    [ -f "$_sp_a" ] || [ -f "$_sp_l.old" ] || return 0
    mkdir -p "$SP_LOGDIR" 2>/dev/null || { sp_arch_failed; return 0; }
    if [ -f "$_sp_a" ]; then
        sp_pack "$_sp_a" || { sp_arch_failed; return 0; }
    fi
    if [ -f "$_sp_l.old" ]; then
        { mv "$_sp_l.old" "$_sp_a" 2>/dev/null && sp_pack "$_sp_a"; } || { sp_arch_failed; return 0; }
    fi
    sp_trim_pieces
}

sp_arch_failed() { sp_once "$SP_FLAG_ARCH" "cannot archive the rotated log, it stays until it can"; }

# sp_sms: R104e, the SMS archive down to its newest SP_ARCH_KEEP dumps by modification time, the raw ones
# of R34k with the JSON ones
sp_sms() {
    _sp_n=0
    # shellcheck disable=SC2012  # busybox find cannot sort by time; the names are the archive's own
    for _sp_f in $(ls -t "$SP_ARCH"/*.json "$SP_ARCH"/*-raw.txt 2>/dev/null | tail -n +$((SP_ARCH_KEEP + 1))); do
        rm -f "$_sp_f" && _sp_n=$((_sp_n + 1))
    done
    [ "$_sp_n" -gt 0 ] || return 0
    sp_note "sms=$_sp_n"
    sp_measure
}

# sp_presence: R104f, the oldest months of the presence history one at a time through the recorder,
# which holds its data lock; a busy lock or no month to delete ends the step
sp_presence() {
    [ -x "$SP_PRESENCE" ] || return 0
    _sp_m=
    while sp_more; do
        _sp_o=$(timeout 10 "$SP_PRESENCE" trim 9>&- 2>/dev/null) || break
        case $_sp_o in [0-9][0-9][0-9][0-9][0-9][0-9]) ;; *) break ;; esac
        _sp_m="$_sp_m${_sp_m:+,}$_sp_o"
        sp_measure
    done
    [ -z "$_sp_m" ] || sp_note "presence=$_sp_m"
}

# sp_logempty: R104g, the active log emptied in place. logread appends (O_APPEND), so it goes on
# writing at the start of the file with no restart and no change of the settings
sp_logempty() {
    _sp_l=$(sp_log_file)
    [ -n "$_sp_l" ] && [ -s "$_sp_l" ] || return 0
    : >"$_sp_l" || return 0
    sp_note log
    sp_measure
}

# sp_nlbw: R104g, the counters of the months before the current one, oldest first. The newest file
# stays whatever its name says, so a period that began in the last month is not lost
sp_nlbw() {
    _sp_d=$(uci -q get 'nlbwmon.@nlbwmon[0].database_directory')
    _sp_d=${_sp_d:-$SP_ETC/nlbwmon}
    _sp_cur=$(date +%Y%m)
    _sp_new=0
    for _sp_f in "$_sp_d"/[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9].db "$_sp_d"/[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9].db.gz; do
        [ -f "$_sp_f" ] || continue
        _sp_b=${_sp_f##*/}
        _sp_b=${_sp_b%%.*}
        [ "$_sp_b" -le "$_sp_new" ] || _sp_new=$_sp_b
    done
    _sp_n=0
    for _sp_f in "$_sp_d"/[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9].db "$_sp_d"/[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9].db.gz; do
        sp_more || break
        [ -f "$_sp_f" ] || continue
        _sp_b=${_sp_f##*/}
        _sp_b=${_sp_b%%.*}
        [ "$_sp_b" -ne "$_sp_new" ] && [ "${_sp_b%??}" -lt "$_sp_cur" ] || continue
        rm -f "$_sp_f" || continue
        _sp_n=$((_sp_n + 1))
        sp_measure
    done
    [ "$_sp_n" -eq 0 ] || sp_note "nlbwmon=$_sp_n"
}

# sp_snap: R104g, the older recovery snapshot
sp_snap() {
    [ -f "$SP_ROOT/wwan-recover-snapshot.txt.old" ] || return 0
    rm -f "$SP_ROOT/wwan-recover-snapshot.txt.old" || return 0
    sp_note snapshot.old
    sp_measure
}

# sp_level TARGET STEP...: run the steps while free space is below TARGET
sp_level() {
    SP_TARGET=$1
    shift
    for _sp_s in "$@"; do
        sp_more || return 0
        "$_sp_s"
    done
}

# sp_clean: the two levels (R104c, R104g)
sp_clean() {
    sp_level "$SP_TARGET1" sp_tmp sp_pieces sp_logold sp_sms sp_presence
    [ "$SP_FAIL" = 0 ] && [ "$SP_FREE" -lt "$SP_CRIT" ] || return 0
    sp_level "$SP_TARGET2" sp_logempty sp_nlbw sp_snap
}

# sp_cooling: a cooldown marker of this boot is younger than SP_COOLDOWN seconds of uptime (R104i)
sp_cooling() {
    [ -f "$SP_COOL_FILE" ] || return 1
    _sp_u=$(cut -d' ' -f1 "$SP_COOL_FILE" 2>/dev/null)
    case $_sp_u in '' | *[!0-9]*) return 1 ;; esac
    _sp_now=$(lw_uptime)
    [ "$_sp_now" -ge "$_sp_u" ] && [ $((_sp_now - _sp_u)) -lt "$SP_COOLDOWN" ]
}

# sp_main: one run
sp_main() {
    sp_archive
    sp_cooling && return 0
    if ! sp_free; then
        sp_once "$SP_FLAG_DF" "cannot read the free space of $SP_FS, nothing was removed"
        return 0
    fi
    if [ "$SP_FREE" -ge "$SP_LOW" ]; then
        rm -f "$SP_COOL_FILE" 2>/dev/null || :
        return 0
    fi
    _sp_before=$SP_FREE
    sp_clean
    if [ "$SP_FAIL" = 1 ]; then
        sp_once "$SP_FLAG_DF" "cannot read the free space of $SP_FS after a removal, the cleaning stopped"
        SP_FREE=unknown
    fi
    [ -z "$SP_REMOVED" ] ||
        lw_log "$SP_TAG" "overlay low ($_sp_before KiB free), removed $SP_REMOVED, now $SP_FREE KiB free"
    [ "$SP_FREE" != unknown ] || return 0
    [ "$SP_FREE" -lt "$SP_LOW" ] || return 0
    echo "$(lw_uptime) $SP_FREE" >"$SP_COOL_FILE" 2>/dev/null || :
    sp_once "$SP_FLAG_LOW" "overlay still low ($SP_FREE KiB free) after the cleaning"
}

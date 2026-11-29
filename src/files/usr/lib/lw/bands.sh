# Band masks for callers that also source common.sh. POSIX sh for busybox ash.
# shellcheck disable=SC3043  # BusyBox ash supports local variables.
LW_BANDS_LOCK=${LW_BANDS_LOCK:-/tmp/lw-bands.lock}

# R12: bit n-1 represents band n.
lw_bands_mask() (
    set -f
    local mask=0 band
    for band in $(printf '%s' "$1" | tr ',' ' '); do
        case $band in *[!0-9]*) return 1 ;; esac
        band=${band#"${band%%[!0]*}"}
        case $band in '' | ???*) return 1 ;; esac
        [ "$band" -le 64 ] || return 1
        mask=$((mask | (1 << (band - 1))))
    done
    [ "$mask" != 0 ] || return 1
    printf '%X\n' "$mask"
)

# R96a: only hexadecimal masks can take part in string comparisons.
lw_bands_norm() {
    case $1 in '' | *[!0-9A-Fa-f]*) return 1 ;; esac
    local digits="${1#"${1%%[!0]*}"}"
    printf '%s\n' "${digits:-0}" | tr 'a-f' 'A-F'
}

# R95: a candidate must remove a band that is present and leave at least one band.
lw_bands_without() {
    local mask bit
    mask=$(lw_bands_norm "$1") || return 1
    [ "${#mask}" -le 16 ] || return 1
    case $2 in '' | *[!0-9]*) return 1 ;; esac
    bit=$(lw_bands_mask "$2") || return 1
    [ "$((0x$mask & 0x$bit))" != 0 ] || return 1
    mask=$((0x$mask & ~0x$bit))
    [ "$mask" != 0 ] || return 1
    printf '%X\n' "$mask"
}

# R96a: exactly one complete reply with a 64-bit mask can authorize a write.
lw_bands_read() {
    local reply mask rc=0
    LW_BANDS_NOW=
    reply=$(lw_at "$1" 'AT+ZNLOCKBAND?' 7>&-) || rc=$?
    [ "$rc" != 124 ] || return 124
    [ "$rc" = 0 ] || return 1
    mask=$(printf '%s\n' "$reply" | awk '
        /^\+ZNLOCKBAND:/ { count++; line = $0 }
        END {
            if (count != 1 || line !~ /^\+ZNLOCKBAND: *[0-9A-Fa-f]+,[0-9A-Fa-f]+$/)
                exit 1
            sub(/^\+ZNLOCKBAND: */, "", line)
            sub(/,.*/, "", line)
            print line
        }') || return 1
    mask=$(lw_bands_norm "$mask") || return 1
    [ "${#mask}" -le 16 ] || return 1
    LW_BANDS_NOW=$mask
}

# R96: reserve fd 7 in callers so the bands lock spans the per-command AT locks.
lw_bands_lock() {
    command exec 7>"$LW_BANDS_LOCK" || return 1
    if [ "$1" = 0 ]; then
        flock -n 7 && return 0
    else
        timeout "$1" flock -x 7 && return 0
    fi
    lw_bands_unlock
    return 1
}

lw_bands_unlock() {
    exec 7>&-
}

# R96a: only the read-back decides whether a write took effect, even after ERROR.
lw_bands_write() {
    local rc=0
    [ -n "${LW_BANDS_NOW:-}" ] || return 2
    LW_BANDS_NOW=
    lw_at "$2" "AT+ZNLOCKBAND=1,0,$1,0" 7>&- >/dev/null || rc=$?
    [ "$rc" = 124 ] || return 0
    # R96: the modem may have taken the mask before the command timed out.
    lw_bands_read "$2" || :
    return 124
}

lw_bands_set() {
    local want rc=0
    LW_BANDS_NOW=
    want=$(lw_bands_norm "$1") || return 2
    [ "${#want}" -le 16 ] || return 2
    lw_bands_read "$2" || rc=$?
    case $rc in 124) return 124 ;; 1) return 2 ;; esac
    [ "$LW_BANDS_NOW" != "$want" ] || return 0
    lw_bands_write "$want" "$2" || return "$?"
    lw_bands_read "$2" || rc=$?
    case $rc in 124) return 124 ;; 1) return 2 ;; esac
    [ "$LW_BANDS_NOW" = "$want" ]
}

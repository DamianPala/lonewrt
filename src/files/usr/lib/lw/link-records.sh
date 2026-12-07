# shellcheck shell=sh
# R110a, R112, R112a. Sourced after common.sh by repair, boot and notification code.
# shellcheck disable=SC2034 # paths used by the callers
LW_LINK_STATUS=/tmp/lw-link.status
LW_LINK_OUTAGE=/etc/lw-link.outage
LW_LINK_CLOSING=/tmp/lw-link.close
LW_LINK_RESTART=/etc/lw-link.restart
LW_LINK_HANDOFF=/etc/lw-link.restart-ready
LW_LINK_BOOT=/tmp/lw-link.boot
LW_LINK_BOOT_ID=${LW_LINK_BOOT_ID:-/proc/sys/kernel/random/boot_id}
LW_LINK_CYCLE=300

lw_link_get() { sed -n "s/^$1=//p" "$2" 2>/dev/null | head -n 1; }

lw_link_number() {
    case $1 in '' | *[!0-9]*) return 1 ;; esac
}

lw_link_wall() {
    if [ -n "${LW_LINK_WALL:-}" ]; then cat "$LW_LINK_WALL"; else date +%s; fi
}

# R40b: the first stratum event is the first wall-clock reading trusted in this boot.
lw_link_clock_ok() { [ -f "${LW_NOTIFY_NTP:-/var/state/dnsmasqsec}" ]; }

lw_link_restart() (
    umask 077
    printf 'time=%s\nboot=%s\nup=%s\ncause=%s\n' \
        "$(lw_link_wall)" "$(cat "$LW_LINK_BOOT_ID")" "$(lw_uptime)" "$*" |
        lw_write_atomic "$LW_LINK_RESTART"
)

lw_link_handoff() {
    [ -f "$LW_LINK_RESTART" ] || return 0
    set -- "$(lw_link_get up "$LW_LINK_RESTART")"
    # R112a: without an RTC, sysfixtime could make any pending intent look fresh on boot.
    # The shutdown hook takes only an intent from this boot's last 30 s, using monotonic time.
    [ "$(lw_link_get boot "$LW_LINK_RESTART")" = "$(cat "$LW_LINK_BOOT_ID")" ] || return 0
    lw_link_number "$1" || return 0
    set -- "$(($(lw_uptime) - $1))"
    [ "$1" -ge 0 ] && [ "$1" -le 30 ] || return 0
    mv -f "$LW_LINK_RESTART" "$LW_LINK_HANDOFF"
}

lw_link_boot() {
    [ ! -e "$LW_LINK_BOOT" ] || return 0
    set -- power "$(lw_link_get time "$LW_LINK_HANDOFF")"
    # R112a: subtract uptime to compare with the start, not when this init script ran.
    # Allow 30 s for restart and early clock setup, including OpenWrt seeding time from flash.
    if lw_link_number "$2" &&
        [ "$(lw_link_get boot "$LW_LINK_HANDOFF")" != "$(cat "$LW_LINK_BOOT_ID")" ]; then
        set -- "$1" "$(($(lw_link_wall) - $(lw_uptime) - $2))"
        if [ "$2" -ge -30 ] && [ "$2" -le 30 ]; then
            set -- "$(lw_link_get cause "$LW_LINK_HANDOFF")"
        fi
    fi
    # R112a: consume before publishing so a later power cut cannot reuse the intent.
    for _intent in "$LW_LINK_RESTART" "$LW_LINK_HANDOFF"; do
        [ ! -e "$_intent" ] || rm -f "$_intent" || return 1
    done
    printf '%s\n' "${1:-power}" | lw_write_atomic "$LW_LINK_BOOT"
}

# R40b: the open record has the original sample. A synced reader can date an approximate
# start from the repair's cycle count, as it does when the repair closes the record.
lw_link_display_start() {
    if [ "$2" != 1 ] && lw_link_clock_ok; then
        printf '%s\n' "$(($(lw_link_wall) - $3 * LW_LINK_CYCLE))"
    else
        printf '%s\n' "$1"
    fi
}

# R128a, R131, R127b: the backup network in use, in RAM. The status file of the repair (R110a) carries
# its name and times; the carry total of the outage (R127b) is kept here and checkpointed into the open
# outage record by the repair alone (it is the only writer of that flash file). Keys: ssid (hex, while
# a backup network carries), since, since_up (uptime, so a clock jump cannot move the total), since_ntp,
# down (when 4G was found down), down_ntp, carry (seconds of this outage so far), carry_approx.
# Every read-modify-write holds LW_LINK_LOCK, the lock of the status writers (the cycle and the click).
# shellcheck disable=SC2034 # paths used by the callers
LW_LINK_BACKUP=/tmp/lw-link.backup
LW_LINK_LOCK=/tmp/lw-link.lock

# lw_link_backup_lines: the status lines of the backup network in use, none without one.
lw_link_backup_lines() {
    [ -n "$(lw_link_get ssid "$LW_LINK_BACKUP")" ] || return 0
    printf 'backup=%s\nbackup_since=%s\n' "$(lw_link_get ssid "$LW_LINK_BACKUP")" \
        "$(lw_link_get since "$LW_LINK_BACKUP")"
    printf 'down_since=%s\ndown_ntp=%s\n' "$(lw_link_get down "$LW_LINK_BACKUP")" \
        "$(lw_link_get down_ntp "$LW_LINK_BACKUP")"
}

# lw_link_backup_hex: R127 to R129, R124b. The name of the backup network in use, in hex, from the repair's
# status; exit 1 (nothing printed) when none is in use or the value is no name (not hex, odd length,
# or longer than the 32 bytes of a network name). One reader for the bot, the speed test and Tailscale.
lw_link_backup_hex() {
    _lbh=$(lw_link_get backup "$LW_LINK_STATUS")
    case $_lbh in '' | *[!0-9a-f]*) return 1 ;; esac
    [ "${#_lbh}" -le 64 ] && [ $((${#_lbh} % 2)) -eq 0 ] || return 1
    printf '%s\n' "$_lbh"
}

# lw_link_backup_carry: seconds a backup network carried in this outage, from RAM, else from the open
# outage record (a restart took RAM away), else 0. A key in RAM, 0 included, always wins.
lw_link_backup_carry() {
    if [ -n "$(lw_link_get carry "$LW_LINK_BACKUP")" ]; then
        lw_link_get carry "$LW_LINK_BACKUP"
    elif [ "$(lw_link_get state "$LW_LINK_OUTAGE")" = open ] &&
        lw_link_number "$(lw_link_get backup_carry "$LW_LINK_OUTAGE")"; then
        lw_link_get backup_carry "$LW_LINK_OUTAGE"
    else
        echo 0
    fi
}

lw_link_backup_approx() {
    _lba=''
    if [ -n "$(lw_link_get carry "$LW_LINK_BACKUP")" ]; then
        _lba=$(lw_link_get carry_approx "$LW_LINK_BACKUP")
    elif [ "$(lw_link_get state "$LW_LINK_OUTAGE")" = open ]; then
        _lba=$(lw_link_get backup_approx "$LW_LINK_OUTAGE")
    fi
    if [ "$_lba" = 1 ]; then echo 1; else echo 0; fi
}

# _lw_link_backup_put SSID SINCE SINCE_UP SINCE_NTP DOWN DOWN_NTP CARRY APPROX: an empty SSID leaves
# only the carry.
_lw_link_backup_put() {
    {
        if [ -n "$1" ]; then
            printf 'ssid=%s\nsince=%s\nsince_up=%s\nsince_ntp=%s\ndown=%s\ndown_ntp=%s\n' \
                "$1" "$2" "$3" "$4" "$5" "$6"
        fi
        printf 'carry=%s\ncarry_approx=%s\n' "$7" "${8:-0}"
    } | lw_write_atomic "$LW_LINK_BACKUP"
}

# _lw_link_backup_fold NOW_UP: adds the time since the segment began to the carry, in CARRY and
# CARRY_APPROX; a segment whose start or end the clock had not been set for makes the total approximate.
_lw_link_backup_fold() {
    CARRY=$(lw_link_backup_carry)
    CARRY_APPROX=$(lw_link_backup_approx)
    _lbs=$(lw_link_get since_up "$LW_LINK_BACKUP")
    lw_link_number "$_lbs" || return 0
    [ "$1" -ge "$_lbs" ] || return 0
    CARRY=$((CARRY + $1 - _lbs))
    if [ "$(lw_link_get since_ntp "$LW_LINK_BACKUP")" != 1 ] || ! lw_link_clock_ok; then
        CARRY_APPROX=1
    fi
}

# _lw_link_status_merge: the status file with the backup lines of the record in place of the old ones.
# Without a status file there is nothing for them to belong to.
_lw_link_status_merge() {
    [ -f "$LW_LINK_STATUS" ] || return 0
    {
        sed -e '/^backup=/d' -e '/^backup_since=/d' -e '/^down_since=/d' -e '/^down_ntp=/d' \
            "$LW_LINK_STATUS"
        lw_link_backup_lines
    } | lw_write_atomic "$LW_LINK_STATUS"
}

# _lw_link_backup_load: the fields of the record in B_SSID, B_SINCE, B_UP, B_NTP, B_DOWN and B_DNTP.
_lw_link_backup_load() {
    B_SSID=$(lw_link_get ssid "$LW_LINK_BACKUP")
    B_SINCE=$(lw_link_get since "$LW_LINK_BACKUP")
    B_UP=$(lw_link_get since_up "$LW_LINK_BACKUP")
    B_NTP=$(lw_link_get since_ntp "$LW_LINK_BACKUP")
    B_DOWN=$(lw_link_get down "$LW_LINK_BACKUP")
    B_DNTP=$(lw_link_get down_ntp "$LW_LINK_BACKUP")
}

# lw_link_backup_start SSID_HEX DOWN DOWN_NTP: a backup network begins to carry (R131b: DOWN is when
# 4G was found down). The status shows it at once, not at the next cycle (R131c).
lw_link_backup_start() {
    (
        timeout 4 flock -x 7 || :
        _lbn=0
        if lw_link_clock_ok; then _lbn=1; fi
        _lw_link_backup_put "$1" "$(lw_link_wall)" "$(lw_uptime)" "$_lbn" "$2" "$3" \
            "$(lw_link_backup_carry)" "$(lw_link_backup_approx)" || exit 1
        _lw_link_status_merge
    ) 7>>"$LW_LINK_LOCK"
}

# lw_link_backup_stop: the backup network no longer carries; its time goes into the carry.
lw_link_backup_stop() {
    (
        timeout 4 flock -x 7 || :
        [ -e "$LW_LINK_BACKUP" ] || exit 0
        _lw_link_backup_fold "$(lw_uptime)"
        _lw_link_backup_put '' '' '' '' '' '' "$CARRY" "$CARRY_APPROX" || exit 1
        _lw_link_status_merge
    ) 7>>"$LW_LINK_LOCK"
}

# lw_link_backup_fold: the repair's checkpoint before a restart: what has been carried so far goes into
# the carry, and the segment goes on from now.
lw_link_backup_fold() {
    (
        timeout 4 flock -x 7 || :
        _lw_link_backup_load
        [ -n "$B_SSID" ] || exit 0
        _lw_link_backup_fold "$(lw_uptime)"
        _lw_link_backup_put "$B_SSID" "$B_SINCE" "$(lw_uptime)" "$B_NTP" "$B_DOWN" "$B_DNTP" \
            "$CARRY" "$CARRY_APPROX"
    ) 7>>"$LW_LINK_LOCK"
}

# lw_link_backup_reset: the outage is over (or never was one); the next one starts from zero.
lw_link_backup_reset() {
    (
        timeout 4 flock -x 7 || :
        _lw_link_backup_load
        _lw_link_backup_put "$B_SSID" "$B_SINCE" "$B_UP" "$B_NTP" "$B_DOWN" "$B_DNTP" 0 0
    ) 7>>"$LW_LINK_LOCK"
}

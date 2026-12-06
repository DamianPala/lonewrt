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

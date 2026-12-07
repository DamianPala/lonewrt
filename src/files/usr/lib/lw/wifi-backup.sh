#!/bin/sh
# shellcheck disable=SC3043  # BusyBox ash supports local variables.
# R122b: kill the entire group on both normal return and expiry. BusyBox timeout only
# signals its direct child, and nested GNU timeouts otherwise escape into new groups.
lw_wifi_backup_limit() (
    budget=$1
    shift
    command_path=$(command -v "$1") || exit 127
    shift
    exec 6<&0
    setsid "$command_path" "$@" <&6 &
    job=$!
    # shellcheck disable=SC2016  # expand arguments in the timer process.
    setsid /bin/sh -c '/bin/sleep "$1"; kill -KILL "-$2" 2>/dev/null' sh "$budget" "$job" &
    timer=$!
    trap 'kill -KILL "-$job" "-$timer" "$timer" 2>/dev/null || :' EXIT
    trap 'exit 124' HUP INT TERM
    rc=0
    wait "$job" 2>/dev/null || rc=$?
    [ "$rc" != 137 ] || rc=124
    exit "$rc"
)

# R122: the caller can pass the remaining cycle budget to the scan rounds.
lw_wifi_backup_scan_saved() {
    /usr/libexec/lw-wifi-backup-action scan-saved "${1:-89}"
}

# R118e/R120: call at boot before consuming the persistent list.
lw_wifi_backup_cleanup() {
    /usr/libexec/lw-wifi-backup-action cleanup
}

# R18c: the main-table host route lasts for one operator query. During that
# interval, another query to the same server takes the same cellular route.
lw_wifi_backup_with_cell_dns() (
    dir=/var/run/lw-wifi-backup
    if [ -d "$dir" ]; then
        exec 7>>"$dir/cell-dns.lock"
        flock -n 7 || exit 1
        _lw_wifi_backup_cell_clear || exit 1
    fi
    family=4 bits=32 dev="${LW_P_DEV4:-}" host="${LW_P_DNS:-}"
    case "$host" in *:*) family=6 bits=128 dev=${LW_P_DEV6:-} ;; esac
    [ -n "$dev" ] && [ -n "$host" ] || exit 1
    if [ -z "$(lw_wifi_backup_active)" ]; then
        lw_probe_dns_path && "$@"
        exit "$?"
    fi
    existing=$(timeout 1 ip "-$family" route show table main exact "$host/$bits") || exit 1
    if [ -n "$existing" ]; then
        # A host route owned by another component remains in place.
        lw_probe_dns_path && "$@"
        exit "$?"
    fi
    route=$(timeout 2 ip "-$family" route get "$host" oif "$dev") || exit 1
    case " $route " in *" dev $dev "*) ;; *) exit 1 ;; esac
    gateway=$(printf '%s\n' "$route" | awk '{ for (i=1; i<NF; i++) if ($i=="via") print $(i+1) }')
    trap '_lw_wifi_backup_cell_clear' EXIT
    trap 'exit 1' HUP INT TERM
    # shellcheck disable=SC2086  # The optional gateway maps to the two separate via arguments.
    timeout 2 ip "-$family" route add "$host/$bits" ${gateway:+via $gateway} dev "$dev" \
        ${gateway:+onlink} table main proto 242 || exit 1
    lw_probe_dns_path && "$@"
)

_lw_wifi_backup_cell_clear() {
    local fam routes
    for fam in 4 6; do
        timeout 1 ip "-$fam" route flush table main proto 242 2>/dev/null || :
        routes=$(timeout 1 ip "-$fam" route show table main proto 242) || return 1
        [ -z "$routes" ] || return 1
    done
}

lw_wifi_backup_active() {
    [ ! -e /var/run/lw-wifi-backup/withdrawing ] || return 0
    jsonfilter -i /var/run/lw-wifi-backup/outcomes.json -e '@.active' 2>/dev/null || :
}

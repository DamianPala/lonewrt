# Helpers of tests/space/*.sh (SPEC R104 to R104j), sourced after /fw/tests/lib.sh. Not a test itself.
# The sandbox's / stands for the router's flash; /tmp is RAM, as there. Free space is what the df
# stand-in says (lw_df_free), so each test decides what the guard sees. All names and data are made up.
# shellcheck shell=sh

SP_TZ='CET-1CEST,M3.5.0,M10.5.0/3'
SP_NOW=1772406060   # 2026-03-02 00:01 CET: the presence month 202603 is the current one
SP_CUR=$(date +%Y%m)

# sp_setup: the image's files, the system settings with the log file, the clock of the recorder
sp_setup() {
    lw_setup
    rm -rf /root/sms-archive /root/log /root/openwrt.log /root/openwrt.log.old /etc/lw-presence /etc/lw-notify \
        /etc/nlbwmon /root/wwan-recover-snapshot.txt.old
    : >/etc/config/system
    uci -q add system system >/dev/null
    uci -q set 'system.@system[0].log_file=/root/openwrt.log'
    uci -q commit system
    echo "$SP_NOW" >"$T/sp-now"
    export LW_PRESENCE_NOW_FILE="$T/sp-now" LW_PRESENCE_TZ="$SP_TZ"
    mkdir -p /tmp/lw-presence
    # a new run of a test is a new boot of the guard: its markers are RAM
    rm -f /tmp/lw-space.* "$T/df/seq" "$T/df/calls"
    : >"$T/syslog"
}

# sp_plant: everything the guard may remove and everything it must leave alone
sp_plant() {
    mkdir -p /root/sms-archive /etc/lw-presence /etc/lw-notify/queue /etc/nlbwmon /etc/dropbear \
        /etc/tailscale /tmp/lw-presence
    head -c 40000 /dev/zero | tr '\0' 'L' >/root/openwrt.log
    head -c 40000 /dev/zero | tr '\0' 'O' >/root/openwrt.log.old
    sp_plant_sms 8
    for m in 202511 202512 202601 202602 202603; do echo "month $m" | gzip >"/etc/lw-presence/$m.gz"; done
    for f in 20250101 20250201 "${SP_CUR}01"; do echo "counters $f" >"/etc/nlbwmon/$f.db.gz"; done
    echo old >/root/wwan-recover-snapshot.txt.old
    echo new >/root/wwan-recover-snapshot.txt
    sp_plant_untouchable
}

# sp_plant_sms N: N dumps, the oldest from 2026-11-01 12:00, one day apart (the order is by time)
sp_plant_sms() {
    mkdir -p /root/sms-archive
    _i=1
    while [ "$_i" -le "$1" ]; do
        printf '{"msg":[%s]}\n' "$_i" >"/root/sms-archive/dump-$_i.json"
        touch -d "$(printf '2026-11-%02d 12:00:00' "$_i")" "/root/sms-archive/dump-$_i.json"
        _i=$((_i + 1))
    done
}

# SP_KEEP: the files the guard never touches, with the reason (R104h)
SP_KEEP="/etc/config/system /etc/dropbear/dropbear_ed25519_host_key /etc/tailscale/tailscaled.state
/etc/lw-notify/devnames /etc/lw-notify/seen /etc/lw-notify/names /etc/lw-notify/outage-sent /etc/lw-link.outage
/etc/lw-notify/queue/000001-x /etc/lw-presence/202603.gz /etc/lw-presence/devices /etc/lw-presence/first
/etc/lw-presence/classes /etc/lw-presence/events /etc/wwan-recover.state /root/wwan-recover-snapshot.txt
/root/stray.txt /etc/lw-build"

sp_plant_untouchable() {
    mkdir -p /etc/dropbear /etc/tailscale /etc/lw-notify/queue /etc/lw-presence
    for f in /etc/dropbear/dropbear_ed25519_host_key /etc/tailscale/tailscaled.state \
        /etc/lw-notify/devnames /etc/lw-notify/seen /etc/lw-notify/names \
        /etc/lw-notify/outage-sent /etc/lw-link.outage \
        /etc/lw-notify/queue/000001-x /etc/lw-presence/devices /etc/lw-presence/first \
        /etc/lw-presence/classes /etc/lw-presence/events /etc/wwan-recover.state /root/stray.txt \
        /etc/lw-build; do
        echo "keep $f" >"$f"
    done
}

# sp_hashes: the checksum of every file of SP_KEEP and of the current nlbwmon month, one line each
sp_hashes() {
    # shellcheck disable=SC2086  # the list is words
    md5sum $SP_KEEP "/etc/nlbwmon/${SP_CUR}01.db.gz"
}

# sp_listing: every file of the sandbox's flash with owner, size and time to the second, to prove that
# a run changed nothing; /tmp is RAM and the stubs' own state ($LW_TEST) is not the router
sp_listing() {
    find / -xdev \( -path /proc -o -path /lwtest -o -path /sys -o -path /dev -o -path /tmp \) -prune -o \
        -exec ls -ldn --full-time {} + 2>&1
}

# sp_lines: the lines the guard wrote to syslog
sp_lines() { grep ' lw-space: ' "$T/syslog" || :; }
sp_nlines() { sp_lines | wc -l | tr -d ' '; }

# sp_exists PATH...: prints the PATHs that exist, one line of words, for a compact check
sp_exists() {
    _o=
    for f in "$@"; do [ -e "$f" ] && _o="$_o $f"; done
    echo "${_o# }"
}

# sp_months: the presence months on flash, one line
sp_months() { ls /etc/lw-presence 2>/dev/null | sed -n 's/^\([0-9]\{6\}\)\.gz$/\1/p' | tr '\n' ' ' | sed 's/ $//'; }

# sp_dumps: the SMS dumps left, by number, one line
sp_dumps() { ls /root/sms-archive 2>/dev/null | sed -n 's/^dump-\([0-9]*\)\.json$/\1/p' | sort -n | tr '\n' ' ' | sed 's/ $//'; }

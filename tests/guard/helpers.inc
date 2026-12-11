# Helpers of tests/guard/*.sh (SPEC R140 to R146), sourced after /fw/tests/lib.sh. Not a test itself.
# The sandbox's / stands for the router's flash, /tmp for its RAM; reboot, df and logger are the stand-ins of
# tests/stubs, the uptime is the test clock ($T/uptime). All names and data are made up.
# shellcheck shell=sh

GD=/root/lw-guard
CONN_A='192.0.2.10 50001 192.0.2.1 22'
CONN_B='192.0.2.10 50002 192.0.2.1 22'

# guard_setup: the image's files, the knobs of the guard (a poll of 1 s, no wait for the persistent log, the
# restart by force far away), the image identity, the files of the image that change on their own
guard_setup() {
    umask 022
    # a test that sets up again starts from nothing: no countdown or restart by force of an earlier part
    killall lw-guard 2>/dev/null || :
    lw_setup
    export LW_GUARD_POLL=1 LW_GUARD_LOG_WAIT=0 LW_GUARD_LOG_FILE= LW_GUARD_FORCE_AFTER=3600 \
        LW_LINK_BOOT_ID="$T/boot_id" LW_LINK_WALL="$T/wall"
    echo boot-0 >"$T/boot_id"
    echo 1700000000 >"$T/wall"
    printf 'version=0.12.3\nprofile=test\nbuilt=2026-12-01T00:00:00Z\n' >/etc/lw-build
    rm -rf "$GD"
    mkdir -p /etc/lw-presence /etc/lw-notify /etc/nlbwmon /etc/tailscale /etc/lw-wifi-backup
    echo january >/etc/lw-presence/202601.gz
    echo queue >/etc/lw-notify/seen
    echo '{}' >/etc/lw-wifi-backup/networks.json
    echo outage >/etc/lw-link.outage
    echo state >/etc/wwan-recover.state
    echo db >/etc/nlbwmon/20260101.db.gz
    echo ts >/etc/tailscale/tailscaled.state
    echo 'config settings settings' >/etc/config/lw_state
    echo '{"a":1}' >/etc/config/guardtest-old
    export SSH_CONNECTION=$CONN_A
}

# run_g ARG...: lw-guard, its output (both streams) in OUT and its exit code in RC
run_g() {
    RC=0
    OUT=$(lw-guard "$@" 2>&1) || RC=$?
}
# expect_g RC LINE ARG...: the exit code and the one line that lw-guard prints
expect_g() {
    _er=$1 _el=$2
    shift 2
    run_g "$@"
    lw_expect_eq "$RC" "$_er" "exit code of lw-guard $*"
    lw_expect_eq "$OUT" "$_el" "line of lw-guard $*"
}

# tick N: N seconds of uptime pass; the countdown (one poll a second) sees them
tick() { lw_uptime_add "$1"; }
# wait_for SECONDS COMMAND...: until the command succeeds, at most that many seconds
wait_for() {
    _wn=$1
    shift
    while ! "$@" 2>/dev/null; do
        _wn=$((_wn - 1))
        [ "$_wn" -ge 0 ] || return 1
        sleep 1
    done
}
reboots() { grep -c '^reboot' "$T/events" 2>/dev/null || :; }
reboot_seen() { [ "$(reboots)" -ge "${1:-1}" ]; }
# state_get KEY: a line of the guard's record
state_get() { sed -n "s/^$1=//p" "$GD/state" | head -n 1; }
syslog_has() { grep -q -- "$1" "$T/syslog"; }

# etc_sig: everything under /etc that the guard puts back (R141a left out): type, owner, mode, link target and
# content hash, one line each; two equal signatures mean two equal trees
etc_sig() {
    find /etc ! -path '/etc/lw-*' ! -path /etc/config/lw_state ! -path '/etc/config/.lw_state.*' \
        ! -path '/etc/wwan-recover.state*' ! -path '/etc/nlbwmon*' ! -path '/etc/tailscale*' | sort |
        while IFS= read -r _p; do
            if [ -L "$_p" ]; then
                echo "L $_p -> $(readlink "$_p") $(ls -ldn "$_p" | awk '{print $3, $4}')"
            elif [ -d "$_p" ]; then
                echo "D $_p $(ls -ldn "$_p" | awk '{print $1, $3, $4}')"
            elif [ -f "$_p" ]; then
                echo "F $_p $(ls -ldn "$_p" | awk '{print $1, $3, $4}') $(md5sum <"$_p")"
            else
                echo "? $_p"
            fi
        done
}
# flash_sig: the files the guard must not touch while it only takes a snapshot, with inodes and times
flash_sig() {
    find /etc /usr/sbin /usr/lib/lw /www /root ! -path "$GD" ! -path "$GD/*" -exec ls -ldni --full-time {} + 2>/dev/null | sort
}
# inodes_of PATH...: inode and change time of each, to see that a file was not written again
inodes_of() { ls -ldni --full-time "$@"; }
# countdown_alive: the process the guard started for its countdown (its pid is in RAM, R144a) still runs
countdown_alive() {
    [ -f /tmp/lw-guard.run ] || return 1
    read -r _cid _cpid </tmp/lw-guard.run
    [ -r "/proc/$_cpid/cmdline" ] && tr '\0' ' ' <"/proc/$_cpid/cmdline" | grep -q "_count $_cid"
}
countdown_gone() { ! countdown_alive; }
# guard_stubs: cp, rm, cmp and mv that can fail or kill the guard on demand (tests/guard/stubs)
guard_stubs() {
    PATH=/fw/tests/guard/stubs:$PATH
    export PATH
}
# etc_inodes: inode, owner, mode, size and time of everything the guard may write or remove under /etc
etc_inodes() {
    find /etc -mindepth 1 ! -path '/etc/lw-*' ! -path /etc/config/lw_state ! -path '/etc/config/.lw_state.*' \
        ! -path '/etc/wwan-recover.state*' ! -path '/etc/nlbwmon*' ! -path '/etc/tailscale*' \
        -exec ls -ldni --full-time {} + | sort
}
# boot_sim [UPTIME]: the router restarts: RAM is empty, a new boot id, the clock starts again
boot_sim() {
    echo boot-$(($(sed 's/^boot-//' "$T/boot_id") + 1)) >"$T/boot_id"
    lw_reboot_sim "${1:-12}"
}
# guard_bot_on / guard_bot_off: the image has the bot (a token and a chat, R38a) or has none, as the default image
guard_bot_on() {
    uci -q set lonewrt.notify=notify
    uci -q set lonewrt.notify.token='123456789:TESTtokq7x9'
    uci -q set lonewrt.notify.chat=-1001234567890
    uci -q commit lonewrt
}
guard_bot_off() {
    uci -q delete lonewrt.notify || :
    uci -q commit lonewrt
}

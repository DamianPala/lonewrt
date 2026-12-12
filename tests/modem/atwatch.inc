# Helpers for tests/modem/atwatch*.sh (R149), sourced after tests/lib.sh and helpers.inc. Not a test itself.
# shellcheck shell=sh

# aw_setup: the modem tests' world with a wall clock the test moves (LW_LINK_WALL), the flash stamp
# gone and a short limit for the one AT command. The modem answers, the router is up for 1000 s.
aw_setup() {
    modem_setup ''
    export LW_ATWATCH_LIMIT=2 LW_LINK_WALL=$T/wall
    echo 1800000000 >"$T/wall"
    rm -f /etc/lw-atwatch.stamp /etc/wwan-recover.state /etc/lw-link.restart /tmp/lw-atwatch.state*
    rm -rf /var/run/lw-ussd /tmp/lw-notify /root/lw-guard
    aw_answer
    lw_uptime_set 1000
    : >"$T/events"
    : >"$T/syslog"
}

# aw_silent / aw_answer: the modem answers no AT command (the tool's exit 2, as `No response from modem`) or answers.
aw_silent() { echo TIMEOUT >"$T/at/ALL"; }
aw_answer() { rm -f "$T/at/ALL"; }

# aw_advance MINUTES: both clocks move (the router has run that long).
aw_advance() {
    lw_uptime_add $(($1 * 60))
    echo $(($(cat "$T/wall") + $1 * 60)) >"$T/wall"
}

# aw_tick MINUTES: the clocks move, then one run of the check.
aw_tick() {
    aw_advance "$1"
    lw-atwatch
}

# aw_boot [SECONDS]: the router restarted: RAM is empty, the uptime starts again, the wall clock
# kept running (NTP) for SECONDS (default 120) of the stop.
aw_boot() {
    lw_reboot_sim "${1:-60}"
    echo $(($(cat "$T/wall") + 120)) >"$T/wall"
}

# aw_reboots: how many restarts the router was asked for.
aw_reboots() { count "$T/events" reboot; }

# aw_samples N: N silent runs 5 min apart, the first right now (so N - 1 steps of 5 min).
aw_samples() {
    _i=0
    while [ "$_i" -lt "$1" ]; do
        [ "$_i" = 0 ] && lw-atwatch || aw_tick 5
        _i=$((_i + 1))
    done
}

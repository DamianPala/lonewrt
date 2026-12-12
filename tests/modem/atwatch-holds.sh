# R149d: no restart while a USSD walk runs or its hold or tail is up, while sysupgrade runs, while the change
# guard is armed or putting back. A hold postpones: the silence is not reset, the first run after it restarts.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/modem/helpers.inc
. /fw/tests/modem/helpers.inc
# shellcheck source=tests/modem/atwatch.inc
. /fw/tests/modem/atwatch.inc
aw_setup
# shellcheck source=src/files/usr/lib/lw/common.sh
. /usr/lib/lw/common.sh
S=/tmp/lw-atwatch.state

# held_case NAME SET CLEAR: 60 min of silence with the hold SET (a command) in place at the run that
# would restart; two more runs under it; then CLEAR, and the next run restarts. The silence started at
# 1000 s and stays so.
held_case() {
    aw_setup
    aw_silent
    aw_samples 12
    aw_advance 5
    eval "$2"
    lw-atwatch
    lw_expect_eq "$(aw_reboots)" 0 "$1: restarts under the hold"
    aw_tick 1
    lw_expect_eq "$(aw_reboots)" 0 "$1: restarts under the hold, a run later"
    lw_expect_eq "$(cat "$S")" 1000 "$1: the silence is kept"
    [ ! -e /etc/lw-atwatch.stamp ] || lw_fail "$1: stamp written under the hold"
    eval "$3"
    aw_tick 1
    lw_expect_eq "$(aw_reboots)" 1 "$1: restarts after the hold"
    lw_expect_grep "$T/syslog" ' lw-atwatch: the modem has not answered for 6[0-9] min, the router restarts$'
}

# a walk: its file in the bot's RAM directory
held_case walk 'mkdir -p /tmp/lw-notify/ussd && printf "admin=1\n" >/tmp/lw-notify/ussd/walk' 'rm -rf /tmp/lw-notify'
# the hold of a walk, and then its tail, which is 2 min after the walk's end
held_case 'walk hold' 'lw_ussd_hold_set 600' 'rm -f "$LW_USSD_HOLD_FILE"'
held_case 'walk tail' 'lw_ussd_hold_set 600 && lw_ussd_hold_clear' 'aw_advance 3'
# a sysupgrade running: a process of that name
printf '#!/bin/sh\nsleep 600\n' >/tmp/sysupgrade
chmod +x /tmp/sysupgrade
held_case sysupgrade '( /tmp/sysupgrade </dev/null >/dev/null 2>&1 & ); sleep 1; pidof sysupgrade >/dev/null || lw_fail "no sysupgrade process"' 'kill $(pgrep -f "sleep 600"); sleep 1'
# the guard: armed or putting back, but not failed or complete
for phase in armed putting-back; do
    held_case "guard $phase" "mkdir -p /root/lw-guard && printf 'id=1\nphase=$phase\n' >/root/lw-guard/state" 'rm -rf /root/lw-guard'
done
for phase in failed complete; do
    aw_setup
    mkdir -p /root/lw-guard
    printf 'id=1\nphase=%s\n' "$phase" >/root/lw-guard/state
    aw_silent
    aw_samples 13
    lw_expect_eq "$(aw_reboots)" 1 "restarts with a guard in phase $phase"
    rm -rf /root/lw-guard
done
echo ok

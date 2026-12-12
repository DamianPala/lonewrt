# smallfs: 64
# R149c: at most one restart in 24 hours, counted on the wall clock from the stamp on flash; no write, no
# restart; a start without NTP; a stamp that is empty, damaged or far ahead counts as no restart yet.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/modem/helpers.inc
. /fw/tests/modem/helpers.inc
# shellcheck source=tests/modem/atwatch.inc
. /fw/tests/modem/atwatch.inc
aw_setup
STAMP=/etc/lw-atwatch.stamp

# silence_of_60: the modem has been silent for 60 min by this run
silence_of_60() {
    aw_silent
    aw_samples 13
}

# (d) a restart, the router starts again, a second silence: none within 24 h, one after
silence_of_60
lw_expect_eq "$(aw_reboots)" 1 "first restart"
w0=$(cat "$STAMP")
aw_boot
aw_silent
aw_samples 13
lw_expect_eq "$(aw_reboots)" 1 "restarts of a second silence within 24 h"
# on, in steps of 30 min, until 24 h after the stamp: the run at 23 h 30 min asks for nothing, the run at 24 h does
while [ $(($(cat "$T/wall") + 1800 - w0)) -lt 86400 ]; do
    aw_tick 30
    lw_expect_eq "$(aw_reboots)" 1 "restarts $(($(cat "$T/wall") - w0)) s after the first"
done
aw_tick 30
[ $(($(cat "$T/wall") - w0)) -ge 86400 ] || lw_fail "the run is before 24 h"
lw_expect_eq "$(aw_reboots)" 2 "restarts 24 h after the first"
lw_expect_eq "$(cat "$STAMP")" "$(cat "$T/wall")" "the new stamp"

# (g) no write, no restart: the file system of the stamp is full; the line comes once, not at every run
aw_setup
export LW_ATWATCH_STAMP=/smallfs/stamp
dd if=/dev/zero of=/smallfs/ballast bs=1k 2>/dev/null || :
[ "$(df -k /smallfs | awk 'NR > 1 { print $(NF - 2) }')" -le 4 ] || lw_fail "the file system is not full"
silence_of_60
aw_tick 5
aw_tick 5
lw_expect_eq "$(aw_reboots)" 0 "restarts with a full file system"
[ ! -e /smallfs/stamp ] || lw_fail "stamp on a full file system"
[ "$(ls -A /smallfs | wc -l | tr -d ' ')" = 1 ] || lw_fail "temp file left on a full file system: $(ls -A /smallfs)"
lw_expect_eq "$(count "$T/syslog" 'cannot be saved')" 1 "lines about the stamp"
[ ! -e /etc/lw-link.restart ] || lw_fail "record of a restart that did not happen"
rm -f /smallfs/ballast
aw_tick 5
lw_expect_eq "$(aw_reboots)" 1 "restarts when the room came back"
lw_expect_eq "$(cat /smallfs/stamp)" "$(cat "$T/wall")" "stamp when the room came back"
unset LW_ATWATCH_STAMP

# (h) a start without NTP: the clock begins at the saved time, the stamp's own time, and goes on from there
aw_setup
silence_of_60
lw_expect_eq "$(aw_reboots)" 1 "first restart"
w0=$(cat "$STAMP")
lw_reboot_sim 60
echo "$w0" >"$T/wall"
aw_silent
aw_samples 13
lw_expect_eq "$(aw_reboots)" 1 "restarts with the clock at the stamp's time"
# a clock that begins before the stamp: the stamp is ahead, which counts as just now
lw_reboot_sim 60
echo $((w0 - 3600)) >"$T/wall"
aw_samples 13
lw_expect_eq "$(aw_reboots)" 1 "restarts with the clock before the stamp"
# the clock runs on without NTP: 24 h after the stamp the rule is free again
while [ $(($(cat "$T/wall") + 1800 - w0)) -lt 86400 ]; do
    aw_tick 30
    lw_expect_eq "$(aw_reboots)" 1 "restarts $(($(cat "$T/wall") - w0)) s after the stamp"
done
aw_tick 30
lw_expect_eq "$(aw_reboots)" 2 "restarts 24 h after the stamp"

# a stamp that is empty, not a number or more than a day ahead: no restart yet
for bad in '' 'abc' '12x' '99999999999'; do
    aw_setup
    printf '%s\n' "$bad" >"$STAMP"
    silence_of_60
    lw_expect_eq "$(aw_reboots)" 1 "restarts with the stamp '$bad'"
    lw_expect_eq "$(cat "$STAMP")" "$(cat "$T/wall")" "stamp after the stamp '$bad'"
done
# no stamp file at all
aw_setup
silence_of_60
lw_expect_eq "$(aw_reboots)" 1 "restarts with no stamp"
echo ok

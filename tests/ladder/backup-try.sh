# R122, R122c, R125a, R131a, R21a: the cycle tries the saved networks from the second cycle of a
# failure, after the ladder's own action, skips on a taken lock, and says little about an empty list.
# shellcheck source=tests/ladder/backup.inc
. /fw/tests/ladder/backup.inc

lw_net down down
bk_set try-rc 1
runs 1
lw_expect_eq "$(bk_count try)" 0 "tries at the first cycle of a failure"
runs 1
lw_expect_eq "$(bk_count try)" 1 "tries at the second cycle"
lw_expect_eq "$(bk_calls try | sed 's/^[0-9]* //')" "try 90" "the cap of a cycle"
lw_expect_eq "$(grep -c 'backup Wi-Fi: no saved network worked' "$T/syslog")" 1 "one line for a cycle with none"
runs 2
lw_expect_eq "$(bk_count try)" 3 "once per cycle (R122c)"

# R131a: a taken lock skips the tries and the cycle goes on
bk_set try-rc 3
: >"$T/syslog"
runs 1
lw_expect_eq "$(state_get cycles)" 5 "the cycle goes on after a busy lock"
lw_expect_eq "$(grep -c 'backup' "$T/syslog")" 0 "no line for a busy lock"

# the due restart at cycle 6 comes first and nothing is tried in that run (R16, R21a)
bk_set try-rc 1
bk_set try-takes 100
: >"$BK/calls"
runs 1
lw_expect_eq "$(reboot_runs)" 6 "the restart at cycle 6"
lw_expect_eq "$(bk_count try)" 0 "no try in the run that restarts"

# a restart in a failure: the first offline cycle after it tries, inside the first 10 min (R125a, R17)
rm -f "$BK/try-takes"
runs 1
lw_expect_eq "$(grep -c 'no LTE in the first' "$T/syslog")" 1 "the run after the restart is in the grace"
lw_expect_eq "$(bk_count try)" 1 "a try in the first 10 min after a restart"

# without a failure nothing is tried in the grace, and online on LTE never tries
boot_sim 60
lw_uptime_add 300
: >"$BK/calls"
rm -f "$STATE" "$RECORD"
runs 1
lw_expect_eq "$(bk_count try)" 0 "no failure, no try"
lw_net up down
state_set cycles=3 reboots=0 class=hang passive=0
runs 1
lw_expect_eq "$(bk_count try)" 0 "online on LTE, no try"

# EDGE with radio 2g, 3g or unknown, online or not, tries; radio lte does not (R122)
for radio in 2g 3g unknown; do
    boot_sim 900
    /usr/sbin/lw-fallback edge
    lw_net down up
    bk_radio "$radio"
    state_set cycles=3 reboots=0 class=hang passive=0
    : >"$BK/calls"
    runs 1
    lw_expect_eq "$(bk_count try)" 1 "EDGE online on $radio tries"
done
boot_sim 900
/usr/sbin/lw-fallback edge
lw_net down up
bk_radio lte
state_set cycles=3 reboots=0 class=hang passive=0
: >"$BK/calls"
runs 1
lw_expect_eq "$(bk_count try)" 0 "EDGE online on LTE does not try"

# an empty list says nothing; an error says one line per cycle
boot_sim 900
lw_net down down
bk_set try-rc 4
state_set cycles=7 reboots=1 class=hang passive=0
: >"$T/syslog"
runs 2
lw_expect_eq "$(grep -c 'backup Wi-Fi' "$T/syslog")" 0 "an empty list"
bk_set try-rc 2
runs 2
lw_expect_eq "$(grep -c 'backup Wi-Fi: try ended with exit 2' "$T/syslog")" 2 "an error, one line a cycle"

check_format
echo ok

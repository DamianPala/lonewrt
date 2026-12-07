# R127b, R40b: the carry total of the outage record is exact only while the clock is set when the
# network starts and when it stops carrying; the total counts uptime, so a clock jump moves nothing.
# shellcheck source=tests/ladder/backup.inc
. /fw/tests/ladder/backup.inc

ntp_on() { mkdir -p /var/state && touch /var/state/dnsmasqsec; }
ntp_off() { rm -f /var/state/dnsmasqsec; }
export LW_LINK_WALL="$T/wall"
set_wall() { echo "$1" >"$T/wall"; }

# synced at both ends: exact, and a jump of the clock in between changes nothing
ntp_on
set_wall 1800000000
lw_net down down
bk_set try-rc 0
runs 2
set_wall 1900000000
runs 1
lw_net up down
runs 1
lw_expect_eq "$(sed -n 's/^backup_carry=//p' "$RECORD")" 600 "the total counts uptime"
lw_expect_eq "$(sed -n 's/^backup_approx=//p' "$RECORD")" 0 "exact with the clock set at both ends"

# set at the start, not at the stop: approximate
boot_sim 900
rm -f "$STATE" "$RECORD" "$RUN_DIR/outcomes.json"
ntp_on
lw_net down down
runs 2
ntp_off
lw_net up down
runs 1
lw_expect_eq "$(sed -n 's/^backup_carry=//p' "$RECORD")" 300 "total"
lw_expect_eq "$(sed -n 's/^backup_approx=//p' "$RECORD")" 1 "approximate when the clock went"

# no time on the network, no lines in the record
boot_sim 900
rm -f "$STATE" "$RECORD" "$RUN_DIR/outcomes.json"
ntp_on
lw_net down down
bk_set try-rc 1
runs 3
lw_net up down
runs 1
lw_expect_no_grep "$RECORD" 'backup'
echo ok

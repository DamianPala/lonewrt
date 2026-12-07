# R126, R127b, R40b: the backup network is left at the first cycle online in LTE-only mode, before the
# outage record closes (which then holds the carry total), or after 2 cycles online on LTE in automatic
# mode, counted in a row and never on 2g, 3g or unknown; the total grows across restarts.
# shellcheck source=tests/ladder/backup.inc
. /fw/tests/ladder/backup.inc

radio_runs() {
    # radio_runs RADIO...: one cycle each in automatic mode, online, with that radio
    for _r in "$@"; do
        bk_radio "$_r"
        runs 1
    done
}
auto_mode() {
    boot_sim 900
    /usr/sbin/lw-fallback edge
    lw_net down up
    state_set cycles=10 reboots=1 class=hang passive=0
    bk_put_active
    : >"$BK/calls"
}

# LTE-only online: left in that cycle, before the record is closed
lw_net down down
bk_set try-rc 0
runs 2
lw_expect_eq "$(bk_active)" "$HEX" "in use"
runs 2
lw_net up down
runs 1
lw_expect_eq "$(bk_count leave)" 1 "left at the cycle that ends the failure"
lw_expect_grep "$T/syslog" 'leaving backup Wi-Fi: 4G online in LTE-only mode'
lw_expect_grep "$T/syslog" 'failure over'
lw_expect_grep "$RECORD" '^state=closed$'
lw_expect_eq "$(sed -n 's/^backup_carry=//p' "$RECORD")" 900 "the closed record holds what it carried"
lw_expect_eq "$(sed -n 's/^backup_approx=//p' "$RECORD")" 1 "approximate without NTP (R40b)"
lw_expect_no_grep "$STATUS" '^backup'
# the next outage starts from zero
lw_net down down
bk_set try-rc 1
runs 3
lw_expect_no_grep "$RECORD" 'backup_carry'

# a click's network (no failure) ends at the first LTE-only online cycle too, and leaves no total behind
rm -f "$STATE" "$RECORD"
bk_put_active
. /usr/lib/lw/common.sh
. /usr/lib/lw/link-records.sh
lw_link_backup_start "$HEX" "$(date +%s)" 0
lw_uptime_add 120
lw_net up down
: >"$BK/calls"
runs 1
lw_expect_eq "$(bk_count leave)" 1 "left with no failure running"
lw_expect_eq "$(lw_link_backup_carry)" 0 "no total for a time with no outage"

# a leave that fails keeps B2's withdrawal mark, which hides the network; the next cycle leaves again
bk_put_active
lw_link_backup_start "$HEX" "$(date +%s)" 0
bk_set leave-rc 2
: >"$BK/calls"
runs 1
rm -f "$BK/leave-rc"
runs 1
lw_expect_eq "$(bk_count leave)" 2 "a failed leave is tried again"
lw_expect_no_grep "$STATUS" '^backup'

# automatic mode: 2 online LTE cycles in a row, not 1
auto_mode
radio_runs lte
lw_expect_eq "$(bk_count leave)" 0 "not after 1 cycle"
radio_runs lte
lw_expect_eq "$(bk_count leave)" 1 "after 2 cycles"
lw_expect_grep "$T/syslog" 'leaving backup Wi-Fi: 4G online on LTE in 2 cycles in a row'

# another sample clears the count, whatever it is
for other in 2g 3g unknown; do
    auto_mode
    radio_runs lte "$other" lte
    lw_expect_eq "$(bk_count leave)" 0 "lte, $other, lte"
    radio_runs lte
    lw_expect_eq "$(bk_count leave)" 1 "then 2 in a row"
done
auto_mode
radio_runs lte
lw_net down down
runs 1
lw_net down up
radio_runs lte
lw_expect_eq "$(bk_count leave)" 0 "an offline cycle clears the count"

# never on 2g, 3g or unknown, however long
for radio in 2g 3g unknown; do
    auto_mode
    radio_runs "$radio" "$radio" "$radio" "$radio" "$radio"
    lw_expect_eq "$(bk_count leave)" 0 "stays on $radio"
    lw_expect_eq "$(bk_active)" "$HEX" "still in use on $radio"
done

# R127b: the total across a restart of the ladder: the segment before the restart, then the one after
boot_sim 900
rm -f "$STATE" "$RECORD"
: >"$T/reboot-runs"
run=0
lw_net down down
rm -f "$RUN_DIR/outcomes.json"
bk_set try-rc 0
runs 6
lw_expect_eq "$(reboot_runs)" 6 "restart at cycle 6"
lw_expect_eq "$(sed -n 's/^backup_carry=//p' "$RECORD")" 1200 "checkpointed before the restart"
lw_expect_eq "$(sed -n 's/^state=//p' "$RECORD")" open "record open"
runs 1
lw_expect_eq "$(bk_active)" "$HEX" "in use again after the restart, in the grace"
lw_net up down
runs 1
lw_expect_grep "$RECORD" '^state=closed$'
lw_expect_eq "$(sed -n 's/^backup_carry=//p' "$RECORD")" 1500 "the total of both boots"
check_format
echo ok

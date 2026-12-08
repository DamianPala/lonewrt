# R131f, R131g, R127b, R126: a backup network the owner chose with 4G working (manual use) stays through the
# cycles of LTE online, through the return rule and the early return, is checked at every cycle and left only
# by its second failed check in a row, its lost connection, the owner (Back to 4G, a removal) or a restart;
# a failure that begins and ends meanwhile still ends with its record closed and the carry total counted up to
# the failure's end; a network that stops working in a failure goes on to the try rule and a network joined
# then is in automatic use. The lifecycle is the stand-in of tests/stubs.
# shellcheck source=tests/ladder/backup.inc
. /fw/tests/ladder/backup.inc
. /usr/lib/lw/common.sh
. /usr/lib/lw/link-records.sh

RUN_FILE=/tmp/wwan-recover.run
STOPPED=/tmp/lw-link.stopped
BACKUP=/tmp/lw-link.backup

# manual_on: 4G works (LTE-only mode, online) and a network chosen by hand carries
manual_on() {
    boot_sim 900
    rm -f "$STATE" "$RECORD" "$STOPPED" "$RUN_DIR/back-requested" "$RUN_DIR/remove-requested"
    rm -f "$BK/check-rc" "$BK/leave-rc" "$BK/try-rc"
    lw_net up down
    bk_put_active
    lw_link_backup_start "$HEX" '' '' manual
    : >"$BK/calls"
}
is_manual() { lw_link_backup_manual && echo yes || echo no; }

# --- 3 cycles of LTE online keep it, and each one checks it (R131f)
manual_on
runs 3
lw_expect_eq "$(is_manual)" yes "manual after 3 cycles of LTE online"
lw_expect_eq "$(bk_count leave)" 0 "no leave on the return rule"
lw_expect_eq "$(bk_calls check | sed 's/^[0-9]* //' | tr '\n' ',')" "check hold,check hold,check hold," \
    "checked at every cycle, also with 4G online"
lw_expect_eq "$(bk_active)" "$HEX" "still in use"
lw_expect_grep "$STATUS" '^backup_manual=1$'
lw_expect_grep "$STATUS" "^backup=$HEX\$"
lw_expect_grep "$STATUS" '^down_since=$'
lw_expect_no_grep "$STATUS" '^first_offline='
lw_expect_grep "$STATUS" '^result=online$'

# --- the return rule of automatic mode: 2 online LTE cycles in a row do not drop it (R126, R131f)
manual_on
/usr/sbin/lw-fallback edge
lw_net down up
bk_radio lte
runs 4
lw_expect_eq "$(bk_count leave)" 0 "automatic mode on lte, 4 cycles: not left"
lw_expect_eq "$(is_manual)" yes "manual in automatic mode on lte"
lw_expect_no_grep "$T/syslog" 'leaving backup Wi-Fi: 4G online on LTE in 2 cycles'

# --- an automatic network is still left by that rule (the same setup without the mark)
manual_on
lw_link_backup_start "$HEX" "$(date +%s)" 0
/usr/sbin/lw-fallback edge
lw_net down up
bk_radio lte
runs 2
lw_expect_eq "$(bk_count leave)" 1 "an automatic network is left after 2 cycles on lte"
lw_expect_eq "$(bk_count check)" 0 "an automatic network is not checked while 4G is online"

# --- LTE-only online with no failure: the early return does not drop it either
manual_on
lw_net up down
runs 2
lw_expect_eq "$(bk_count leave)" 0 "LTE-only online: not left"
lw_expect_eq "$(is_manual)" yes "manual in LTE-only mode"

# --- one failed check keeps it, a passed one clears the count, two in a row leave (R131f)
manual_on
bk_set check-rc 6
runs 1
lw_expect_eq "$(is_manual)" yes "kept after 1 failed check"
lw_expect_eq "$(bk_count leave)" 0 "no leave after 1 failed check"
lw_expect_grep "$RUN_FILE" '^bk_mfail=1$'
bk_set check-rc 0
runs 1
lw_expect_no_grep "$RUN_FILE" 'bk_mfail'
bk_set check-rc 6
runs 1
bk_set check-rc 0
runs 1
bk_set check-rc 6
runs 1
lw_expect_eq "$(is_manual)" yes "fail, pass, fail: not 2 in a row"
lw_expect_eq "$(bk_calls check | sed 's/^[0-9]* //' | tail -n 1)" "check hold" "the first check of a run of failures holds"
runs 1
lw_expect_eq "$(is_manual)" no "left at the second failed check in a row"
lw_expect_eq "$(bk_calls check | sed 's/^[0-9]* //' | tail -n 1)" "check" "the second check leaves when it fails"
lw_expect_eq "$(bk_active)" "" "the network is gone"
lw_expect_no_grep "$STATUS" '^backup'
lw_expect_no_grep "$RUN_FILE" 'bk_mfail'
# with 4G online the bot is told (R131h); the marker names the network
lw_expect_grep "$STOPPED" "^ssid=$HEX\$"
lw_expect_eq "$(bk_count try)" 0 "4G works: nothing is tried"
lw_expect_grep "$T/syslog" 'backup Wi-Fi in manual use stopped working, left it'

# --- the failed check counts for its network: Back to 4G and another network in use start from none (R131f)
manual_on
bk_set check-rc 6
runs 1
lw_expect_grep "$RUN_FILE" '^bk_mfail=1$'
# the worker's leave and the next use happen between two cycles, so no cycle resets the count
lw_link_backup_stop
rm -f "$RUN_DIR/outcomes.json"
sleep 1
bk_put_active
lw_link_backup_start "$HEX" '' '' manual
runs 1
lw_expect_eq "$(is_manual)" yes "the first failed check of another network use leaves nothing"
lw_expect_eq "$(bk_calls check | sed 's/^[0-9]* //' | tail -n 1)" "check hold" "its first check holds"
lw_expect_grep "$RUN_FILE" '^bk_mfail=1$'

# --- the Wi-Fi connection lost: left at the first cycle (the lifecycle answers 1 to a hold)
manual_on
bk_set check-rc 1
runs 1
lw_expect_eq "$(is_manual)" no "left at once when the connection is lost"
lw_expect_grep "$STOPPED" "^ssid=$HEX\$"

# --- a removal leaves it (the page's own leave is the lifecycle's; the cycle is the fallback, R118e)
manual_on
echo "$HEX" >"$RUN_DIR/remove-requested"
runs 1
lw_expect_eq "$(bk_count removed)" 1 "the marker is acted on"
lw_expect_eq "$(is_manual)" no "a removal leaves manual use"
[ ! -e "$STOPPED" ] || lw_fail "a removal is no 'stopped working' for the chat"

# --- Back to 4G whose leave failed: manual use stays and every cycle tries the leave again (R131g)
manual_on
: >"$RUN_DIR/back-requested"
bk_set leave-rc 2
runs 2
lw_expect_eq "$(bk_count leave)" 2 "the leave is tried at each cycle"
lw_expect_eq "$(is_manual)" yes "manual use stays while the leave fails"
lw_expect_grep "$STATUS" '^backup_manual=1$'
[ -e "$RUN_DIR/back-requested" ] || lw_fail "the marker went with a failed leave"
rm -f "$BK/leave-rc"
runs 1
lw_expect_eq "$(bk_count leave)" 3 "tried again and it works"
lw_expect_eq "$(is_manual)" no "left"
[ ! -e "$RUN_DIR/back-requested" ] || lw_fail "the marker stays after the leave"
lw_expect_no_grep "$STATUS" '^backup'
runs 2
lw_expect_eq "$(bk_count leave)" 3 "nothing more to leave"
[ ! -e "$STOPPED" ] || lw_fail "Back to 4G is no 'stopped working'"

# --- a restart clears manual use: RAM goes with the restart and the next network is automatic (R131f)
manual_on
rm -f "$STATE"
lw_net down down
bk_set try-rc 0
state_set cycles=5 reboots=0 class=hang passive=0
runs 1
lw_expect_eq "$(reboot_runs)" "$run" "the ladder restarts with the network in manual use"
lw_expect_eq "$(is_manual)" no "RAM is gone after the restart"
[ ! -e "$BACKUP" ] || lw_fail "the record of use survived the restart"

# --- a failure that begins and ends during manual use (R131f, R127b)
manual_on
runs 1
lw_net down down
runs 3
lw_expect_eq "$(is_manual)" yes "manual through the failure"
lw_expect_eq "$(bk_count leave)" 0 "no leave by the failure"
lw_expect_eq "$(bk_count try)" 0 "no try while the network works"
lw_expect_grep "$STATUS" '^backup_manual=1$'
lw_expect_grep "$STATUS" '^first_offline='
lw_expect_eq "$(sed -n 's/^down_since=//p' "$STATUS")" "$(sed -n 's/^first_offline=//p' "$STATUS")" \
    "4G down since is the first offline cycle"
lw_expect_eq "$(sed -n 's/^state=//p' "$RECORD")" open "the record is open"
lw_net up down
runs 1
lw_expect_eq "$(is_manual)" yes "still manual after the failure"
lw_expect_eq "$(bk_active)" "$HEX" "still in use after the failure"
lw_expect_grep "$RECORD" '^state=closed$'
lw_expect_eq "$(sed -n 's/^backup_carry=//p' "$RECORD")" 900 "the carry total ends at the failure's end"
lw_expect_grep "$STATUS" '^down_since=$'
lw_expect_eq "$(lw_link_backup_carry)" 0 "the next failure starts from zero"
# the failure's total starts at its start, not at the start of manual use
manual_on
lw_uptime_add 3000
runs 1
lw_net down down
runs 2
lw_net up down
runs 1
lw_expect_eq "$(sed -n 's/^backup_carry=//p' "$RECORD")" 600 "not the hour before the failure"

# a failure that goes on through a cycle of online EDGE with radio lte (4G down is cleared) and drops
# again does not lose what the network carried before: R127b counts the failure, not its pieces
manual_on
lw_uptime_add 3000
runs 1
lw_net down down
runs 1
/usr/sbin/lw-fallback edge
lw_net down up
bk_radio lte
runs 1
lw_expect_grep "$STATUS" '^down_since=$'
lw_net down down
runs 1
lw_expect_grep "$STATUS" '^down_since=[0-9]'
/usr/sbin/lw-fallback lte
lw_net up down
runs 1
lw_expect_eq "$(sed -n 's/^backup_carry=//p' "$RECORD")" 900 "the whole failure, also across a cycle with 4G online"

# the network that stops working in a failure while 4G is cleared (online EDGE on radio lte) still carries
# the time it carried in that failure
manual_on
lw_uptime_add 3000
runs 1
lw_net down down
runs 2
/usr/sbin/lw-fallback edge
lw_net down up
bk_radio lte
runs 1
lw_expect_grep "$STATUS" '^down_since=$'
lw_expect_eq "$(lw_link_backup_carry)" 0 "nothing folded yet"
bk_set check-rc 1
runs 1
lw_expect_eq "$(is_manual)" no "left"
lw_expect_eq "$(lw_link_backup_carry)" 900 "a stop folds what a failure open carried, with 4G down cleared"
bk_set check-rc 0

# --- manual use that ends without a failure leaves no total behind (R127b)
manual_on
lw_uptime_add 3000
runs 1
bk_set check-rc 1
runs 1
lw_expect_eq "$(lw_link_backup_carry)" 0 "4G worked while it carried: no total"

# --- the network stops working during a failure: the try rule goes on, a network joined then is automatic
manual_on
lw_net down down
state_set cycles=3 reboots=0 class=hang passive=0
bk_set check-rc 0
runs 1
lw_expect_eq "$(is_manual)" yes "manual in the failure"
bk_set check-rc 1
bk_set try-rc 0
: >"$BK/calls"
runs 1
lw_expect_eq "$(bk_calls try | sed 's/^[0-9]* //')" "try 90 $HEX" "the others are tried, without the one just left"
lw_expect_eq "$(is_manual)" no "the network joined in a failure is automatic"
lw_expect_eq "$(bk_active)" "$HEX" "in use again"
lw_expect_grep "$STATUS" "^backup=$HEX\$"
lw_expect_no_grep "$STATUS" '^backup_manual'
[ ! -e "$STOPPED" ] || lw_fail "no 'stopped working' while 4G is down"
# and an automatic network is left by the return rule again
lw_net up down
runs 1
lw_expect_eq "$(bk_count leave)" 1 "the automatic network follows R126"

# --- R124, D426: a LAN IPv6 reload that failed after a join or a leave is asked again at the end of the cycle
LW_LAN6_INIT=/fw/tests/linkwatch/stubs/lan6-init
export LW_LAN6_INIT
manual_on
: >"$T/lan6-calls"
runs 1
lw_expect_eq "$(grep -c . "$T/lan6-calls")" 0 "no mark, no reload"
: >"$RUN_DIR/lan6-owed"
runs 1
lw_expect_eq "$(cat "$T/lan6-calls")" "reload lan6 flag=none" "a mark: one reload at the end of the cycle"
[ ! -e "$RUN_DIR/lan6-owed" ] || lw_fail "the mark stays after a reload that worked"
: >"$RUN_DIR/lan6-owed"
: >"$T/lan6-calls"
DRYRUN=1 runs 1
lw_expect_eq "$(grep -c . "$T/lan6-calls")" 0 "a dry run reloads nothing"
: >"$T/lan6-fail"
runs 1
[ -e "$RUN_DIR/lan6-owed" ] || lw_fail "a failed reload dropped the mark"
rm -f "$T/lan6-fail" "$RUN_DIR/lan6-owed"

# --- dry run: nothing is joined or left, the check is only announced (R125c)
manual_on
DRYRUN=1 runs 2
lw_expect_eq "$(bk_count check)" 0 "a dry run checks nothing"
lw_expect_eq "$(is_manual)" yes "a dry run leaves it"
check_format
echo ok

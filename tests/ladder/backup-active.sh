# R122a, R125, R125b, R18c, R118e: a backup network in use is checked every cycle; one that stopped
# working is left and the others are tried in the same cycle, within what the run has left; the
# repair of cellular goes on as without it (D412); the operator DNS is asked through the helper only
# while a backup network is in use.
# shellcheck source=tests/ladder/backup.inc
. /fw/tests/ladder/backup.inc

lw_net down down
bk_set try-rc 0
runs 2
lw_expect_eq "$(bk_active)" "$HEX" "in use after the second cycle"
lw_expect_grep "$T/syslog" 'backup Wi-Fi in use'
# R128a, R110a: the status names the network and since when; the cellular result stays
lw_expect_grep "$STATUS" "^backup=$HEX\$"
lw_expect_grep "$STATUS" '^backup_since=[0-9][0-9]*$'
lw_expect_grep "$STATUS" '^down_since=[0-9][0-9]*$'
lw_expect_grep "$STATUS" '^down_ntp=[01]$'
lw_expect_grep "$STATUS" '^result=offline$'
lw_expect_grep "$STATUS" '^network=LTE$'
lw_expect_grep "$STATUS" '^first_offline='
lw_expect_eq "$(sed -n 's/^down_since=//p' "$STATUS")" "$(sed -n 's/^first_offline=//p' "$STATUS")" \
    "4G down since is the first offline cycle"

# a working network is checked, and nothing else is tried
bk_set check-rc 0
: >"$BK/calls"
runs 1
lw_expect_eq "$(bk_count check)" 1 "checked every cycle"
lw_expect_eq "$(bk_count try)" 0 "no try while it works"
lw_expect_grep "$STATUS" "^backup=$HEX\$"

# it stopped working: left, and the others are tried in the same cycle, without the one just left
bk_set check-rc 1
bk_set try-rc 1
: >"$BK/calls"
runs 1
lw_expect_eq "$(bk_active)" "" "left"
lw_expect_eq "$(bk_calls try | sed 's/^[0-9]* //')" "try 90 $HEX" "the others are tried"
lw_expect_grep "$T/syslog" 'backup Wi-Fi stopped working, left it'
lw_expect_no_grep "$STATUS" '^backup='
lw_expect_grep "$STATUS" '^first_offline='
lw_expect_eq "$(sed -n 's/^backup_carry=//p' "$RECORD")" 600 "what it carried is in the open record"

# another one works
bk_set check-rc 0
bk_set try-rc 0
runs 1
lw_expect_eq "$(bk_active)" "$HEX" "in use again"
lw_expect_grep "$STATUS" "^backup=$HEX\$"

# the check takes time out of the try: a run with 55 s left tries for 55 s, one with 10 s skips it
bk_set check-rc 1
bk_set try-rc 1
bk_set check-takes 200
state_set cycles=7 reboots=1 class=hang passive=0
: >"$BK/calls"
bk_put_active
runs 1
lw_expect_eq "$(bk_calls try | sed 's/^[0-9]* //')" "try 55 $HEX" "the cap follows what the run has left"
bk_set check-takes 250
: >"$BK/calls"
bk_put_active
runs 1
lw_expect_eq "$(bk_count try)" 0 "no try with 5 s left"
rm -f "$BK/check-takes"

# R125: the ladder restarts at its thresholds with a backup network in use, and nothing is tried then
bk_set check-rc 0
bk_set try-rc 0
bk_put_active
state_set cycles=2 reboots=0 class=hang passive=0
: >"$BK/calls"
: >"$T/reboot-runs"
runs 4
lw_expect_eq "$(reboot_runs)" "$run" "the restart of the ladder with a backup network in use"
lw_expect_eq "$(bk_count try)" 0 "no try in the restart run"
lw_expect_grep "$T/syslog" 'REBOOT 1 of 6'

# R118e: a removed network in use is left at the next cycle
boot_sim 900
lw_net down down
state_set cycles=8 reboots=1 class=hang passive=0
bk_put_active
echo "$HEX" >"$RUN_DIR/remove-requested"
: >"$BK/calls"
runs 1
lw_expect_eq "$(bk_count removed)" 1 "the marker is acted on"
bk_set try-rc 1

# R18c: the operator DNS is asked through the helper while a backup network is in use
mkdir -p "$T/bin"
cat >"$T/bin/ip" <<'IP'
#!/bin/sh
echo "ip $*" >>"$LW_TEST/ip-calls"
case "$*" in
    *'route show table main'*) exit 0 ;;
    *'route add '* | *'route flush '*) exit 0 ;;
esac
exec /fw/tests/stubs/ip "$@"
IP
chmod +x "$T/bin/ip"
PATH=$T/bin:$PATH
export PATH
boot_sim 900
rm -f "$RECORD" "$STATE"
lw_session v4
lw_net down down
lw_dns up down
echo 4 >"$T/net/txbump"
: >"$T/ip-calls"
: >"$T/net-calls"
rm -f "$RUN_DIR/outcomes.json"
state_set cycles=3 reboots=0 class=hang passive=0
runs 1
lw_expect_eq "$(grep -c 'proto 242' "$T/ip-calls")" 0 "no pinned route without a backup network"
lw_expect_grep "$T/net-calls" 'nslookup openwrt.org 192.0.2.53'
lw_expect_eq "$(state_get class)" account "class from the plain lookup"
rm -f "$STATE"
state_set cycles=3 reboots=0 class=hang passive=0
bk_put_active
: >"$T/ip-calls"
: >"$T/net-calls"
runs 1
lw_expect_grep "$T/ip-calls" 'route add 192.0.2.53/32 .*proto 242'
lw_expect_grep "$T/net-calls" 'nslookup openwrt.org 192.0.2.53'
lw_expect_eq "$(state_get class)" account "class through the helper"
check_format
echo ok

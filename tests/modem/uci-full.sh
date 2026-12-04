# R104v: a `uci commit` that fails (a full overlay) leaves no staged change in /tmp/.uci in lw-apn and
# in lw-modem-mode. lw-apn keeps the old APN and its marker, does not reconnect and says so once;
# lw-modem-mode keeps the old setting, says so, and goes on with the modem. With room again both work.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/modem/helpers.inc
. /fw/tests/modem/helpers.inc
modem_setup ''
rm -f /etc/config/lonewrt
dirty() { { uci changes network; uci changes lonewrt; } | wc -l | tr -d " "; }
ifups() { grep -c '^ifup wwan' "$T/events" || :; }

# --- lw-apn: the commit of network fails after the marker went through
lw_uci_commit_fail network
apn_event ifup-failed
apn_event ifup-failed
lw_expect_eq "$(uci -q get network.wwan.apn || :)" "" "APN after the failed commit"
lw_expect_eq "$(uci -q get lonewrt.apn.from_table || :)" "" "the marker is back to what it was"
lw_expect_eq "$(dirty)" 0 "staged changes"
lw_expect_eq "$(ifups)" 0 "reconnects"
lw_expect_grep "$T/syslog" "Auto-APN: could not store APN 'tmcg-4g' for T-Mobile MNE (29702), the APN stays"
lw_expect_no_grep "$T/syslog" "set APN"
apn_event ifup-failed
lw_expect_eq "$(count "$T/syslog" "could not store APN")" 1 "the same entry repeated"

# the commit of the marker fails: nothing else is written
lw_uci_commit_fail lonewrt
apn_event ifup-failed
lw_expect_eq "$(uci -q get network.wwan.apn || :)" "" "APN after the failed marker"
lw_expect_eq "$(dirty)" 0 "staged changes after the failed marker"
lw_expect_eq "$(ifups)" 0 "reconnects after the failed marker"

# room again: the table APN is stored
lw_uci_commit_ok
apn_event ifup-failed
lw_expect_eq "$(uci get network.wwan.apn)" tmcg-4g "APN with room"
lw_expect_eq "$(uci get lonewrt.apn.from_table)" tmcg-4g "marker with room"
lw_expect_eq "$(ifups)" 1 "reconnects with room"

# an unknown operator takes the table APN away: the same on a full overlay
uci set network.wwan.apn=tmcg-4g
uci commit network
echo 219010000000001 >"$T/modem/imsi"
lw_uci_commit_fail network
apn_event ifup-failed
lw_expect_eq "$(uci get network.wwan.apn)" tmcg-4g "the table APN stays on a full overlay"
lw_expect_eq "$(uci get lonewrt.apn.from_table)" tmcg-4g "the marker stays"
lw_expect_eq "$(dirty)" 0 "staged changes after the unknown operator"
lw_expect_grep "$T/syslog" "Auto-APN: could not store the APN, the table APN 'tmcg-4g' stays"
lw_uci_commit_ok

# --- lw-modem-mode: the setting of the boot cannot be stored
echo 0,0,0 >"$T/modem/zsnt"
uci set network.wwan.modes=all
uci commit network
lw_uci_commit_fail network
sh /etc/rc.common /etc/init.d/lw-modem-mode start
lw_expect_eq "$(uci get network.wwan.modes)" all "network.wwan.modes on a full overlay"
lw_expect_eq "$(dirty)" 0 "staged changes after the boot"
lw_expect_grep "$T/syslog" "lw-modem-mode: could not set network.wwan.modes to lte, the setting stays 'all'"
wait_log "modem OK" 20
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "the modem is still put on LTE-only"
wait_gone 'lw-modem-mode' 5
lw_uci_commit_ok
echo ok

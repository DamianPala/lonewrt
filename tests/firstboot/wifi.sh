# R100, R102, R29d, R29e, D363, D387: the first start sets 802.11k and 802.11v on both access
# points, deletes `noscan` from radio0, sets `log_level=3` on both radios and `quietdhcp=1` on
# dnsmasq, also on a kept-settings flash; a second run changes nothing (R8a).
# shellcheck source=tests/firstboot/fb-lib
. /fw/tests/firstboot/fb-lib
fb_prepare generic

# R106, R107: the image starts usteer later in rc.d. Model its enable link and a running daemon.
cat > /etc/init.d/usteer <<'SH'
#!/bin/sh
case "$1" in
    enable) ln -sf ../init.d/usteer /etc/rc.d/S50usteer ;;
    disable) rm -f /etc/rc.d/S50usteer ;;
    running) [ -e /tmp/usteer.running ] ;;
    stop) rm -f /tmp/usteer.running ;;
esac
SH
chmod +x /etc/init.d/usteer
cat > /etc/config/usteer <<'UCI'
config usteer
    option network 'lan'
    option syslog '0'
    option enabled '0'
UCI
u='usteer.@usteer[-1]'
fb_uci_defaults
# R106, R107: discard any staged changes before checking what survives boot.
uci -q revert usteer
fb_expect "$u.enabled" 1
fb_expect "$u.band_steering_interval" 30000
fb_expect "$u.band_steering_min_snr" -60
fb_expect "$u.roam_scan_snr" -65
fb_expect "$u.signal_diff_threshold" 8
fb_expect "$u.aggressiveness" 3
fb_expect "$u.min_snr" 0
fb_expect "$u.roam_trigger_snr" 0
[ -L /etc/rc.d/S50usteer ] || lw_fail "steering not enabled by default"

# simulate a kept-settings flash with earlier values
uci set network.wwan=interface
uci set network.wwan.proto=qmi
uci commit network
uci set wireless.radio0.noscan='1'
uci set wireless.radio0.log_level='2'
uci set wireless.radio1.log_level='1'
uci commit wireless
uci set dhcp.@dnsmasq[0].quietdhcp='0'
uci commit dhcp
fb_expect wireless.radio0.noscan 1
fb_uci_defaults
for r in radio0 radio1; do
    fb_expect wireless.$r.log_level 3
done
for iface in default_radio0 default_radio1; do
    fb_expect wireless.$iface.ieee80211k 1
    fb_expect wireless.$iface.bss_transition 1
done
fb_expect wireless.radio0.noscan "<unset>"
fb_expect dhcp.@dnsmasq[0].quietdhcp 1
before_w=$(uci export wireless)
before_d=$(uci export dhcp)
fb_uci_defaults
lw_expect_eq "$(uci export wireless)" "$before_w" "wireless after a second run"
lw_expect_eq "$(uci export dhcp)" "$before_d" "dhcp after a second run"

# Apply a different profile to the existing UCI state, as on a kept-settings flash.
sed -e "s/^P_WIFI_STEERING=.*/P_WIFI_STEERING='0'/" \
    -e "s/^P_WIFI_BAND_STEERING=.*/P_WIFI_BAND_STEERING='0'/" \
    -e "s/^P_WIFI_BAND_STEERING_MIN_DBM=.*/P_WIFI_BAND_STEERING_MIN_DBM='-55'/" \
    -e "s/^P_WIFI_ROAM_START_DBM=.*/P_WIFI_ROAM_START_DBM='-75'/" \
    -e "s/^P_WIFI_ROAM_DIFF_DB=.*/P_WIFI_ROAM_DIFF_DB='14'/" \
    -e "s/^P_WIFI_STEER_AGGRESSIVENESS=.*/P_WIFI_STEER_AGGRESSIVENESS='2'/" \
    /etc/uci-defaults/zz-lw-config >/tmp/wifi-off
: >/tmp/usteer.running
uci set "$u.network=lan guest"
uci set "$u.min_snr=-80"
uci set "$u.roam_trigger_snr=-82"
uci commit usteer
fb_uci_defaults /tmp/wifi-off
uci -q revert usteer
fb_expect "$u.enabled" 0
fb_expect "$u.min_snr" 0
fb_expect "$u.roam_trigger_snr" 0
[ ! -L /etc/rc.d/S50usteer ] || lw_fail "steering still enabled"
[ ! -e /tmp/usteer.running ] || lw_fail "steering still running"
sed "s/^P_WIFI_STEERING=.*/P_WIFI_STEERING='1'/" /tmp/wifi-off >/tmp/wifi-on
fb_uci_defaults /tmp/wifi-on
uci -q revert usteer
fb_expect "$u.enabled" 1
[ -L /etc/rc.d/S50usteer ] || lw_fail "steering not re-enabled"
fb_expect "$u.band_steering_interval" 0
fb_expect "$u.band_steering_min_snr" -55
fb_expect "$u.roam_scan_snr" -75
fb_expect "$u.signal_diff_threshold" 14
fb_expect "$u.aggressiveness" 2
fb_expect "$u.min_snr" 0
fb_expect "$u.roam_trigger_snr" 0
fb_expect "$u.network" 'lan guest'
fb_expect "$u.syslog" 0
before_u=$(uci export usteer)
fb_uci_defaults /tmp/wifi-on
lw_expect_eq "$(uci export usteer)" "$before_u" "usteer after a second run"
echo ok

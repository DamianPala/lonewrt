# R100, R102, R29d, R29e, D363, D387: the first start sets 802.11k and 802.11v on both access
# points, deletes `noscan` from radio0, sets `log_level=3` on both radios and `quietdhcp=1` on
# dnsmasq, also on a kept-settings flash; a second run changes nothing (R8a).
# shellcheck source=tests/firstboot/fb-lib
. /fw/tests/firstboot/fb-lib
fb_prepare generic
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
echo ok

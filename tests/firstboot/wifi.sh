# R100, R102, D363: the first start sets 802.11k and 802.11v on both access points and deletes
# `noscan` from radio0 also where a kept flash has it; a second run changes nothing (R8a).
# shellcheck source=tests/firstboot/fb-lib
. /fw/tests/firstboot/fb-lib
fb_prepare generic
uci set wireless.radio0.noscan='1'
uci commit wireless
fb_expect wireless.radio0.noscan 1
fb_uci_defaults
for iface in default_radio0 default_radio1; do
    fb_expect wireless.$iface.ieee80211k 1
    fb_expect wireless.$iface.bss_transition 1
done
fb_expect wireless.radio0.noscan "<unset>"
before=$(uci export wireless)
fb_uci_defaults
lw_expect_eq "$(uci export wireless)" "$before" "wireless after a second run"
echo ok

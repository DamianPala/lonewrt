# R118c, R122: use the radio0 AP, merge by name and bound the number of rounds.
. /fw/tests/lib.sh
lw_setup
. /usr/lib/lw/wifi-backup.sh

action=/usr/libexec/lw-wifi-backup-action
scan_dir=$T/wifi-scan
mkdir -p "$scan_dir"
cat >"$scan_dir/status" <<'JSON'
{"radio1":{"interfaces":[{"ifname":"wrong5","config":{"mode":"ap"}}]},
 "radio0":{"interfaces":[{"ifname":"wrongsta","config":{"mode":"sta"}},
                         {"ifname":"test-ap","config":{"mode":"ap"}}]}}
JSON
cat >"$scan_dir/1" <<'JSON'
{"results":[
 {"ssid":"Saved","channel":11,"signal":-82,"encryption":{"enabled":true,"wpa":[2],"authentication":["psk"],"ciphers":["ccmp"]}},
 {"ssid":"Saved","mhz":2437,"signal":-79,"encryption":{"enabled":true,"wpa":[2,3],"authentication":["psk","sae"],"ciphers":["ccmp"]}},
 {"ssid":"Hot spot","channel":1,"signal":-65,"encryption":{"enabled":false}},
 {"ssid":"Weak","mhz":2412,"signal":-81,"encryption":{"enabled":true,"authentication":["wep"]}},
 {"ssid":"Campus","channel":6,"signal":-80,"encryption":{"enabled":true,"wpa":[2],"authentication":["802.1x"],"ciphers":["ccmp"]}},
 {"ssid":"TKIP","channel":6,"signal":-73,"encryption":{"enabled":true,"wpa":[1],"authentication":["psk"],"ciphers":["tkip"]}},
 {"ssid":"","channel":1,"signal":-1},
 {"ssid":"5 GHz","channel":36,"signal":-1},
 {"ssid":"6 GHz","mhz":5955,"channel":1,"signal":-1}
]}
JSON
printf '%s\n' '{"results":[{"ssid":"Saved","channel":1,"signal":-64,"encryption":{"enabled":false}}]}' >"$scan_dir/2"
printf '%s\n' '{"results":[{"ssid":"Second","channel":1,"signal":-68,"encryption":{"enabled":false}}]}' >"$scan_dir/3"
printf '%s' '{"ssid_hex":"5361766564","security":"open"}' | "$action" add >"$T/add"
"$action" scan >"$T/scan"
field() { jsonfilter -i "$T/scan" -e "@.$1"; }
lw_expect_eq "$(field ok)" true
lw_expect_eq "$(field 'networks[*].name' | tr '\n' ',' | sed 's/,$//')" 'Hot spot,TKIP,Saved,Campus,Weak'
lw_expect_eq "$(field 'networks[*].signal' | tr '\n' ',' | sed 's/,$//')" 'Good,Fair,Fair,Fair,Weak'
lw_expect_eq "$(field 'networks[*].security' | tr '\n' ',' | sed 's/,$//')" 'open,tkip,psk-sae,enterprise,wep'
lw_expect_eq "$(field 'networks[2].saved')" true
# R118c: dBm and the iwinfo quality (dBm + 110 within 0 to 70) per network, for the page's own bars
lw_expect_eq "$(field 'networks[*].dbm' | tr '\n' ',' | sed 's/,$//')" '-65,-73,-79,-80,-81' "dBm per network"
lw_expect_eq "$(field 'networks[*].quality' | tr '\n' ',' | sed 's/,$//')" '45,37,31,30,29' "quality per network"

rm "$scan_dir/calls"
lw_wifi_backup_scan_saved >"$T/scan"
lw_expect_eq "$(cat "$scan_dir/calls")" 1
printf '%s' '{"ssid_hex":"5365636f6e64","security":"open"}' | "$action" add >"$T/add"
rm "$scan_dir/calls"
lw_wifi_backup_scan_saved >"$T/scan"
lw_expect_eq "$(cat "$scan_dir/calls")" 3
lw_expect_eq "$(field 'networks[0].dbm')" -64
lw_expect_eq "$(field 'networks[2].name')" Second

echo '{"results":[]}' >"$scan_dir/4"
"$action" scan >"$T/scan"
lw_expect_eq "$(field ok)" true
lw_expect_eq "$(field 'networks[*].name' || :)" ''
"$action" scan >"$T/scan"
lw_expect_eq "$(field error)" scan-failed
echo ok

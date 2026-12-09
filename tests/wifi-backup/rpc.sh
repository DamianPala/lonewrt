# R109c/R120: rpcd discovers the exec plugin and passes the JSON body via stdin.
. /fw/tests/lib.sh
lw_setup
socket=/tmp/wifi-test.ubus
mkdir -p /var/run/ubus
/sbin/ubusd -s "$socket" >"$T/ubusd" 2>&1 &
ubusd_pid=$!
trap 'kill "$ubusd_pid" ${rpcd_pid:-} 2>/dev/null || :' EXIT
for n in 1 2 3 4 5; do
    [ ! -S "$socket" ] || break
    sleep 1
done
[ -S "$socket" ] || { cat "$T/ubusd"; lw_fail "ubusd did not open its socket"; }
/sbin/rpcd -s "$socket" >"$T/rpcd" 2>&1 &
rpcd_pid=$!
for n in 1 2 3 4 5; do
    if /bin/ubus -s "$socket" list lw-wifi-backup 2>/dev/null | grep -qx lw-wifi-backup; then break; fi
    sleep 1
done
# This client also keeps the canary out of its argv.
ubus_request() {
    ucode -e '
        import { connect } from "ubus";
        import { stdin } from "fs";
        const bus = connect(ARGV[0]);
        print(sprintf("%J\n", bus.call("lw-wifi-backup", ARGV[1], json(stdin.read("all")))));
    ' "$socket" "$1"
}
add_error() {
    printf '%s\n' "$1" | ubus_request add >"$T/rejected"
    lw_expect_eq "$(jsonfilter -i "$T/rejected" -e '@.error')" "$2"
}
add_error '{"ssid_hex":"4e6574002d32","security":"open"}' invalid-name
add_error '{"ssid_hex":"4e6574xx","security":"open"}' invalid-name
add_error '{"ssid_hex":"4e6574","security":"psk","password_hex":"6162636465666768005a"}' \
    password-characters
add_error '{"ssid_hex":"4e6574","security":"psk","password_hex":"6162636465666768f"}' \
    password-characters
add_error '{"name":"Net\u0000-2","security":"psk","password":"abcdefgh\u0000Z"}' invalid-request
[ ! -e /etc/lw-wifi-backup/networks.json ] || lw_fail 'a refused RPC wrote the list'

# Encode as the page will before calling ubus.
ssid=525043206ec3a974776f726b
canary_hex=53796e7468657469632d43616e61727921
printf '{"ssid_hex":"%s","security":"sae","password_hex":"%s"}\n' "$ssid" "$canary_hex" |
    ubus_request add >"$T/rpc-add"
lw_expect_eq "$(jsonfilter -i "$T/rpc-add" -e '@.ok')" true
printf '%s\n' '{}' | ubus_request read >"$T/rpc-read"
lw_expect_eq "$(jsonfilter -i "$T/rpc-read" -e '@.networks[0].name')" 'RPC nétwork'
lw_expect_eq "$(jsonfilter -i /etc/lw-wifi-backup/networks.json -e '@[0].password')" \
    'Synthetic-Canary!'
for output in rpc-add rpc-read rpcd ubusd syslog; do
    lw_expect_no_grep "$T/$output" 'Synthetic-Canary!'
    lw_expect_no_grep "$T/$output" "$canary_hex"
done

# R118f, R118e: `edit` changes the password through rpcd as `add` saved it, hex only; the page's answers hold neither
second_hex=$(printf '%s' 'Second-Synthetic-9' | hexdump -ve '1/1 "%02x"')
printf '{"ssid_hex":"%s","password_hex":"%s"}\n' "$ssid" "$second_hex" | ubus_request edit >"$T/rpc-edit"
lw_expect_eq "$(jsonfilter -i "$T/rpc-edit" -e '@.ok')" true
lw_expect_eq "$(jsonfilter -i /etc/lw-wifi-backup/networks.json -e '@[0].password')" 'Second-Synthetic-9'
lw_expect_eq "$(jsonfilter -i /etc/lw-wifi-backup/networks.json -e '@[0].security')" sae "the security stays"
printf '{"ssid_hex":"%s","password_hex":"%s"}\n' "$ssid" "$(printf short | hexdump -ve '1/1 "%02x"')" | ubus_request edit >"$T/rpc-edit-bad"
lw_expect_eq "$(jsonfilter -i "$T/rpc-edit-bad" -e '@.error')" password-length
printf '%s\n' '{}' | ubus_request read >"$T/rpc-read2"
for output in rpc-edit rpc-edit-bad rpc-read2 rpcd ubusd syslog; do
    lw_expect_no_grep "$T/$output" 'Synthetic-Canary!'
    lw_expect_no_grep "$T/$output" 'Second-Synthetic-9'
    lw_expect_no_grep "$T/$output" "$second_hex"
done
lw_expect_no_grep /etc/lw-wifi-backup/networks.json 'Synthetic-Canary!'
echo ok

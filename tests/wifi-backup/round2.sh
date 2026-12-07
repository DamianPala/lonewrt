# Exercise each withdrawal, routing and deadline regression with fresh state.
set -eu
for item in 2 3 6 8 1 4 5 7 9 r3-source r3-cell-dns r3-hotplug r3-list-lock r3-outcome; do
    echo "B2 review item $item"
    /bin/sh /fw/tests/wifi-backup/lifecycle.sh "$item"
    /usr/sbin/lw-wifi-backup boot-clean >/dev/null
    rm -f /etc/lw-wifi-backup/networks.json
    if uci -q get network.wg0 >/dev/null; then
        uci -q delete network.wg0
        uci commit network
    fi
    for path in "$LW_TEST/b2" "$LW_TEST/wifi-scan" /var/run/lw-wifi-backup; do
        [ ! -d "$path" ] || rm -r "$path"
    done
done

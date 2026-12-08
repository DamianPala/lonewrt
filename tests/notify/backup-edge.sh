# R127a: while a backup network is in use the 2G message (R40c) is not sent; after the router leaves
# the backup network in automatic mode R40c applies as usual, once. With the switch off (R37c) nothing
# changes: no 2G message in either case.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''
passes 2

hex_of() { printf '%s' "$1" | hexdump -v -e '/1 "%02x"'; }
# edge_status RADIO [backup NAME DOWN]: the repair's status in automatic mode, online on EDGE
edge_status() {
    printf 'time=%s\nresult=online\nnetwork=EDGE\nradio=%s\n' "$(cat "$T/wall")" "$1" >/tmp/lw-link.status
    [ "${2:-}" != backup ] ||
        printf 'backup=%s\nbackup_since=%s\ndown_since=%s\ndown_ntp=1\n' "$(hex_of "$3")" \
            "$(cat "$T/wall")" "$4" >>/tmp/lw-link.status
}
rec_state() {
    printf 'cycles=%s\nreboots=%s\nclass=hang\npassive=0\nuptime=900\n' "$1" "$2" >/etc/wwan-recover.state
}
count() { grep -l "$1" "$G"/sent/*.text 2>/dev/null | wc -l | tr -d ' '; }

wall_set '2026-11-07 14:20'
start=$(cat "$T/wall")
rec_state 2 0
rec_open "$start"
pass
: >/tmp/lw-edge
# the router is on EDGE and has joined a backup network: the backup message only
edge_status 2g backup 'Cafe Wi-Fi' "$start"
passes 4
lw_expect_eq "$(count 'Internet via backup Wi-Fi')" 1 "the backup message"
lw_expect_eq "$(count 'switched to 2G backup')" 0 "no 2G message while a backup network is in use"
if grep -q '^edge=' /etc/lw-notify/outage-sent 2>/dev/null; then lw_fail "the 2G mark was written while the network was in use"; fi

# the router leaves the backup network and EDGE goes on: R40c applies, once
edge_status 2g
passes 3
lw_expect_eq "$(count 'switched to 2G backup')" 1 "the 2G message after leaving the backup network"
lw_expect_grep /etc/lw-notify/outage-sent "^edge=$start$"
passes 3
lw_expect_eq "$(count 'switched to 2G backup')" 1 "the 2G message once"
lw_expect_eq "$(count 'Internet via backup Wi-Fi')" 1 "no second backup message"

# the radio variants are held back too, and come after the leave
rm -f /etc/lw-notify/outage-sent
rm -r -f /tmp/lw-notify
lw_reboot_sim 90
ntp_on
passes 3
n=$(sent)
: >/tmp/lw-edge
edge_status lte backup 'Cafe Wi-Fi' "$start"
passes 3
lw_expect_eq "$(sent)" $((n + 1)) "only the backup message while in use, radio lte"
edge_status lte
passes 3
lw_expect_eq "$(sent)" $((n + 2)) "the 4G backup message after leaving"
expect_last 'Internet works (4G in 2G backup mode)'

# the switch off: no 2G message before or after
rm -f /etc/lw-notify/outage-sent
rm -r -f /tmp/lw-notify
lw_reboot_sim 90
ntp_on
passes 3
: >/etc/lw-notify/no-2g
: >/tmp/lw-edge
n=$(sent)
edge_status 2g backup 'Cafe Wi-Fi' "$start"
passes 3
edge_status 2g
passes 3
lw_expect_eq "$(sent)" $((n + 1)) "with the 2G switch off only the backup message goes"
expect_all_html
echo ok

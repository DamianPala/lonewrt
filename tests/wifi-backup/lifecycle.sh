# R120, R122a/b, R123, R124, R131a: root-only lifecycle through the real UCI and ucode.
. /fw/tests/lib.sh
lw_setup

b=$T/b2
mkdir -p "$b/bin" "$T/wifi-scan" /var/run
for name in wifi iw ip ifstatus logread ping sleep wg nft flock ucode; do
    cp /fw/tests/wifi-backup/fixtures/b2/command "$b/bin/$name"
    chmod +x "$b/bin/$name"
done
cp /fw/tests/wifi-backup/fixtures/b2/command /etc/init.d/dnsmasq
chmod +x /etc/init.d/dnsmasq
export PATH="$b/bin:$PATH"

cat >/etc/config/wireless <<'UCI'
config wifi-device 'radio0'
    option band '2g'
    option htmode 'HT40+'
    option channel '11'
UCI
cat >/etc/config/dhcp <<'UCI'
config dnsmasq 'main'
    option resolvfile '/tmp/original-resolv'
    list server '192.0.2.17'
UCI
printf '%s\n' '{"radio0":{"pending":false,"interfaces":[{"ifname":"test-ap","config":{"mode":"ap"}}]}}'     >"$T/wifi-scan/status"
cat >"$T/wifi-scan/1" <<'JSON'
{"results":[{"ssid":"Saved","channel":8,"signal":-61,"encryption":{"enabled":true,"wpa":[2],"authentication":["psk"],"ciphers":["ccmp"]}}]}
JSON
cp "$T/wifi-scan/1" "$b/scan"
canary="MadeUp-'Key\\Test"
hex=$(printf '%s' "$canary" | hexdump -ve '1/1 "%02x"')
# R120, R118f: the network is saved with a first password and changed through the page's edit call to the one
# the rest of the test tries with; the first one must be nowhere after the change
canary_old="First-MadeUp-Key-0"
old_hex=$(printf '%s' "$canary_old" | hexdump -ve '1/1 "%02x"')
save_network() {
    printf '{"ssid_hex":"5361766564","security":"psk","password_hex":"%s"}\n' "$hex" |
        /usr/libexec/lw-wifi-backup-action add >/dev/null
}
save_network_then_edit() {
    printf '{"ssid_hex":"5361766564","security":"psk","password_hex":"%s"}\n' "$old_hex" |
        /usr/libexec/lw-wifi-backup-action add >/dev/null
    printf '{"ssid_hex":"5361766564","password_hex":"%s"}\n' "$hex" |
        /usr/libexec/lw-wifi-backup-action edit >"$T/page-edit"
    lw_expect_eq "$(jsonfilter -i "$T/page-edit" -e '@.ok')" true "the edit call"
    /usr/libexec/lw-wifi-backup-action read >"$T/page-read"
}
ctl=/usr/sbin/lw-wifi-backup
run=/var/run/lw-wifi-backup
lw_expect_eq "$("$ctl" boot-clean)" ''
[ ! -e "$run" ] || lw_fail 'empty boot created lifecycle state'
save_network_then_edit
outcome() { jsonfilter -i "$run/outcomes.json" -e '@.outcomes["5361766564"]'; }
read_outcome() {
    /usr/libexec/lw-wifi-backup-action read | jsonfilter -e '@.networks[0].outcome'
}
lw_expect_eq "$(read_outcome)" 'Not tried yet'
scenario() {
    echo "$1" >"$b/case"
    rm -f "$b/wifi" "$T/wifi-scan/calls"
    rc=0
    "$ctl" try "${3:-90}" >>"$b/stdout" 2>>"$b/stderr" || rc=$?
    lw_expect_eq "$rc" "${4:-1}"
    lw_expect_eq "$(outcome)" "$2"
}
clean() {
    ! uci -q get wireless.lwbackup >/dev/null || lw_fail 'station left behind'
    ! uci -q get network.lwbackup >/dev/null || lw_fail 'backup DHCP interface left behind'
    lw_expect_eq "$(uci get wireless.radio0.htmode)" HT40+
    lw_expect_eq "$(uci get dhcp.main.resolvfile)" /tmp/original-resolv
    lw_expect_eq "$(uci get dhcp.main.server)" 192.0.2.17
    [ ! -e "$b/default" ] || lw_fail 'backup default still selected'
    [ ! -e /tmp/resolv.conf.d/lw-wifi-backup.conf ] && [ ! -e /var/run/wpa-supplicant-lwbackup0.conf ] &&
        [ ! -e /var/run/wpa-supplicant-lwbackup0.conf.prev ] || lw_fail 'RAM files left behind'
}
no_live_child() {
    local pid
    pid=$(cat "$1")
    [ ! -r "/proc/$pid/stat" ] ||
        [ "$(awk '{print $3}' "/proc/$pid/stat")" = Z ] || lw_fail 'timed command descendant survived'
}
# Run each round-two regression against the same initial association and lease.
round_two() {
    local item="$1" rc=0
    if [ "$item" = 8 ]; then
        uci set network.wg0=interface
        uci set network.wg0.listen_port=51820
        uci commit network
    fi
    scenario good 'In use' 90 0
    case "$item" in
        1) ! uci -q get wireless.lwbackup.disable_ht40 >/dev/null ||
                lw_fail 'station depends on an option absent from the stock schema'
            "$ctl" leave; clean ;;
        2) touch "$b/late-supplicant"
            "$ctl" leave; clean
            printf '%s\n' "$canary" >"$run/uci/wireless"
            "$ctl" leave
            [ ! -e "$run/uci/wireless" ] || lw_fail 'private UCI delta survived withdrawal' ;;
        3) touch "$b/kill-leave"
            sh -c 'echo "$$" >"$1"; exec "$2" leave' sh "$b/leave-pid" "$ctl" || rc=$?
            [ "$rc" -ne 0 ] || lw_fail 'leave was not interrupted'
            lw_expect_eq "$("$ctl" status)" ''
            scenario good 'In use' 90 0
            [ -e "$b/default" ] || lw_fail 'try reused interrupted promotion'
            touch "$b/leak-table"
            rc=0
            "$ctl" leave || rc=$?
            lw_expect_eq "$rc" 2
            [ -e "$run/withdrawing" ] || lw_fail 'lingering table was reported as withdrawn'
            rm "$b/leak-table"
            "$ctl" leave; clean ;;
        4) "$ctl" leave
            scenario lease-lost 'No internet' ;;
        5) . /usr/lib/lw/common.sh
            . /usr/lib/lw/wifi-backup.sh
            . /usr/lib/lw/probe.sh
            LW_P_DNS=192.0.2.53 LW_P_DEV4=wwan0
            touch "$b/dns-delete-error"
            lw_wifi_backup_with_cell_dns true || :
            rm "$b/dns-delete-error"
            lw_wifi_backup_with_cell_dns sh -c '
                test -f "$1/pin" && ip -4 route get 192.0.2.53 | grep -q "dev wwan0"
            ' sh "$b"
            [ ! -e "$b/pin" ] || lw_fail 'orphaned pin survived the next query'
            grep -q '192.0.2.53/32 via 192.0.2.1 dev wwan0 .*table main proto 242' "$b/ip" ||
                lw_fail 'main-table pin was not installed' ;;
        6) touch "$b/dns-error"
            "$ctl" leave || rc=$?
            lw_expect_eq "$rc" 2
            [ -s /tmp/resolv.conf.d/lw-wifi-backup.conf ] ||
                lw_fail 'old dnsmasq lost its resolver file'
            rm "$b/dns-error"
            "$ctl" leave
            lw_expect_eq "$(readlink /tmp/resolv.conf)" /tmp/original-resolv
            lw_expect_eq "$(grep -c '^reload$' "$b/dnsmasq")" 3
            clean ;;
        7) echo renew >"$b/case"
            ACTION=ifupdate INTERFACE=lwbackup IFUPDATE_DATA=1 /bin/sh /etc/hotplug.d/iface/90-lw-lan6
            for tick in 1 2 3 4 5 6 7 8 9 10; do
                grep -qx 'nameserver 192.168.8.2' /tmp/resolv.conf.d/lw-wifi-backup.conf && break
                /bin/sleep 1
            done
            lw_expect_eq "$(cat /tmp/resolv.conf.d/lw-wifi-backup.conf)" 'nameserver 192.168.8.2'
            "$ctl" leave; clean ;;
        8) grep -q 'rule add.*ipproto udp sport 51820.*table 184' "$b/ip" ||
                lw_fail 'WireGuard outer UDP still follows the modem host route'
            grep -q 'rule add.*fwmark 0x80000/0xff0000.*table 184' "$b/ip" ||
                lw_fail 'marked Tailscale traffic still follows the modem'
            grep -qx 'elements = { 51820 }' "$run/wg-port-active.nft" ||
                lw_fail 'the configured incoming WireGuard port was not enabled'
            grep -q 'add element inet fw4 lw_backup_wg_ports { 51820 }' "$b/nft" ||
                lw_fail 'the live firewall missed the new port'
            "$ctl" leave
            [ ! -e "$run/wg-port-active.nft" ] &&
                grep -q 'flush set inet fw4 lw_backup_wg_ports' "$b/nft" ||
                lw_fail 'the ingress exception survived return'
            [ ! -e "$b/tunnel-rules" ] || lw_fail 'backup tunnel rules survived return'
            ! grep -q 'route del.*198.51.100.45' "$b/ip" || lw_fail 'stock endpoint route was deleted' ;;
        9) "$ctl" leave
            rm -f "$T/wifi-scan/calls"
            touch "$T/wifi-scan/hang"
            LW_UPTIME_FILE=/proc/uptime "$ctl" try 2 || rc=$?
            [ "$rc" -ne 0 ] && [ -s "$T/wifi-scan/hang-pid" ] || lw_fail 'scan deadline was not exercised'
            no_live_child "$T/wifi-scan/hang-pid"
            rm -f "$T/wifi-scan/hang"
            scenario good 'In use' 90 0
            touch "$b/hang-cleanup"
            rc=0
            LW_UPTIME_FILE=/proc/uptime "$ctl" leave || rc=$?
            lw_expect_eq "$rc" 2
            no_live_child "$b/cleanup-pid"
            rm -f "$b/hang-cleanup"
            "$ctl" leave; clean ;;
    esac
}
round_three() {
    local rc=0 started elapsed
    case "$1" in
        source)
            scenario simultaneous 'No internet'
            lw_expect_eq "$(cat "$b/cell-pings")" 'backup-live:cellular backup-lost:cellular '
            ;;
        cell-dns)
            scenario good 'In use' 90 0
            . /usr/lib/lw/common.sh
            . /usr/lib/lw/wifi-backup.sh
            . /usr/lib/lw/probe.sh
            LW_P_DNS=127.0.0.1 LW_P_DEV4=wwan0
            lw_wifi_backup_with_cell_dns sh -c 'kill -KILL "$PPID"' || :
            [ -e "$b/pin" ] || lw_fail 'SIGKILL did not exercise orphan recovery'
            /usr/sbin/dnsmasq --no-daemon --conf-file=/dev/null --no-resolv --no-hosts \
                --user=root --port=53539 --listen-address=127.0.0.1 --bind-interfaces \
                --address=/example.test/192.0.2.200 >"$b/test-dnsmasq" 2>&1 &
            server=$!
            trap 'kill "$server" 2>/dev/null || :' EXIT
            /bin/sleep 1
            lw_wifi_backup_with_cell_dns sh -c '
                test -f "$1/pin" || exit 3
                exec timeout 2 /bin/busybox nslookup -type=A example.test "$2:53539"
            ' sh "$b" "$LW_P_DNS" >"$b/real-dns" 2>&1 || { cat "$b/test-dnsmasq" "$b/real-dns"; exit 1; }
            grep -q '192.0.2.200' "$b/real-dns" || lw_fail 'real BusyBox DNS answer missing'
            kill "$server"
            wait "$server" || :
            trap - EXIT
            [ ! -e "$b/pin" ] || lw_fail 'failed query left its route installed'
            ;;
        hotplug)
            scenario good 'In use' 90 0
            mkdir -p /var/lock
            echo renew >"$b/case"
            started=$(date +%s)
            (
                flock -n 9
                ACTION=ifupdate INTERFACE=lwbackup /bin/sh /etc/hotplug.d/iface/90-lw-lan6
                for event in ifup ifdown; do
                    ACTION=$event INTERFACE=wwan /bin/sh /etc/hotplug.d/iface/90-lw-lan6
                    printf '%s\n' "$event" >>"$b/cell-events"
                done
            ) 9>>"$run/lifecycle.lock"
            elapsed=$(($(date +%s) - started))
            [ "$elapsed" -lt 3 ] || lw_fail 'backup lock blocked the next cellular event'
            lw_expect_eq "$(tr '\n' ' ' <"$b/cell-events")" 'ifup ifdown '
            for tick in 1 2 3; do
                grep -qx 'nameserver 192.168.8.2' /tmp/resolv.conf.d/lw-wifi-backup.conf && break
                /bin/sleep 1
            done
            lw_expect_eq "$(cat /tmp/resolv.conf.d/lw-wifi-backup.conf)" 'nameserver 192.168.8.2'
            ;;
        list-lock)
            touch "$b/track-flock"
            (
                /bin/busybox flock -n 9
                LW_UPTIME_FILE=/proc/uptime "$ctl" try 2 || rc=$?
                lw_expect_eq "$rc" 2
                [ -s "$b/flock-pid" ] || lw_fail 'list wait was not exercised'
                no_live_child "$b/flock-pid"
            ) 9>>"$run/list.lock"
            ;;
        outcome)
            touch "$b/hang-outcome"
            started=$(date +%s)
            scenario timeout 'Trying now' 9 2
            elapsed=$(($(date +%s) - started))
            [ "$elapsed" -lt 4 ] || lw_fail 'outcome writer ran past the reserved slot'
            no_live_child "$b/outcome-pid"
            rm "$b/hang-outcome"
            lw_uptime_set 1000
            echo 1008 >"$b/reserve-time"
            scenario timeout 'Could not connect' 9
            lw_expect_eq "$(cut -d. -f1 "$LW_UPTIME_FILE")" 1008
            ;;
    esac
}
ln -sf /tmp/original-resolv /tmp/resolv.conf
if [ "$#" -gt 0 ]; then
    case "$1" in
        r3-*) round_three "${1#r3-}" ;;
        *) round_two "$1" ;;
    esac
    exit
fi
lw_expect_eq "$(id -u)" 0
for item in 2 3; do cp "$b/scan" "$T/wifi-scan/$item"; done
empty='{"results":[]}'
for item in 1 2 3; do printf '%s\n' "$empty" >"$T/wifi-scan/$item"; done
scenario absent 'Not in range'
sed 's/-61/-81/' "$b/scan" >"$T/wifi-scan/1"
scenario weak 'Too weak'
cp "$b/scan" "$T/wifi-scan/1"
scenario wrong 'Wrong password'
# R122d: the try's syslog line gives the scan's signal; wb_lease still found its marker in that line, or
# the wrong key above would not have been seen
lw_expect_grep "$T/syslog" '^[0-9]* lw-wifi-backup: backup attempt [0-9]* [0-9]* 5361766564, signal -61 dBm$'
lw_expect_eq "$(cat "$b/during")" 'Trying now'
clean
# R122a, D430: the worker publishes the outcome under the token of the password it read, so the page shows it
# until the password is changed, and an edit (here to the same text, which is still a change) takes it away
lw_expect_eq "$(read_outcome)" 'Wrong password' "the worker's outcome shows on the page"
printf '{"ssid_hex":"5361766564","password_hex":"%s"}\n' "$hex" | /usr/libexec/lw-wifi-backup-action edit >/dev/null
lw_expect_eq "$(read_outcome)" 'Not tried yet' "an edit takes the outcome away"
# the worker passes the token it read with the password: an edit saved during the try hides the old password's outcome
touch "$b/edit-during"
scenario wrong 'Wrong password'
rm -f "$b/edit-during"
clean
lw_expect_eq "$(read_outcome)" 'Not tried yet' "the outcome of a try that read the password before an edit"
lw_uptime_set 1000
scenario timeout 'Could not connect'
[ "$(cut -d. -f1 "$LW_UPTIME_FILE")" -le 1030 ] || lw_fail 'try exceeded 30 s'
lw_uptime_set 1000
scenario timeout 'Could not connect' 8
[ "$(cut -d. -f1 "$LW_UPTIME_FILE")" -le 1008 ] || lw_fail 'cycle exceeded deadline'
scenario overlap 'Same address range as this router'
scenario offline 'No internet'
scenario silent 'No internet'
scenario empty200 'Needs a sign-in page'
scenario redirect 'Needs a sign-in page'
scenario body 'Needs a sign-in page'
scenario good 'In use' 90 0
[ -e "$b/default" ] || lw_fail 'backup default was not selected'
lw_expect_eq "$(cat /tmp/resolv.conf.d/lw-wifi-backup.conf)" 'nameserver 192.168.8.1'
lw_expect_eq "$(uci get wireless.lwbackup.ssid)" Saved
lw_expect_eq "$(uci get wireless.lwbackup.key)" "$canary"
lw_expect_eq "$(uci get wireless.radio0.htmode)" HT20
lw_expect_eq "$(uci get network.lwbackup.iface6rd)" 0
grep -q 'rule add pref 10840 iif lo from 192.168.8.131/32 table 184' "$b/ip" || lw_fail 'trial rule also matches forwarded packets'
lw_expect_eq "$("$ctl" status)" 5361766564
. /usr/lib/lw/wifi-backup.sh
. /usr/lib/lw/common.sh
. /usr/lib/lw/probe.sh
LW_P_DNS=192.0.2.53 LW_P_DEV4=wwan0
lw_wifi_backup_with_cell_dns test -f "$b/pin"
[ ! -e "$b/pin" ] || lw_fail 'DNS pin survived success'
! lw_wifi_backup_with_cell_dns false || lw_fail 'DNS callback failure lost'
[ ! -e "$b/pin" ] || lw_fail 'DNS pin survived callback failure'
touch "$b/wrong-pin-path"
! lw_wifi_backup_with_cell_dns true || lw_fail 'query ran without a cellular path'
[ ! -e "$b/pin" ] || lw_fail 'DNS pin survived route gate failure'
rm "$b/wrong-pin-path"
echo apdown >"$b/case"
printf '%s\n' '{"ssid_hex":"5361766564"}' | /usr/libexec/lw-wifi-backup-action remove >/dev/null
lw_expect_eq "$(cat "$run/remove-requested")" 5361766564
# R131g: a Back to 4G whose leave failed is over once any leave succeeds (here the removal's)
: >"$run/back-requested"

"$ctl" leave >>"$b/stdout"
# the removed network's leave ends its use, and its name leaves the record with it
lw_expect_eq "$(jsonfilter -i "$run/outcomes.json" -e '@.active')" ''
lw_expect_eq "$(outcome)" ''
grep -qx 'up radio0' "$b/wifi" || lw_fail 'AP fallback was not run'
[ ! -e "$run/remove-requested" ] || lw_fail 'removal marker was not consumed'
[ ! -e "$run/back-requested" ] || lw_fail 'a pending Back to 4G outlived the leave'
clean
(
    flock -n 9
    ACTION=ifup INTERFACE=wg0 /bin/sh /etc/hotplug.d/iface/90-lw-lan6
    ACTION=ifupdate INTERFACE=lwbackup /bin/sh /etc/hotplug.d/iface/90-lw-lan6
) 9>>"$run/lifecycle.lock"
! grep -q 'Could not update' "$T/syslog" || lw_fail 'idle backup hotplug waited for the lifecycle lock'
save_network
scenario good 'In use' 90 0
mv "$run" "$T/pre-cut"
"$ctl" boot-clean >>"$b/stdout"
clean
grep -q 'rule del.*table 184' "$b/ip" || lw_fail 'promotion rule not removed'

# R131j: `test` tries the one network under R122 and R122a, records the outcome and leaves in every case:
# nothing in use, no backup default, the station gone, the list's words only
testrun() {
    echo "$1" >"$b/case"
    rm -f "$b/wifi" "$T/wifi-scan/calls"
    rc=0
    "$ctl" test 5361766564 "${3:-60}" >>"$b/stdout" 2>>"$b/stderr" || rc=$?
    lw_expect_eq "$rc" 0 "test $1: exit"
    lw_expect_eq "$(outcome)" "$2" "test $1: outcome"
    lw_expect_eq "$("$ctl" status)" '' "test $1: nothing in use"
    clean
}
cp "$b/scan" "$T/wifi-scan/1"
testrun good 'Test passed'
lw_expect_eq "$(cat "$T/wifi-scan/calls")" 1 "test: one scan"
[ ! -e "$run/hotplug-active" ] || lw_fail 'a test left the backup marked in use'
testrun wrong 'Wrong password'
testrun offline 'No internet'
testrun overlap 'Same address range as this router'
printf '%s\n' "$empty" >"$T/wifi-scan/1"
testrun absent 'Not in range'
cp "$b/scan" "$T/wifi-scan/1"
# a network that is not in the list is no test
rc=0
"$ctl" test 4f74686572 60 >/dev/null 2>&1 || rc=$?
lw_expect_eq "$rc" 4 "test: a network that is not saved"
# a network in use refuses it (the page does not offer it; the lifecycle does not trust the page)
scenario good 'In use' 90 0
rc=0
"$ctl" test 5361766564 60 >/dev/null 2>&1 || rc=$?
lw_expect_eq "$rc" 5 "test: while a network is in use"
lw_expect_eq "$("$ctl" status)" 5361766564 "test: the network in use stays"
"$ctl" leave >/dev/null
clean
# the hostile seconds are refused
rc=0
"$ctl" test 5361766564 9999 >/dev/null 2>&1 || rc=$?
[ "$rc" -ne 0 ] || lw_fail "test: 9999 s accepted"
# R124, D426: a join and a leave ask odhcpd to reload the LAN's IPv6 (withdrawn while a backup network is in
# use); a test joins nothing for the LAN and asks for nothing; the mark of the call stays until it worked
export LW_LAN6_INIT=/fw/tests/linkwatch/stubs/lan6-init
# lan6_calls N: the count of reloads, once it is N (the call is detached, so it is waited for)
lan6_calls() {
    _i=0
    while [ "$(grep -c 'reload lan6' "$T/lan6-calls" || :)" -lt "$1" ] && [ "$_i" -lt 8 ]; do
        sleep 1
        _i=$((_i + 1))
    done
    sleep 1
    grep -c 'reload lan6' "$T/lan6-calls" || :
}
: >"$T/lan6-calls"
testrun good 'Test passed'
lw_expect_eq "$(lan6_calls 0)" 0 "test: no reload of the LAN's IPv6"
scenario good 'In use' 90 0
lw_expect_eq "$(lan6_calls 1)" 1 "join: one reload"
"$ctl" leave >/dev/null
lw_expect_eq "$(lan6_calls 2)" 2 "leave: one reload"
lw_expect_eq "$(lan6_calls 2)" 2 "leave: settled"
[ ! -e "$run/lan6-owed" ] || lw_fail "the mark stays after a reload that worked"
touch "$T/lan6-fail"
scenario good 'In use' 90 0
lw_expect_eq "$(lan6_calls 3)" 3 "join: a reload that fails"
[ -e "$run/lan6-owed" ] || lw_fail "no mark after a failed reload"
rm -f "$T/lan6-fail"
"$ctl" leave >/dev/null
lw_expect_eq "$(lan6_calls 4)" 4 "leave: the reload after the failed one"
[ ! -e "$run/lan6-owed" ] || lw_fail "the leave's reload did not clear the mark"
clean
# the lock: a taken lifecycle lock is busy
(
    flock -n 9
    rc=0
    busy=$("$ctl" test 5361766564 60) || rc=$?
    lw_expect_eq "$rc|$busy" "3|busy" "test: lock taken"
) 9>"$run/lifecycle.lock"
(
    flock -n 9
    rc=0
    busy=$("$ctl" try 90) || rc=$?
    lw_expect_eq "$rc" 3
    lw_expect_eq "$busy" busy
) 9>"$run/lifecycle.lock"
! grep -rF -- "$canary" "$b" "$T/syslog" "$run" /var/run /etc/config/wireless ||
    lw_fail 'password leaked'
# R120, R118f: the first password is nowhere after the change: not in the list, the logs, the run directory, the UCI
# files, the answers of the page, nor in the support bundle; the current one is not in the page's answers or the bundle
for answer in page-edit page-read; do
    lw_expect_no_grep "$T/$answer" "$canary_old"
    lw_expect_no_grep "$T/$answer" "$canary"
done
/usr/libexec/lw-wifi-backup-action read >"$T/page-read-end"
lw_expect_no_grep "$T/page-read-end" "$canary"
lw_expect_no_grep "$T/page-read-end" "$canary_old"
! grep -rqF -- "$canary_old" "$b" "$T" /var/run /etc /tmp /root 2>/dev/null || lw_fail 'the first password is still somewhere after the change'
# the support bundle (R116b) built from the log the run wrote
cp "$T/syslog" "$T/syslog.run"
. /fw/tests/luci/loghistory.inc
lh_world
sed -n 's/^\([0-9]*\) \(lw-[a-z-]*\): /Sat Dec  5 10:30:00 2026 daemon.notice \2: /p' "$T/syslog.run" >"$L"
grep -q 'lw-wifi-backup' "$L" || lw_fail 'no line of the backup run went into the log of the bundle test'
"$ACT" bundle >"$T/bundle.gz" 2>"$T/bundle.err" || lw_fail "the support bundle was not built: $(cat "$T/bundle.err")"
mkdir -p "$T/bundle"
zcat "$T/bundle.gz" | tar -xf - -C "$T/bundle"
! grep -rqF -- "$canary_old" "$T/bundle" || lw_fail 'the first password is in the support bundle'
! grep -rqF -- "$canary" "$T/bundle" || lw_fail 'the password is in the support bundle'
echo ok

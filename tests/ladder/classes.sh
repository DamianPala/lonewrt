# Class of one offline LTE-only cycle (R18, R18c, R21d): order sim, account, hang, unknown; the
# NETDEV WATCHDOG baseline counts only this boot, also across a log rotation; no DNS server in the
# lease means no DNS answer; an AT+CPIN? without a SIM answer is not sim, a CME error in words is.
# shellcheck source=tests/ladder/ladder.inc
. /fw/tests/ladder/ladder.inc

# the shape of a line in logread and in /root/openwrt.log: 24-character date, facility.level, tag
WD="Mon Nov  9 10:00:18 2026 kern.err kernel: [  123.456789] NETDEV WATCHDOG: wwan0 (qmi_wwan): transmit queue 0 timed out"
LEASE=$T/ifstatus/wwan_4.json

# fresh: a new boot well past the grace, no failure, nothing sent, LTE dead, operator DNS answering.
fresh() {
    boot_sim 1000
    rm -f "$STATE" /etc/lw-link.outage "$T/at"/*
    : >/root/openwrt.log
    rm -f /root/openwrt.log.old
    printf '{"up":true,"dns-server":["192.0.2.53"]}\n' >"$LEASE"
    lw_net down down
    lw_dns up down
    echo 0 >"$T/net/txbump"
}

# class_after N: run N cycles and print the class in the state.
class_after() {
    runs "$1"
    state_get class
}

fresh
lw_expect_eq "$(class_after 1)" account "DNS answers, no watchdog"

fresh
yes "$WD" | head -n 5 >>/root/openwrt.log
lw_expect_eq "$(class_after 1)" account "watchdogs only from an earlier boot"

fresh
echo "$WD" | tee -a /root/openwrt.log >>"$T/logread"
lw_expect_eq "$(class_after 1)" hang "watchdog this boot before the first run"

fresh
lw_dns down down
echo 4 >"$T/net/txbump"
lw_expect_eq "$(class_after 1)" unknown "traffic out, DNS silent"
echo "$WD" | tee -a /root/openwrt.log >>"$T/logread"
lw_dns up down
lw_expect_eq "$(class_after 1)" hang "watchdog added this boot beats a DNS answer"

fresh
yes "$WD" | head -n 5 >>/root/openwrt.log
lw_dns down down
echo 4 >"$T/net/txbump"
lw_expect_eq "$(class_after 1)" unknown "before rotation"
mv /root/openwrt.log /root/openwrt.log.old
echo "$WD" >/root/openwrt.log
lw_dns up down
lw_expect_eq "$(class_after 1)" hang "watchdog in the log after rotation"

fresh
yes "$WD" | head -n 3 >>/root/openwrt.log
lw_dns down down
echo 4 >"$T/net/txbump"
runs 1
mv /root/openwrt.log /root/openwrt.log.old
echo "daemon.notice netifd: wwan is up" >/root/openwrt.log
lw_dns up down
lw_expect_eq "$(class_after 1)" account "rotation without a new watchdog"

fresh
printf '{"up":true,"dns-server":[]}\n' >"$LEASE"
echo 4 >"$T/net/txbump"
lw_expect_eq "$(class_after 1)" unknown "no DNS server in the lease"
echo 0 >"$T/net/txbump"
lw_expect_eq "$(class_after 1)" hang "fewer than 2 packets sent, pings included"

fresh
lw_dns down down
echo 1 >"$T/net/txbump"
lw_expect_eq "$(class_after 1)" unknown "2 pings of 1 packet each count as 2 sent"

fresh
lw_at_override 'AT+CPIN?' '+CPIN: SIM PIN'
lw_expect_eq "$(class_after 1)" sim "SIM PIN beats a DNS answer"

fresh
lw_at_override 'AT+CPIN?' 'SIM not inserted'
lw_expect_eq "$(class_after 1)" sim "SIM not inserted in a response payload"

fresh
lw_at_override 'AT+CPIN?' '+CME ERROR: SIM not inserted'
lw_expect_eq "$(class_after 1)" sim "a pulled SIM answers a CME error line, read with -D"

fresh
lw_at_override 'AT+CPIN?' '+CME ERROR: SIM busy'
lw_expect_eq "$(class_after 1)" account "SIM busy is not sim"

fresh
lw_at_override 'AT+CPIN?' '+CME ERROR: 10'
lw_expect_eq "$(class_after 1)" account "a numeric CME code is not sim"

fresh
lw_at_override 'AT+CPIN?' SILENT
lw_expect_eq "$(class_after 1)" account "silent AT+CPIN? is not sim"

fresh
lw_at_override 'AT+CPIN?' ERROR
lw_expect_eq "$(class_after 1)" account "bare ERROR is not sim"

fresh
lw_at_override 'AT+CPIN?' '+CPIN: SIM PIN'
lw_expect_eq "$(class_after 1)" sim "sim set"
lw_at_override 'AT+CPIN?' '+CPIN: READY'
lw_dns down down
lw_expect_eq "$(class_after 1)" sim "sim sticks to the end of the failure"

# R18e: only the kernel's own lines count. A service writes text a LAN user chose (a user name in a
# failed login, a host name) into the same log; such a line, with the words or with the whole kernel
# prefix inside its message, changes no class, in the persistent log or in logread
for fake in \
    "Mon Nov  9 10:00:18 2026 daemon.notice uhttpd[1234]: luci: failed login for NETDEV WATCHDOG from 192.168.1.50" \
    "Mon Nov  9 10:00:18 2026 authpriv.info dropbear[99]: Bad password attempt for 'NETDEV WATCHDOG'" \
    "Mon Nov  9 10:00:18 2026 daemon.info dnsmasq-dhcp[7]: DHCPREQUEST(br-lan) kern.err kernel: NETDEV WATCHDOG" \
    "Mon Nov  9 10:00:18 2026 user.notice kernel: NETDEV WATCHDOG typed by a user"; do
    fresh
    echo "$fake" | tee -a /root/openwrt.log >>"$T/logread"
    lw_expect_eq "$(class_after 1)" account "foreign line in both logs: $fake"
    fresh
    echo "$fake" >>/root/openwrt.log
    lw_expect_eq "$(class_after 1)" account "foreign line only in the persistent log: $fake"
done
# a kernel line next to the foreign ones still counts
fresh
echo "Mon Nov  9 10:00:18 2026 daemon.notice uhttpd[1234]: failed login for NETDEV WATCHDOG" |
    tee -a /root/openwrt.log >>"$T/logread"
echo "$WD" | tee -a /root/openwrt.log >>"$T/logread"
lw_expect_eq "$(class_after 1)" hang "kernel line among foreign lines"
# the day of the month with two digits has the same 24 characters
fresh
echo "Mon Nov 19 10:00:18 2026 kern.warn kernel: [  1.5] NETDEV WATCHDOG: wwan0 (qmi_wwan): transmit queue 0 timed out" |
    tee -a /root/openwrt.log >>"$T/logread"
lw_expect_eq "$(class_after 1)" hang "kernel line with a two-digit day"

check_format
echo ok

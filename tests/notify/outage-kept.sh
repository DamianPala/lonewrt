# D402: stock sysupgrade carries the repair record and the two bot marks, never legacy history or the ladder state.
. /fw/tests/lib.sh
. /fw/tests/notify/helpers.inc
notify_setup ''
lw_net up down
passes 2

wall_set '2026-11-07 10:00'
start=$(cat "$T/wall")
mkdir -p /etc/lw-notify
printf 'state=open\nstart=%s\nntp=1\nedge=1\n' "$start" >/etc/lw-notify/outage
: >/tmp/lw-edge
passes 2
expect_sent 0

rec_open "$start"
echo reboots=1 >/etc/wwan-recover.state
pass
expect_sent 1
expect_last 'Internet slow'

keep() {
    sysupgrade -l >"$T/keep"
    lw_expect_no_grep "$T/keep" '^/etc/lw-notify/outage$'
    for file in /etc/lw-link.outage /etc/lw-notify/outage-sent; do
        lw_expect_grep "$T/keep" "^$file$"
    done
    sysupgrade -b "$T/keep.tar.gz" >/dev/null 2>&1
    rm -f /etc/lw-link.outage /etc/lw-notify/outage-sent /etc/lw-notify/outage /etc/wwan-recover.state
    tar -xzf "$T/keep.tar.gz" -C /
    lw_reboot_sim
    ntp_on
}

keep
lw_expect_no_grep "$T/keep" '^/etc/wwan-recover.state$'
: >/tmp/lw-edge
passes 2
expect_sent 1
expect_last 'Internet slow'
wall_set '2026-11-07 10:12'
rec_close "$start" 1 720
rm -f /etc/wwan-recover.state /tmp/lw-edge
pass
expect_sent 2
expect_last 'Internet back after 12 min'

keep
passes 3
expect_sent 2
expect_last 'Internet back after 12 min'
echo ok

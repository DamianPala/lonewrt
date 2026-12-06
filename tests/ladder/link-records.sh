# R110a, R112, R112a: these records do not need chat or SMS configuration.
. /fw/tests/ladder/ladder.inc

export LW_LINK_WALL="$T/wall" LW_LINK_BOOT_ID="$T/boot_id"
status=/tmp/lw-link.status
record=/etc/lw-link.outage
echo boot-a >"$T/boot_id"
echo 1800000000 >"$T/wall"
mkdir -p /var/state
touch /var/state/dnsmasqsec
flash() {
    find /etc /root -type f -exec ls -li {} + | sort
    find /etc /root -type f -exec md5sum {} + | sort
}
before=$(flash)
lw_net up down
runs 1
lw_expect_grep "$status" '^time=1800000000$'
lw_expect_grep "$status" '^result=online$'
lw_expect_grep "$status" '^network=LTE$'
lw_expect_eq "$(flash)" "$before" 'healthy cycle flash contents'

lw_net down down
runs 1
lw_expect_grep "$status" '^result=offline$'
lw_expect_grep "$status" '^first_offline=1800000000$'
[ ! -e "$record" ] || lw_fail 'record after one cycle'
lw_net up down
runs 1
[ ! -e "$record" ] || lw_fail 'record after a one-cycle outage'

lw_net down down
before_run() { echo $((1800000000 + run * 300)) >"$T/wall"; }
runs 6
lw_expect_grep /etc/lw-link.restart-ready '^cause=selfrepair$'
echo boot-b >"$T/boot_id"
echo $((1800000000 + run * 300 + 360)) >"$T/wall"
sh -c '. /etc/init.d/lw-firstboot; start'
lw_expect_grep /tmp/lw-link.boot '^selfrepair$'
runs 1
boot_sim 1500
echo boot-c >"$T/boot_id"
sh -c '. /etc/init.d/lw-firstboot; start'
lw_expect_grep /tmp/lw-link.boot '^power$'
lw_net up down
mkdir -p /var/state
touch /var/state/dnsmasqsec
runs 1
lw_expect_grep "$record" '^state=closed$'
lw_expect_grep "$record" '^start=1800001200$'
lw_expect_grep "$record" '^restarts=1$'
lw_expect_grep "$record" '^dur=2100$'
previous=$(cat "$record")

lw_net down down
runs 1
lw_net up down
runs 1
lw_expect_eq "$(cat "$record")" "$previous" 'one-cycle blip preserves history'
mkdir -p "$T/bin"
cat >"$T/bin/mv" <<'STUB'
#!/bin/sh
[ "${3:-}" != /etc/lw-link.outage ] || exit 1
exec busybox mv "$@"
STUB
chmod +x "$T/bin/mv"
lw_net down down
runs 1
PATH="$T/bin:$PATH" runs 1
lw_expect_eq "$(cat "$record")" "$previous" 'failed open preserves history'
runs 1
lw_expect_grep "$record" '^state=open$'
lw_net up down
PATH="$T/bin:$PATH" runs 1
lw_expect_grep "$record" '^state=open$'
runs 1
lw_expect_grep "$record" '^state=closed$'

boot_sim 1500
lw_at_override 'AT+CPIN?' '+CPIN: SIM PIN'
lw_net down down
runs 1
lw_expect_grep "$status" '^cpin=[+]CPIN: SIM PIN'
lw_expect_grep "$status" '^network=LTE$'
echo 0,0,0 >"$T/modem/zsnt"
: >/tmp/lw-edge
lw_net down up
runs 1
lw_expect_grep "$status" '^network=EDGE$'
lw_expect_grep "$status" '^result=online$'
echo ok

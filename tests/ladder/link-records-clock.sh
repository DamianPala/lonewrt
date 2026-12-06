# R112, R40b: what the repair writes into the outage record when the clock was or was not right at
# the start and at the end of a failure, and a failure that begins while the previous close could not be
# written; each case on the real wwan-recover. The bot only formats these fields (tests/notify/).
. /fw/tests/ladder/ladder.inc

export LW_LINK_WALL="$T/wall" LW_LINK_BOOT_ID="$T/boot_id"
record=/etc/lw-link.outage
echo boot-a >"$T/boot_id"
ntp_on() { mkdir -p /var/state && touch /var/state/dnsmasqsec; }
# without NTP the wall clock is not real yet (it counts from a stale time), with NTP it is
before_run() {
    if [ -e /var/state/dnsmasqsec ]; then
        echo $((1800000000 + run * 300)) >"$T/wall"
    else
        echo $((86400 + run * 300)) >"$T/wall"
    fi
}
rec() { sed -n "s/^$1=//p" "$record" | head -n 1; }
# fresh: the next case starts from a router with no record, no failure and no clock set
fresh() {
    rm -f "$record" "$STATE" /tmp/lw-link.* /var/state/dnsmasqsec
    lw_net up down
    runs 1
}

# (a) a failure that started without NTP, NTP at the end: the start is counted back from the cycles
fresh
lw_net down down
runs 4
cycles=$(state_get cycles)
ntp_on
lw_net up down
runs 1
end=$((1800000000 + run * 300))
lw_expect_eq "$(rec state)" closed 'a: closed'
lw_expect_eq "$(rec ntp)" 0 'a: ntp at the start'
lw_expect_eq "$(rec start_approx)" 1 'a: start approximate'
lw_expect_eq "$(rec start)" $((end - cycles * 300)) 'a: start counted back from the end'
lw_expect_eq "$(rec dur_approx)" 1 'a: length approximate'
lw_expect_eq "$(rec dur)" $((cycles * 300)) 'a: length from the cycles'

# (b) NTP at the start, a restart on the way (it clears the clock state), no NTP at the end
fresh
ntp_on
lw_net down down
runs 1
first=$((1800000000 + run * 300))
runs 5
lw_expect_eq "$(rec state)" open 'b: open before the restart'
lw_expect_eq "$(rec ntp)" 1 'b: ntp at the start'
runs 1
[ -n "$(reboot_runs)" ] || lw_fail 'b: the ladder did not restart the router'
[ ! -e /var/state/dnsmasqsec ] || lw_fail 'b: the restart kept the clock state'
cycles=$(state_get cycles)
lw_net up down
runs 1
lw_expect_eq "$(rec state)" closed 'b: closed'
lw_expect_eq "$(rec start_approx)" 0 'b: start exact'
lw_expect_eq "$(rec start)" "$first" 'b: start is the first offline cycle'
lw_expect_eq "$(rec dur_approx)" 1 'b: length approximate without NTP at the end'
lw_expect_eq "$(rec dur)" $((cycles * 300)) 'b: length from the cycles'
lw_expect_eq "$(rec restarts)" 1 'b: one restart'

# (c) a close that cannot be written, then a new failure while writes still fail, then a good write
fresh
ntp_on
lw_net down down
runs 3
old_id=$(rec id)
old_start=$(rec start)
[ -n "$old_id" ] || lw_fail 'c: no first record'
mkdir -p "$T/bin"
cat >"$T/bin/mv" <<'STUB'
#!/bin/sh
[ "${3:-}" != /etc/lw-link.outage ] || exit 1
exec busybox mv "$@"
STUB
chmod +x "$T/bin/mv"
lw_net up down
PATH="$T/bin:$PATH" runs 1
lw_expect_eq "$(rec state)" open 'c: the failed close leaves the record open'
lw_net down down
PATH="$T/bin:$PATH" runs 2
second=$((1800000000 + (run - 1) * 300))
lw_expect_eq "$(rec id)" "$old_id" 'c: still the old record while writes fail'
runs 1
lw_expect_eq "$(rec state)" open 'c: the new failure has its own open record'
[ "$(rec id)" != "$old_id" ] || lw_fail 'c: the new failure reuses the old id'
lw_expect_eq "$(rec start)" "$second" 'c: the new failure has its own start'
[ "$(rec start)" != "$old_start" ] || lw_fail 'c: the new failure reuses the old start'

# (d) a flash that keeps settings carries the open record but not the ladder state (R112, D402): the
# failure goes on with the record's own start and id, and counts only the restarts after the flash
plant_open() {
    fresh
    ntp_on
    d_start=$((1800000000 + run * 300 - 1200))
    printf 'state=open\nstart=%s\nntp=1\nid=%s-boot-old-1000\nrestarts=3\n' \
        "$d_start" "$d_start" >"$record"
    lw_net down down
}
plant_open
runs 2
lw_expect_eq "$(rec state)" open 'd: the carried record stays open'
lw_net up down
runs 1
lw_expect_eq "$(rec state)" closed 'd: closed'
lw_expect_eq "$(rec start)" "$d_start" 'd: the record keeps its own start'
lw_expect_eq "$(rec id)" "$d_start-boot-old-1000" 'd: the record keeps its own id'
lw_expect_eq "$(rec restarts)" 0 'd: no restart after the flash'
lw_expect_eq "$(rec dur_approx)" 0 'd: exact length'
lw_expect_eq "$(rec dur)" $((1800000000 + run * 300 - d_start)) 'd: length from its own start'

plant_open
: >"$T/reboot-runs"
n=0
while [ -z "$(reboot_runs)" ] && [ "$n" -lt 10 ]; do
    runs 1
    n=$((n + 1))
done
[ -n "$(reboot_runs)" ] || lw_fail 'd: the ladder did not restart after the flash'
ntp_on
lw_net up down
runs 1
lw_expect_eq "$(rec state)" closed 'd: closed after the restart'
lw_expect_eq "$(rec restarts)" 1 'd: only the restart after the flash is counted'
lw_expect_eq "$(rec start)" "$d_start" 'd: start after a restart'
echo ok

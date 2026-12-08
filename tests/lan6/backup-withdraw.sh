#!/bin/sh
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh

PATH=/fw/tests/lan6/stubs:$PATH
mkdir -p "$T" /var/run
cp /fw/src/files/usr/lib/lw/lan6.sh /tmp/lan6.sh
# shellcheck source=src/files/usr/lib/lw/lan6.sh
. /tmp/lan6.sh

cat >/etc/config/network <<'UCI'
config interface 'lan'
    option proto 'static'
    list ipaddr '192.0.2.1/24'
    option ip6assign '64'
    option lw_ipv6 '1'
UCI
cat >/etc/config/dhcp <<'UCI'
config dhcp 'lan'
    option interface 'lan'
    option ra 'disabled'
    option dhcpv6 'disabled'
    option dhcpv4 'server'
    list ra_flags 'managed-config'
config dhcp 'guest'
    option interface 'guest'
    option ra 'server'
    option dhcpv6 'server'
UCI
cp /etc/config/network "$T/network"
cp /etc/config/dhcp "$T/dhcp"

parent() {
    printf '{"up":true,"l3_device":"wwan0","data":{%s}}\n' "$1" >"$T/wwan.json"
}

prefix() {
    cat >"$T/lan.json" <<JSON
{"up":true,"l3_device":"br-lan","ipv6-prefix-assignment":[
  {"address":"$1::","mask":64,"local-address":{"address":"$1::1","mask":64}}
]}
JSON
    printf '2001:db8:ffff::1 from %s::1 via fe80::1 dev wwan0\n' "$1" >"$T/route"
}

child() {
    cat >"$T/wwan_6.json" <<JSON
{"up":true,"l3_device":"wwan0","ipv6-prefix":[
  {"address":"$1::","mask":$2,"assigned":{"lan":{"address":"$3::","mask":64}}}
]}
JSON
}

# lan6_event: one event as the init script does it when the signal succeeded
lan6_event() {
    lan6_configure event
    lan6_applied
}

ram() { uci -q get "$LW_LAN6_CONFIG/dhcp.$1"; }

# lan6_withdraw: what the init script does at a loss, in two reloads: the withdrawal advertisement,
# then the one that switches the server off (R74c)
lan6_withdraw() {
    lw_expect_eq "$(lan6_event)" withdraw "$1: the first reload is the withdrawal"
    lw_expect_eq "$(ram lan.ra)/$(ram lan.ra_default)/$(ram lan.max_preferred_lifetime)" server/0/60 \
        "$1: withdrawal advertisement: server still on, route check on, prefix preferred at most 60 s"
    lw_expect_eq "$(lan6_event)" reload "$1: the second reload switches the server off"
    lw_expect_eq "$(ram lan.ra)/$(ram lan.ra_default)" disabled/0 "$1: final advertisement, then none"
    lw_expect_eq "$(ram lan.ra_flags)" none "$1: no DHCPv6 indication on the final advertisement"
    lw_expect_eq "$(lan6_event)" "" "$1: no repeated withdrawal"
}


# R124, D426: while a backup network carries the internet (automatic or manual use) a session with IPv6 is
# withdrawn from the LAN as for a lost session (the devices go through the backup network over IPv4 only), and
# resumes after the leave; an IPv4-only session has nothing to withdraw and nothing is touched.
LW_LAN6_BACKUP=$T/wb
export LW_LAN6_BACKUP
mkdir -p "$LW_LAN6_BACKUP"
parent '"cid_4":4,"pdh_4":40,"cid_6":6,"pdh_6":60'
child 2001:db8:1 64 2001:db8:1
prefix 2001:db8:1
lw_expect_eq "$(lan6_event)" reload "the LAN is served on an IPv6 session"
lw_expect_eq "$(ram lan.ra)" server "SLAAC on"

# in use: joined and not being left
: >"$LW_LAN6_BACKUP/hotplug-active"
lan6_withdraw "backup network in use"
# stays withdrawn at every later event
lw_expect_eq "$(lan6_event)" "" "no repeated withdrawal while it is in use"
lw_expect_eq "$(ram lan.ra)" disabled "still off"
# a leave under way (the marker of the withdrawal) resumes the LAN at once
: >"$LW_LAN6_BACKUP/withdrawing"
lw_expect_eq "$(lan6_event)" reload "the LAN resumes while the network is being left"
lw_expect_eq "$(ram lan.ra)" server "SLAAC on again"
rm -f "$LW_LAN6_BACKUP/withdrawing" "$LW_LAN6_BACKUP/hotplug-active"
lw_expect_eq "$(lan6_event)" "" "no change after the leave"

# a restart-free second use: withdrawn again
: >"$LW_LAN6_BACKUP/hotplug-active"
lan6_withdraw "second use"
rm -f "$LW_LAN6_BACKUP/hotplug-active"
lw_expect_eq "$(lan6_event)" reload "resumed after the leave"
lw_expect_eq "$(ram lan.dns)" 2001:db8:1::1 "RDNSS back"

# a session of IPv4 only: nothing to withdraw, nothing sent
parent '"cid_4":4,"pdh_4":40'
lan6_withdraw "IPv4 session, first the end of IPv6"
: >"$LW_LAN6_BACKUP/hotplug-active"
lw_expect_eq "$(lan6_event)" "" "IPv4-only: a backup network changes nothing"
rm -f "$LW_LAN6_BACKUP/hotplug-active"
lw_expect_eq "$(lan6_event)" "" "IPv4-only: nor does the leave"
lw_expect_eq "$(ram lan.ra)" disabled "IPv4-only: the server stays off"
[ ! -s "$T/syslog" ] || lw_fail "IPv4-only backup warning"
echo ok

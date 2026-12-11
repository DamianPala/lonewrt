#!/usr/bin/env bash
# `ifdown wwan` as the pause of a USSD walk (plan question 7, R136a): the real netifd keeps retrying the
# setup of an interface whose protocol fails, and an `ifdown` must stop those retries and the `ifup-failed`
# events of hotplug (which the Auto-APN worker counts, R13b) until the next `ifup`. A stand-in protocol
# `lwvmfail` (this file puts it in the guest) fails every setup the way qmi.sh does when the call does not
# start (proto_notify_error CALL_FAILED) and logs each setup; a recorder in hotplug logs each event of wwan.
# What the hotplug scripts of the image do on the `ifdown` is shown at the end. Needs the cached image
# (tests/vm/build-image.sh), no network; about 5 min.
#
#   tests/vm/87-ussd-hold.sh
# shellcheck disable=SC2016,SC2119 # guest scripts expand in the guest; helper args are optional
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

vm_init
vm_start
must "guest boots to the end of its init scripts" vm_wait_ready

# the stand-in protocol and the recorder; wwan becomes an interface of that protocol and netifd restarts
must "stand-in protocol and recorder in the guest" vm_sh 'cat >/lib/netifd/proto/lwvmfail.sh <<"EOP"
#!/bin/sh
[ -n "$INCLUDE_ONLY" ] || {
    . /lib/functions.sh
    . ../netifd-proto.sh
    init_proto "$@"
}
proto_lwvmfail_init_config() {
    available=1
    no_device=1
    proto_config_add_string "device"
    proto_config_add_defaults
}
proto_lwvmfail_setup() {
    echo "$(cut -d. -f1 /proc/uptime) setup" >>/tmp/lwvmfail.log
    proto_notify_error "$1" CALL_FAILED
}
proto_lwvmfail_teardown() {
    echo "$(cut -d. -f1 /proc/uptime) teardown" >>/tmp/lwvmfail.log
    proto_init_update "*" 0
    proto_send_update "$1"
}
[ -n "$INCLUDE_ONLY" ] || add_protocol lwvmfail
EOP
chmod +x /lib/netifd/proto/lwvmfail.sh
cat >/etc/hotplug.d/iface/10-lwvm-rec <<"EOH"
#!/bin/sh
[ "$INTERFACE" = wwan ] && echo "$(cut -d. -f1 /proc/uptime) $ACTION" >>/tmp/lwvm-hotplug.log
EOH
chmod +x /etc/hotplug.d/iface/10-lwvm-rec
: >/tmp/lwvmfail.log; : >/tmp/lwvm-hotplug.log; rm -f /tmp/lw-apn.fails
uci set network.wwan.proto=lwvmfail
uci -q delete network.wwan.device
uci -q delete network.lwvm_default
uci commit network
/etc/init.d/network restart >/dev/null 2>&1' 90

setups() { vm_sh 'grep -c " setup$" /tmp/lwvmfail.log || true'; }
events() { vm_sh 'grep -c " ifup-failed$" /tmp/lwvm-hotplug.log || true'; }
fails() { vm_sh 'cat /tmp/lw-apn.fails 2>/dev/null || echo 0'; }

# the control: with no ifdown the setup is retried and each failure is an event (else the rest proves nothing)
must "netifd retries the failing setup: at least 3 setups within 120 s" \
    vm_wait_for '[ "$(grep -c " setup$" /tmp/lwvmfail.log)" -ge 3 ]' 120
note "setups so far: $(setups), ifup-failed events: $(events), counted by the Auto-APN worker: $(fails)"
gnote 'cat /tmp/lwvmfail.log; echo --; cat /tmp/lwvm-hotplug.log'
check "the failures are events of hotplug" test "$(events)" -ge 2

# the pause: ifdown, then 3 min (the longest walk) with nothing new; the interface is down by netifd's own say
gcheck "ifdown wwan" 'ifdown wwan'
sleep 5
S0=$(setups); E0=$(events); F0=$(fails)
note "after the ifdown: setups $S0, ifup-failed events $E0, Auto-APN count $F0"
gcheck "netifd shows wwan not up" '[ "$(ifstatus wwan | jsonfilter -e "@.up")" != true ]'
sleep 190
check "no setup in 3 min after ifdown (netifd does not retry)" test "$(setups)" = "$S0"
check "no ifup-failed event in 3 min after ifdown" test "$(events)" = "$E0"
check "the Auto-APN worker counted no failure in 3 min after ifdown" test "$(fails)" = "$F0"
gnote 'cat /tmp/lwvmfail.log; echo --; cat /tmp/lwvm-hotplug.log'

# what the image's hotplug scripts did on the ifdown (plan question 7): the lines of the log, the translation
# state, and that the LAN's IPv6 reload ran
gnote 'logread | grep -E "lw-clat|lan6|odhcpd" | tail -n 8; ls /var/run/lw-clat 2>&1'

# the return: ifup starts the setup again, and the failures are events again
gcheck "ifup wwan" 'ifup wwan'
check "ifup starts the setup again" vm_wait_for '[ "$(grep -c " setup$" /tmp/lwvmfail.log)" -gt '"$S0"' ]' 60
check "ifup-failed events are back" vm_wait_for '[ "$(grep -c " ifup-failed$" /tmp/lwvm-hotplug.log)" -gt '"$E0"' ]' 60

finish

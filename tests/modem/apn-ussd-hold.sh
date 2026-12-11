# R136a, R136f: while a USSD walk holds the link repair (the file /var/run/lw-ussd/hold, `END TAIL` on the
# uptime clock, common.sh) the Auto-APN worker counts no failed attempt and brings wwan up for none: the
# failures of the walk's own break are not the operator's. After the hold the count starts from nothing.
# A hold that begins while the worker reads the SIM stops its `ifup wwan`. A hold that is over, far ahead,
# damaged or a link holds nothing.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/modem/helpers.inc
. /fw/tests/modem/helpers.inc

HOLD=/var/run/lw-ussd/hold
hold_raw() {
    mkdir -p /var/run/lw-ussd
    printf '%s\n' "$1" >"$HOLD"
}
ifups() { grep -c '^ifup wwan' "$T/events" || true; }

# world: an empty APN on a card of Orange PL (table APN `internet`), no failure counted yet
world() {
    modem_setup ''
    for o in apn auth username password; do uci -q delete network.wwan.$o || :; done
    uci -q delete lonewrt.apn || :
    uci commit network
    uci commit lonewrt
    rm -rf /var/run/lw-ussd /tmp/lw-apn.fails /tmp/lw-apn.last "$T/pre"
    echo 260030000000001 >"$T/modem/imsi"
    : >"$T/at-calls"
    : >"$T/events"
}

# control: no hold, the second failed attempt sets the table APN and reconnects
world
apn_event ifup-failed
lw_expect_eq "$(ifups)" 0 "no hold: nothing at the first failure"
apn_event ifup-failed
lw_expect_eq "$(ifups)" 1 "no hold: the reconnect at the second failure"
lw_expect_eq "$(uci get network.wwan.apn)" internet "no hold: the table APN"

# R136a: three failures inside the hold: nothing counted, no AT command, no setting, no ifup, no line
world
hold_raw "1300 1420"
apn_event ifup-failed
apn_event ifup-failed
apn_event ifup-failed
lw_expect_eq "$(ifups)" 0 "R136a: ifup wwan in the hold"
lw_expect_eq "$(count "$T/at-calls" AT+)" 0 "R136a: AT commands in the hold"
lw_expect_eq "$(uci -q get network.wwan.apn || :)" "" "R136a: APN in the hold"
lw_expect_eq "$(cat /tmp/lw-apn.fails 2>/dev/null || echo none)" none "R136a: failures counted in the hold"
lw_expect_no_grep "$T/syslog" "Auto-APN"
# R136f: the hold is over (a walk that ended or was killed): counting starts from nothing, so one failure
# does nothing and the second acts
rm -f "$HOLD"
apn_event ifup-failed
lw_expect_eq "$(ifups)" 0 "R136f: one failure after the hold counts as the first"
apn_event ifup-failed
lw_expect_eq "$(ifups)" 1 "R136f: the reconnect at the second failure after the hold"

# a hold that begins while the worker reads the SIM: the APN is set, wwan is not brought up
world
echo 1 >/tmp/lw-apn.fails
mkdir -p "$T/pre"
cat >"$T/pre/sms_tool" <<'EOS'
#!/bin/sh
case $* in
    *AT+CIMI*)
        mkdir -p /var/run/lw-ussd
        echo '1300 1420' >/var/run/lw-ussd/hold
        ;;
esac
exec /fw/tests/modem/stubs/sms_tool "$@"
EOS
chmod +x "$T/pre/sms_tool"
PATH=$T/pre:$PATH
export PATH
apn_event ifup-failed
lw_expect_eq "$(uci get network.wwan.apn)" internet "R136a: the table APN is stored"
lw_expect_eq "$(ifups)" 0 "R136a: ifup wwan after a hold began during the worker"

# what is no hold: the second failure reconnects
none() {
    world
    eval "$1"
    apn_event ifup-failed
    apn_event ifup-failed
    lw_expect_eq "$(ifups)" 1 "no hold: $DESC"
}
DESC='a deadline that is over (a walk that was killed)'
none 'hold_raw "800 920"'
DESC='a deadline far ahead'
none 'hold_raw "5000 5120"'
DESC='a deadline too long for the shell'
none 'hold_raw "123456789012345678901234567890 123456789012345678901234567899"'
DESC='a tail before the deadline'
none 'hold_raw "1300 1200"'
DESC='text'
none 'hold_raw junk'
DESC='an empty file'
none 'hold_raw ""'
DESC='a link in place of the file'
link_file() {
    mkdir -p /var/run/lw-ussd /tmp/elsewhere
    echo "1300 1420" >/tmp/elsewhere/hold
    ln -s /tmp/elsewhere/hold "$HOLD"
}
none link_file
DESC='a link in place of the directory'
link_dir() {
    mkdir -p /var/run /tmp/elsewhere-dir
    echo "1300 1420" >/tmp/elsewhere-dir/hold
    ln -s /tmp/elsewhere-dir /var/run/lw-ussd
}
none link_dir
world
mkdir -p /etc/lw-data
echo off >/etc/lw-data/off
apn_event ifup-failed
apn_event ifup-failed
lw_expect_eq "$(ifups)" 0 'R148b no Auto APN retry'
[ ! -e /tmp/lw-apn.fails ] || lw_fail 'R148b APN counted'
rm -f /etc/lw-data/off
echo ok

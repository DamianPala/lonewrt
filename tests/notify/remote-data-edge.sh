# R148a/R11: start again in LTE-only after an EDGE failure, before starting wwan.
. /fw/tests/lib.sh
. /fw/tests/notify/helpers.inc
notify_setup 7.50
admins_set +48000000001
remote_on
passes 3
/usr/sbin/lw-fallback edge
printf 'cycles=300\nreboots=6\nclass=hang\npassive=1\n' >/etc/wwan-recover.state
sms_cmd +48000000001 'data off'
lw_expect_eq "$(/usr/sbin/lw-fallback mode)" edge 'off keeps prior mode'
mkdir -p "$T/data-edge-bin"
cat >"$T/data-edge-bin/ifup" <<'UP'
#!/bin/sh
printf '%s %s\n' "$(uci get network.wwan.modes)" "$(cat "$LW_TEST/modem/zsnt")" >>"$LW_TEST/data-edge-start"
exec /fw/tests/stubs/ifup "$@"
UP
chmod +x "$T/data-edge-bin/ifup"
PATH=$T/data-edge-bin:$PATH
export PATH
sms_cmd +48000000001 'data on'
lw_expect_eq "$(cat "$T/data-edge-start")" 'lte 6,0,0' 'start state before ifup'
lw_expect_eq "$(/usr/sbin/lw-fallback mode)" lte 'EDGE marker cleared'
[ ! -e /etc/wwan-recover.state ] || lw_fail 'old failure remains'
echo ok

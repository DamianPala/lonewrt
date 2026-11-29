# R11c: a profile without bands never touches the modem's bands; a malformed list is logged and
# treated the same way.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/modem/helpers.inc
. /fw/tests/modem/helpers.inc
modem_setup ''
echo 0,0,0 >"$T/modem/zsnt"
echo 880800C5 >"$T/modem/bands"

sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_log "modem OK: mode 6,0,0, bands untouched" 20
lw_expect_no_grep "$T/at-calls" 'ZNLOCKBAND'
lw_expect_eq "$(cat "$T/modem/bands")" 880800C5 "band mask"
wait_gone 'lw-modem-mode' 5

: >"$T/syslog"
uci set lonewrt.modem.bands='1,3,99'
uci commit lonewrt
sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_log "modem OK" 20
lw_expect_grep "$T/syslog" "lonewrt.modem.bands '1,3,99' is not a list of bands"
lw_expect_no_grep "$T/at-calls" 'ZNLOCKBAND'
wait_gone 'lw-modem-mode' 5
echo ok

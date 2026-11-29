. /fw/tests/quality/helpers.inc
slow
echo 40 >"$T/mask"
run 3
[ "$(logs 'mask set elsewhere')" = 1 ]
grep -qxF "AT+ZNLOCKBAND?" "$T/at-calls"
echo 80004 >"$T/mask"
lw_uptime_add 88400
run 3
moves 0
[ "$(logs 'mask set elsewhere')" = 1 ]
uci set lonewrt.modem.quality=auto
run 2
moves 0
echo ok

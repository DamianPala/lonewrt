. /fw/tests/quality/helpers.inc
uci set lonewrt.modem.quality=off
. /fw/tests/quality/procd.inc
start_service
[ ! -s "$T/procd" ]
[ ! -e "$Q" ]
[ ! -s "$T/at-calls" ]
count_pings 0
echo ok

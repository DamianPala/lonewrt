. /fw/tests/quality/helpers.inc
uci set lonewrt.modem.quality=fast
. /fw/tests/quality/procd.inc
start_service
[ ! -s "$T/procd" ]
[ ! -e "$Q" ]
[ "$(logs 'lonewrt.modem.quality')" = 1 ]
[ ! -s "$T/at-calls" ]
count_pings 0
echo ok

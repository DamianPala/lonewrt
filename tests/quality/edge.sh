. /fw/tests/quality/helpers.inc
uci set network.wwan.modes=edge
run 10
count_pings 0
[ ! -s "$T/at-calls" ]
[ ! -e "$Q/rounds" ]
echo ok

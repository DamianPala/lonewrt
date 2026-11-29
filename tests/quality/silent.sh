. /fw/tests/quality/helpers.inc
uci set lonewrt.modem.quality=auto
printf '* * 0 0\n' >"$T/pings"
run 5
moves 0
count_pings 30
[ "$(logs 'only observes')" = 0 ]
echo ok

. /fw/tests/quality/helpers.inc
slow
run 2
moves 1
uci set lonewrt.modem.quality=auto
run 1
moves 1
[ -s "$Q/observe-exclusions" ]
[ ! -e "$Q/record" ]
[ "$(logs 'only observes')" = 0 ]
echo ok

. /fw/tests/quality/helpers.inc
slow
run 2
moves 1
uci set lonewrt.modem.quality=auto
run 2
moves 2
[ -s "$Q/observe-exclusions" ] && [ -s "$Q/auto-exclusions" ]
[ "$(logs 'only observes')" = 1 ]
echo ok

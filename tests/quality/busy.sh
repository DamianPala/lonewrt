. /fw/tests/quality/helpers.inc
burst 1060 220 220 220
echo 'echo 150000000 >"$LW_QUALITY_STATS/wwan0/statistics/rx_bytes"' >"$T/tick-hook"
run 2
moves 0
count_pings 12
echo ok

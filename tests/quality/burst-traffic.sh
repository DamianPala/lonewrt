. /fw/tests/quality/helpers.inc
slow
cat >"$T/tick-hook" <<'HOOK'
if [ "$now" = 1100 ]; then
    echo 11000000 >"$LW_QUALITY_STATS/wwan0/statistics/tx_bytes"
fi
HOOK
run 2
moves 0
count_pings 30
echo ok

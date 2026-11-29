. /fw/tests/quality/helpers.inc
slow
run 2
moves 1
grep -qF 'quiet=yes' "$T/syslog"

cat >"$T/tick-hook" <<'HOOK'
if [ "$now" = 6200 ]; then
    echo 40000 >"$LW_QUALITY_STATS/wwan0/statistics/rx_bytes"
fi
HOOK
lw_uptime_set 6120
run 2
moves 2
grep 'would leave cell' "$T/syslog" | tail -n 1 | grep -qF 'quiet=no'
echo ok

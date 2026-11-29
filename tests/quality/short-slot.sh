. /fw/tests/quality/helpers.inc
slow
echo '[ "$now" != 1070 ] || echo "1077.00 0.00" >"$LW_UPTIME_FILE"' >"$T/tick-hook"
run 2
if grep -qE '^107[0-9] ' "$T/ping-calls"; then
    lw_fail "started a round with only 3 s left in the slot"
fi
count_pings 24
moves 0
echo ok

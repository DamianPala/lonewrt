. /fw/tests/quality/helpers.inc
slow
echo '[ "$now" -ne 1080 ] || echo 200 >"$LW_TEST/birth"' >"$T/tick-hook"
run 2
moves 0
echo ok

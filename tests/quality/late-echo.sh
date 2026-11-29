. /fw/tests/quality/helpers.inc
ping_at 1000 2000.001
ping_at 1000 2000 '*' 2
ping_at 1060 220
echo '0 2000.001' >"$T/echo.1000"
echo '0 2000.001' >"$T/echo.1060"
run 2
grep -q 'a=2000/66 b=2000/66' "$Q/rounds" || lw_fail "an echo over 2 s counted"
grep -q '^1060 .*a=220/33 b=220/33 .* slow$' "$Q/rounds" || lw_fail "late RTT skewed average"
echo ok

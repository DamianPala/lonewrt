. /fw/tests/quality/helpers.inc
printf '2 1500\n' >"$T/echo.1060"
run 2
grep -q '^1060 .*a=520/0 b=520/0 .* slow$' "$Q/rounds" ||
    lw_fail "the third echo lost its own 2 s reply window"
for second in 1060 1061 1062; do
    lw_expect_eq "$(grep -c "^$second .* -c 1 -W 2 " "$T/ping-calls" || :)" 2         "one echo per address at $second"
done
echo ok

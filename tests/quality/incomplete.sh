. /fw/tests/quality/helpers.inc
ping_at 1060 0 8.8.8.8 incomplete
ping_at 1060 220 1.1.1.1 2
run 2
grep -q '^1060 .*a=-/- b=220/33 .* incomplete$' "$Q/rounds" ||
    lw_fail "complete address lost or incomplete round misclassified"
moves 0
echo ok

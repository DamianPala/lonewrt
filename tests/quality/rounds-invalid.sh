. /fw/tests/quality/helpers.inc
mkdir -p "$Q"
for line in 'a=.../--- b=30/0 rx=0 tx=0' 'a=30/0 b=30/0 rx=-- tx=0'; do
    echo "900 41/60001 B3 family=4 $line clean" >"$Q/rounds"
    lw_uptime_set 1000
    run 1
    lw_expect_eq "$(wc -l <"$Q/rounds")" 1 "malformed rounds file treated as absent"
    grep -q '^1000 ' "$Q/rounds" || lw_fail "malformed line retained"
done
echo ok

. /fw/tests/quality/helpers.inc
slow
for n in $(seq 0 12); do
    echo "$n 60001 3" >"$T/cell"
    lw_uptime_set "$((1000 + n * 3100))"
    run 2
done
moves 12
[ "$(logs 'daily limit')" = 1 ]
echo '55 60001 3' >"$T/cell"
lw_uptime_set 87500
run 2
moves 13
echo ok

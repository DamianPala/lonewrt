. /fw/tests/quality/helpers.inc
mkdir -p "$Q"
for now in 820 880 940; do
    echo "$now 41/60001 B3 family=4 a=220/0 b=220/0 rx=0 tx=0 slow"
done >"$Q/rounds"
burst 1060 220 30 30
run 2
moves 0
[ "$(wc -l <"$Q/rounds")" = 5 ]
echo ok

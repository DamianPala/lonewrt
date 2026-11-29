. /fw/tests/quality/helpers.inc
slow
echo '44 60001 3' >"$T/cell.1100"
run 2
moves 0
[ "$(logs 'serving cell changed')" = 1 ]
mkdir -p /var/run/lw-family /var/run/lw-linkwatch
echo 2105 >/var/run/lw-family/negotiating
echo 2225 >/var/run/lw-linkwatch/v4reserve
lw_uptime_set 2000
run 2
moves 0
lw_uptime_set 2120
run 2
moves 0
lw_uptime_set 2240
run 2
moves 1
echo ok

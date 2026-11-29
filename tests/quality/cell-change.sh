. /fw/tests/quality/helpers.inc
burst 1060 220 220 220
echo '42 60002 3' >"$T/cell.1092"
run 2
moves 0
count_pings 30
echo ok

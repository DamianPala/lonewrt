. /fw/tests/quality/helpers.inc
printf '* 8.8.8.8 300 3\n' >"$T/pings"
run 10
moves 0
count_pings 60
echo ok

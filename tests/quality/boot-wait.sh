. /fw/tests/quality/helpers.inc
slow
lw_uptime_set 360
run 4
moves 0
lw_uptime_set 539
run 2
moves 1
[ "$(grep 'would leave cell' "$T/syslog" | cut -d' ' -f1)" -ge 600 ]
echo ok

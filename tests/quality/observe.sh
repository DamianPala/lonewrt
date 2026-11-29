. /fw/tests/quality/helpers.inc
lw_uptime_set 3600
slow
run 40
moves 1
[ "$(logs 'would leave cell 41/60001')" = 1 ]
grep -q '41/60001 B3.*family=4.*length=2700' "$T/syslog"
echo ok

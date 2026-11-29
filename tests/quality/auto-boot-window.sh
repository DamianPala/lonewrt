# R95g: no real exclusion during the first ten minutes of the boot.
. /fw/tests/quality/auto.inc
lw_uptime_set 360
auto_run 600
[ -z "$(candidate)" ]
lw_uptime_set 620
auto_run 750
[ "$(candidate | wc -l)" = 1 ]
echo ok

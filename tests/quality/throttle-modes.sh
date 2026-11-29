. /fw/tests/quality/helpers.inc
slow
echo 2 >"$T/reg"
run 2
uci set lonewrt.modem.quality=auto
run 2
lw_expect_eq "$(logs 'modem not registered')" 1 "throttle shared across modes"
lw_uptime_add 3600
run 2
lw_expect_eq "$(logs 'modem not registered')" 2 "throttle expires"
echo ok

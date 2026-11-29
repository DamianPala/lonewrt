. /fw/tests/quality/helpers.inc
slow
for now in 1000 43400 51000 119500; do
    lw_uptime_set "$now"
    run 2
done
moves 4
lw_expect_eq "$(sed -n 's/.*length=//p' "$T/syslog" | tr '\n' ' ')" \
    '2700 7200 21600 2700 ' "escalation lengths"
echo ok

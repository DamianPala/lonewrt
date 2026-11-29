# R96a, R11a: an unknown mask still allows the mode and stores to be fixed.
. /fw/tests/lib.sh
. /fw/tests/modem/helpers.inc
modem_setup 1,3,8,20,28,32
echo 0,0,0 >"$T/modem/zsnt"
lw_at_override 'AT+ZNLOCKBAND?' '+ZNLOCKBAND:'

sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_log "still differs after 3 attempts" 12
lw_expect_eq "$(count "$T/at-calls" 'AT+ZNLOCKBAND=')" 0 "writes after unknown mask"
lw_expect_eq "$(count "$T/at-calls" 'AT+CPMS=')" 3 "SMS store commands"
lw_expect_eq "$(count "$T/at-calls" 'AT+ZSNT=')" 1 "mode writes"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "stored mode"
lw_expect_eq "$(cat "$T/modem/cpms")" '"ME","ME","ME"' "stored SMS stores"
wait_gone 'lw-modem-mode' 5
rm "$T/at/AT_ZNLOCKBAND_"
: >"$T/syslog"
: >"$T/at-calls"
echo 88080085 >"$T/modem/bands"
touch "$T/modem/drop-band-read"
sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_log "modem OK" 12
lw_expect_grep "$T/syslog" 'modem OK:.*(attempt 2)'
lw_expect_eq "$(count "$T/at-calls" 'AT+CPMS=')" 2 "SMS store commands after one unknown read"
lw_expect_eq "$(count "$T/at-calls" 'AT+ZNLOCKBAND=')" 0 "writes after one unknown read"
wait_gone 'lw-modem-mode' 5
echo ok

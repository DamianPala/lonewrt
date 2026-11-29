# R11b/R96: the tool can time out after applying a set or without applying it.
. /fw/tests/lib.sh
. /fw/tests/modem/helpers.inc
modem_setup 1,3,8,20,28,32
echo TIMEOUT >"$T/modem/band-set-reply"

sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_log 'modem OK' 12
lw_expect_grep "$T/syslog" 'modem OK:.*(attempt 2)'
lw_expect_eq "$(count "$T/at-calls" 'AT+ZNLOCKBAND?')" 3 'reads across the tool alarm'
lw_expect_eq "$(count "$T/at-calls" 'AT+ZNLOCKBAND=')" 1 'set already applied by the next attempt'
wait_gone 'lw-modem-mode' 5

echo 880800C5 >"$T/modem/bands"
lw_at_override 'AT+ZNLOCKBAND=1,0,88080085,0' TIMEOUT
: >"$T/syslog"
: >"$T/at-calls"
sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_log 'still differs after 3 attempts' 12
lw_expect_grep "$T/syslog" \
    'modem state still differs after 3 attempts (AT command timed out), not retried until next boot'
lw_expect_eq "$(count "$T/at-calls" 'AT+ZNLOCKBAND=')" 3 'all three attempts after lost writes'
lw_expect_eq "$(cat "$T/modem/bands")" 880800C5 'timed-out sets were never applied'
wait_gone 'lw-modem-mode' 5
echo ok

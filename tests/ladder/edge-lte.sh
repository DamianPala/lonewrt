# R22b: online LTE on EDGE holds a due restart and probes LTE-only on cycle 72.
. /fw/tests/ladder/ladder.inc

lw_net down up
lw_dns down down
/usr/sbin/lw-fallback edge
state_set cycles=89 reboots=3 class=hang passive=0
echo '+COPS: 0,0,"Test, Operator",7' >"$T/at/AT_COPS_"
: >"$T/at-calls"
runs 1
lw_expect_eq "$(reboot_runs)" "" "online LTE holds the restart"
lw_expect_grep "$T/syslog" 'restart held'
lw_expect_grep /tmp/lw-link.status '^radio=lte$'
lw_expect_eq "$(count 'AT+COPS?' "$T/at-calls")" 1 "one AT read"
runs 70
lw_expect_eq "$(mode_now)" edge "no early probe before 72 eligible cycles"
runs 1
lw_expect_eq "$(wr_at 'LTE probe: ')" 161 "probe at cycle 72 of online LTE"
lw_net up up
runs 1
lw_expect_grep "$T/syslog" 'failure over.*LTE probe confirmed by AT+ZSNT?'
[ ! -e "$STATE" ] || lw_fail "failure state kept"
check_format
echo ok

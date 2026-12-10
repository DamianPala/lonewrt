# SIM pulled (R18, R18d, D38): AT+CPIN? answers `+CME ERROR: SIM not inserted`, which sms_tool prints
# only with -D and exits 1. Class sim like a locked card: reboots at 6 and 18 only, never EDGE; its
# entry quotes the answer; the status for the widget (R110a) carries it without a trailing OK.
# shellcheck source=tests/ladder/ladder.inc
. /fw/tests/ladder/ladder.inc

lw_at_override 'AT+CPIN?' '+CME ERROR: SIM not inserted'
lw_net down down
lw_dns down down
runs 250

lw_expect_eq "$(reboot_runs)" "6 18" "runs with a reboot"
lw_expect_eq "$(wr_at 'LIMIT: ')" "20" "LIMIT entry"
lw_expect_eq "$(wr_at 'EDGE')" "" "no EDGE"
lw_expect_eq "$(state_get class)" sim "class"
lw_expect_eq "$(wr_at 'SIM not ready')" "1" "sim entry once"
lw_expect_grep "$T/syslog" 'SIM not ready (AT+CPIN?: +CME ERROR: SIM not inserted): enter the PIN in LuCI'
lw_expect_eq "$(mode_now)" lte "mode"
lw_expect_grep /tmp/lw-link.status '^cpin=+CME ERROR: SIM not inserted$'
check_format
echo ok

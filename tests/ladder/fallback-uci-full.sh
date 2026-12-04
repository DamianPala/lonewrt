# R104v: when uci cannot store network.wwan.modes (a full overlay), lw-fallback reverts the change, puts
# the EDGE marker back to what it was and does not tell the modem, so the modem, the config and the
# marker still agree, and no staged change stays in /tmp/.uci. With room again the switch works.
# shellcheck source=tests/ladder/ladder.inc
. /fw/tests/ladder/ladder.inc

FB=/usr/sbin/lw-fallback
dirty() { uci changes network | wc -l | tr -d ' '; }

# on LTE-only the switch to EDGE fails
lw_expect_eq "$($FB mode)" lte "the start"
lw_uci_commit_fail network
rc=0
$FB edge 2>/dev/null || rc=$?
lw_expect_eq "$rc" 1 "exit code of the failed switch to EDGE"
lw_expect_eq "$($FB mode)" lte "the mode after the failed switch"
[ ! -e /tmp/lw-edge ] || lw_fail "the EDGE marker was left"
lw_expect_eq "$(uci get network.wwan.modes)" lte "network.wwan.modes"
lw_expect_eq "$(dirty)" 0 "staged changes of network"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "the modem was told"
lw_expect_grep "$T/syslog" "lw-fallback: uci could not set network.wwan.modes=all, nothing was switched"
lw_expect_no_grep "$T/syslog" "switched to edge"
lw_expect_eq "$(grep -c '^ifup wwan' "$T/events")" 0 "reconnects"

# room again: EDGE
lw_uci_commit_ok
$FB edge
lw_expect_eq "$($FB mode)" edge "the mode after the switch"
[ -e /tmp/lw-edge ] || lw_fail "no EDGE marker"
lw_expect_eq "$(uci get network.wwan.modes)" all "network.wwan.modes on EDGE"
lw_expect_eq "$(cat "$T/modem/zsnt")" 0,0,0 "the modem on EDGE"

# on EDGE the way back fails: still EDGE everywhere, the marker stays
lw_uci_commit_fail network
rc=0
$FB lte 2>/dev/null || rc=$?
lw_expect_eq "$rc" 1 "exit code of the failed switch back"
lw_expect_eq "$($FB mode)" edge "the mode after the failed switch back"
[ -e /tmp/lw-edge ] || lw_fail "the EDGE marker was removed"
lw_expect_eq "$(uci get network.wwan.modes)" all "network.wwan.modes after the failed switch back"
lw_expect_eq "$(dirty)" 0 "staged changes of network after the failed switch back"
lw_expect_eq "$(cat "$T/modem/zsnt")" 0,0,0 "the modem after the failed switch back"
lw_uci_commit_ok
$FB lte
lw_expect_eq "$($FB mode)" lte "LTE-only again"
lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "the modem on LTE-only"
echo ok

# R95: a session lookup can cross an EDGE transition after reading the mask.
. /fw/tests/quality/auto.inc
cat >"$T/ifstatus-hook" <<'HOOK'
if [ "${now%%.*}" = 1100 ] && grep -q '^1100 ' "$LW_TEST/mask-reads"; then
    uci set network.wwan.modes=all
fi
HOOK
auto_run 1120
lw_expect_eq "$(uci get network.wwan.modes)" all 'preflight crossed into EDGE'
lw_expect_eq "$(candidate)" '' 'candidate during EDGE'
no_record
echo ok

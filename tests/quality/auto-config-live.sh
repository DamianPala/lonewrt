# R93c/R96c: an edited UCI list cannot change the baseline of a live record.
. /fw/tests/quality/auto.inc
cat >"$T/tick-hook" <<'HOOK'
if [ "$now" = 1140 ]; then
    uci set lonewrt.modem.bands=20,28
    uci set network.wwan.modes=all
fi
HOOK
auto_run 1160
lw_expect_eq "$(baseline)" 1140 'restore saved mask after an in-flight setting edit'
mask_is 80004
no_record
echo ok

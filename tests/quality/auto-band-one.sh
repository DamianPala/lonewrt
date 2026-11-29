# R95: remove the least-significant bit and preserve every other enabled band.
. /fw/tests/quality/auto.inc
uci set lonewrt.modem.bands=1,3,20
uci set lonewrt.modem.quality_skip=1,3,20
echo 80005 >"$T/mask"
echo '41 60001 1' >"$T/cell"
auto_run 1110
lw_expect_eq "$(wc -l <"$T/sets")" 1 'one candidate write'
grep -qF 'AT+ZNLOCKBAND=1,0,80004,0' "$T/sets"
has_record
mask_is 80004
echo ok

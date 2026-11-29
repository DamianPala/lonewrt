# R97a/R97b: no measurements through unknown reads, even when R11 gave up.
. /fw/tests/quality/auto.inc
touch "$T/unknown"
auto_run 1170
count_pings 0
lw_expect_eq "$(awk '{print $1}' "$T/mask-reads" | xargs)" '1000 1060 1120' 'startup retries'
check_log 'mask set elsewhere' 0
rm "$T/unknown"
echo C0 >"$T/mask"
auto_run 1290
check_log 'mask set elsewhere'
[ -z "$(candidate)" ]
[ -z "$(baseline)" ]
echo ok

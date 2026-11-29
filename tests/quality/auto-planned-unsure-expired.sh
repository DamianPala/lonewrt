# D354/D355: a fresh candidate after the application window rules out the old set.
. /fw/tests/quality/auto.inc
echo lost-2 >"$T/baseline-answer"
cat >"$T/tick-hook" <<'HOOK'
case $now in
    3837)
        mkdir -p /var/run/lw-family
        echo 3897 >/var/run/lw-family/negotiating
        ;;
    3887) echo 3927 >/var/run/lw-family/negotiating ;;
    3897)
        awk '{print $9, $18}' /var/run/lw-quality/record >"$LW_TEST/expired-attempt"
        ;;
    3907) echo 80004 >"$LW_TEST/mask" ;;
esac
HOOK
auto_run 3920
lw_expect_eq "$(baseline)" 3827 'no retry after the unsure planned restore'
grep -qx '3887 AT+ZNLOCKBAND?' "$T/mask-reads" || lw_fail 'no fresh read at the 60 s boundary'
no_record
mask_is 80004
check_log 'baseline put back elsewhere'
check_log ', planned end' 0
lw_expect_eq "$(awk 'NR==1 {print $2}' "$Q/outcomes")" 14707 'three hours from manual return'
if grep -q '^cell ' "$Q/outcomes"; then lw_fail 'manual return increased the tier'; fi
lw_expect_eq "$(cat "$T/expired-attempt")" '3827 refused' 'expired state kept the attempt time'
echo ok

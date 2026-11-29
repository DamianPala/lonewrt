. /fw/tests/quality/helpers.inc
mkdir -p "$Q"
printf '1000 99999 41/60001 3\njunk\n' >"$Q/observe-exclusions"
echo junk >"$Q/foreign-mask"
slow
run 2
moves 1
lw_expect_eq "$(find "$Q" -maxdepth 0 -perm 700)" "$Q" "directory mode"
file=$Q/observe-exclusions
lw_expect_eq "$(find "$file" -perm 600)" "$file" "state mode"
echo ok

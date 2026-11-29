. /fw/tests/quality/helpers.inc
mkdir -p "$Q"
for n in $(seq 1 64); do
    started=$((600000 - (n - 1) * 8000))
    printf '%s %s %s/60001 1\n' "$started" "$((started + 2700))" "$n"
done >"$Q/observe-exclusions"
echo "88 60001 3" >"$T/cell"
slow
lw_uptime_set 605000
run 2
moves 1
[ "$(wc -l <"$Q/observe-exclusions")" = 64 ]
if grep -q ' 64/60001 ' "$Q/observe-exclusions"; then lw_fail "oldest cell was retained"; fi
echo ok

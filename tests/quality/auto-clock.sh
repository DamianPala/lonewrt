# R95f: moving the wall clock in either direction leaves the planned end alone.
. /fw/tests/quality/auto.inc
mkdir -p "$T/bin"
cat >"$T/bin/date" <<'DATE'
#!/bin/sh
cat "$LW_TEST/wall"
DATE
chmod +x "$T/bin/date"
export PATH="$T/bin:$PATH"
echo 500000 >"$T/wall"
cat >"$T/tick-hook" <<'HOOK'
if [ "$now" -ge 2040 ] && [ ! -e "$LW_TEST/wall-back" ]; then
    echo 500000 >"$LW_TEST/wall"
    : >"$LW_TEST/wall-back"
elif [ "$now" -ge 2027 ] && [ ! -e "$LW_TEST/wall-forward" ]; then
    echo 672800 >"$LW_TEST/wall"
    : >"$LW_TEST/wall-forward"
fi
HOOK
auto_run 3900
[ -e "$T/wall-forward" ] && [ -e "$T/wall-back" ] || lw_fail "wall-clock fixture did not run"
no_record
lw_expect_eq "$(baseline)" 3827 'planned end uses uptime'
echo ok

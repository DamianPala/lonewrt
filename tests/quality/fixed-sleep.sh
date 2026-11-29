. /fw/tests/quality/helpers.inc
cat >"$T/old-tick" <<'TICK'
#!/bin/sh
touch "$LW_TEST/injected-tick"
exec /fw/tests/quality/stubs/sleep "$@"
TICK
chmod +x "$T/old-tick"
LW_QUALITY_TICK="$T/old-tick" run 2
[ ! -e "$T/injected-tick" ] || lw_fail "worker executed the injected tick"
count_pings 12
echo ok

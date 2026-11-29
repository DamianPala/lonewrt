. /fw/tests/quality/helpers.inc
slow
mkdir -p "$T/bin"
cat >"$T/bin/timeout" <<'TIMEOUT'
#!/bin/sh
read -r now _ <"$LW_UPTIME_FILE"
for argument do
    if [ "$argument" = 'AT+ZCELLINFO?' ]; then
        printf '%s %s\n' "$now" "$1" >>"$LW_TEST/cell-budgets"
    fi
done
exec /usr/bin/timeout "$@"
TIMEOUT
chmod +x "$T/bin/timeout"
PATH="$T/bin:$PATH"
cat >"$T/ping-hook" <<'HOOK'
if [ "$address" = 1.1.1.1 ] && [ "$now" = 1072 ]; then
    echo '1079.75 0.00' >"$LW_TEST/slot-uptime"
    mv -f "$LW_TEST/slot-uptime" "$LW_UPTIME_FILE"
fi
HOOK
run 2
awk '$1=="1079.75" && $2>0 && $2<=0.25 { ok=1 } END { exit !ok }' "$T/cell-budgets" ||
    lw_fail "cell timeout exceeded the fractional slot budget"
echo ok

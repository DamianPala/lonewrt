. /fw/tests/quality/helpers.inc
exec 8>/tmp/lw-at.lock
cat >"$T/ping-hook" <<'HOOK'
if [ "$now" = 1000 ]; then flock -n 8; fi
HOOK
echo 'flock -u 8' >"$T/tick-hook"
slow
run 3
moves 1
[ "$(grep -c 'unreadable' "$Q/rounds")" = 1 ]
echo ok

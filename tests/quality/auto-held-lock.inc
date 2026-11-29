. /fw/tests/quality/auto.inc
case $1 in
    silent) trigger=1222; wait=21600; expectation='two silent rounds'; pings='* * 0 0' ;;
    slow) trigger=1260; wait=10800; expectation='new cell slow'; pings='* * 220 3' ;;
esac
export LW_HELD_LOCK_AT="$trigger" LW_HELD_PINGS="$pings"
cat >"$T/tick-hook" <<'HOOK'
if [ "$now" = 1140 ]; then printf '%s\n' "$LW_HELD_PINGS" >"$LW_TEST/pings"; fi
HOOK
mkdir -p "$T/bin"
cat >"$T/bin/flock" <<'FLOCK'
#!/bin/sh
read -r stamp _ <"$LW_UPTIME_FILE"
now=${stamp%%.*}
if [ "$*" = '-n 7' ] && [ "$now" -ge "$LW_HELD_LOCK_AT" ] &&
    [ "$now" -lt "$((LW_HELD_LOCK_AT + 30))" ]; then
    : >"$LW_TEST/held-lock-hit"
    exit 1
fi
exec /usr/bin/flock "$@"
FLOCK
chmod +x "$T/bin/flock"
export PATH="$T/bin:$PATH"

auto_run "$((trigger + 40))"
[ -e "$T/held-lock-hit" ] || lw_fail 'the end decision never hit the busy lock'
lw_expect_eq "$(baseline)" "$((trigger + 30))" 'one restore after the held lock cleared'
no_record
mask_is 80004
check_log "$expectation"
wait_state 0 "$((trigger + 30 + wait))"
echo ok

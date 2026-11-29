. /fw/tests/quality/auto.inc
export LW_CHECK_CASE="$1"
cat >>"$T/at-hook" <<'HOOK'
case $command in
    'AT+ZNLOCKBAND=1,0,80000,0')
        if [ "$LW_CHECK_CASE" = silent-lock ]; then
            printf '1115 * 0 0\n1125 * 0 0\n' >"$LW_TEST/pings"
        else
            for offset in 15 25 35 45; do printf '%s * 130 3\n' "$((now + offset))"; done \
                >"$LW_TEST/pings"
        fi
        ;;
    'AT+ZNLOCKBAND?')
        if [ "$LW_CHECK_CASE" = late-read ] && [ "$now" -ge 1167 ] &&
            [ "$now" -lt 1180 ]; then
            printf '1180.00 0.00\n' >"$LW_UPTIME_FILE"
            : >"$LW_TEST/delayed-read"
        fi
        ;;
esac
HOOK
mkdir -p "$T/bin"
if [ "$1" = late-read ]; then
    cat >"$T/tick-hook" <<'HOOK'
if [ "$now" = 1160 ]; then printf '1163.00 0.00\n' >"$LW_UPTIME_FILE"; fi
HOOK
    cat >"$T/bin/timeout" <<'TIMEOUT'
#!/bin/sh
for command do :; done
read -r stamp _ <"$LW_UPTIME_FILE"
if [ "$command" = 'AT+ZNLOCKBAND?' ] && [ "$stamp" = 1163.00 ]; then
    # The mask reply would take 8 s, leaving too little time for the final slot.
    : >"$LW_TEST/poll-delay"
    if awk -v budget="$1" 'BEGIN {exit !(budget<8)}'; then
        printf '1164.00 0.00\n' >"$LW_UPTIME_FILE"
        exit 124
    fi
    printf '1171.00 0.00\n' >"$LW_UPTIME_FILE"
fi
exec /usr/bin/timeout "$@"
TIMEOUT
    chmod +x "$T/bin/timeout"
else
    cat >"$T/bin/flock" <<'FLOCK'
#!/bin/sh
read -r stamp _ <"$LW_UPTIME_FILE"
now=${stamp%%.*}
if [ "$LW_CHECK_CASE" = silent-lock ]; then start=1127 end=1131; else start=1167 end=1184; fi
if [ "$*" = '-n 7' ] && [ "$now" -ge "$start" ] && [ "$now" -lt "$end" ]; then
    : >"$LW_TEST/held-band-lock"
    exit 1
fi
exec /usr/bin/flock "$@"
FLOCK
    chmod +x "$T/bin/flock"
fi
export PATH="$T/bin:$PATH"
auto_run 1240
case $1 in
    silent-lock)
        [ -e "$T/held-band-lock" ] || lw_fail 'second silent slot never hit the busy lock'
        check_log 'check failed'
        check_log 'check passed' 0
        lw_expect_eq "$(baseline)" 1131 'silence committed once the lock cleared'
        ;;
    *)
        if [ "$1" = late-read ]; then
            [ -e "$T/poll-delay" ] || lw_fail 'pre-slot mask poll was never delayed'
            [ -e "$T/delayed-read" ] || lw_fail 'post-check mask read was never delayed'
        else
            [ -e "$T/held-band-lock" ] || lw_fail 'last clean slot never hit the busy lock'
        fi
        check_log 'check passed with planned end 3867'
        check_log 'check failed' 0
        has_record
        mask_is 80000
        ;;
esac
echo ok

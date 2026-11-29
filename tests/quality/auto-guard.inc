. /fw/tests/quality/auto.inc
case $1 in
    band) echo '41 60001 20' >"$T/cell"; reason='band outside skip list' ;;
    registered) echo 2 >"$T/reg"; reason='modem not registered' ;;
    foreign) echo C0 >"$T/mask"; reason='foreign mask' ;;
    mark)
        mkdir -p /var/run/lw-family
        echo 1130 >/var/run/lw-family/negotiating
        reason='session changing'
        ;;
    lock)
        cat >"$T/tick-hook" <<'HOOK'
[ "$now" -lt 1100 ] || : >"$LW_TEST/closed"
HOOK
        mkdir -p "$T/bin"
        cat >"$T/bin/flock" <<'FLOCK'
#!/bin/sh
if [ "$*" = '-n 7' ] && [ -f "$LW_TEST/closed" ]; then exit 1; fi
exec /usr/bin/flock "$@"
FLOCK
        chmod +x "$T/bin/flock"
        export PATH="$T/bin:$PATH"
        reason='band mask lock busy'
        ;;
esac
auto_run 1120
[ -z "$(candidate)" ]
no_record
check_log "$reason"
echo ok

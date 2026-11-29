# R96: AT children cannot prolong the band lock after a worker is killed.
. /fw/tests/quality/auto.inc
cat >>"$T/at-hook" <<'HOOK'
case $command in
    'AT+ZCELLINFO?' | 'AT+CEREG?')
        [ "$(readlink /proc/$$/fd/7 2>/dev/null)" != /tmp/lw-bands.lock ] ||
            printf '%s\n' "$command" >>"$LW_TEST/band-fd-leaks"
        ;;
esac
HOOK
auto_run 1110
lw_expect_eq "$(candidate)" 1100 'preflight ran'
[ ! -s "$T/band-fd-leaks" ] || lw_fail 'AT child inherited the band lock'
echo ok

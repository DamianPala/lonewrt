# R95e/R95g: twelve starts persist over a process restart and expire by uptime.
. /fw/tests/quality/auto.inc
mkdir -p "$Q"
{
    echo '40012 0 0'
    for n in $(seq 40001 40012); do echo "start $n"; done
} >"$Q/outcomes"
lw_uptime_set 126180
auto_run 126300
auto_run 126400
[ -z "$(candidate)" ]
check_log 'daily limit'
lw_uptime_set 126410
auto_run 126540
lw_expect_eq "$(candidate | wc -l)" 1 'new candidate after the oldest record expired'
echo ok

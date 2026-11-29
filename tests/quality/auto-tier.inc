. /fw/tests/quality/auto.inc
mkdir -p "$Q"
case $1 in
    again) tier=1; duration=7200; hours=11 ;;
    third) tier=2; duration=21600; hours=11 ;;
    expired) tier=2; duration=2700; hours=13 ;;
esac
last=$((100000 - hours * 3600))
{
    echo '50000 0 1'
    echo 'start 50000'
    echo "cell 50000 $last 41/60001 $tier"
} >"$Q/outcomes"
lw_uptime_set 100000
auto_run 100140
grep -q "length=$duration" "$T/syslog"
check_log "check passed with planned end $((100127 + duration))"
wait_state 0 0
echo ok

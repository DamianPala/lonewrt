# R97e: a malformed or linked record must not start an off worker.
. /fw/tests/quality/auto.inc
uci set lonewrt.modem.quality=off
mkdir -p "$Q"
echo '1100 80004 80000 41/60001 3 held 1 3827 garbage' >"$Q/record"
auto_run 1150
[ ! -s "$T/procd" ]
[ ! -s "$T/at-calls" ]
echo ok

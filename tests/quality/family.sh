. /fw/tests/quality/helpers.inc
lw_session v6
run 1
grep -q -- '-6 -c 1 -W 2 -I wwan0' "$T/ping-calls"
lw_session v6clat
run 1
grep -q -- '-4 -c 1 -W 2 -I 464-wwan_6_4' "$T/ping-calls"
echo ok

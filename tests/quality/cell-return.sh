. /fw/tests/quality/helpers.inc
burst 1060 30 30 30
burst 1120 220 220 220
burst 1180 220 30 30
echo '44 60001 3' >"$T/cell.1160"
run 4
moves 0
[ "$(logs 'serving cell changed')" = 1 ] || lw_fail "preflight did not observe the other cell"
echo ok

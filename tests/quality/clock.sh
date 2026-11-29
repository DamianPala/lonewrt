. /fw/tests/quality/helpers.inc
slow
mkdir -p "$T/bin"
cat >"$T/bin/date" <<'DATE'
#!/bin/sh
cat "$LW_TEST/wall"
DATE
chmod +x "$T/bin/date"
export PATH="$T/bin:$PATH"
echo 500000 >"$T/wall"
run 2
moves 1
echo 672800 >"$T/wall"
lw_uptime_set 2400
run 2
moves 1
echo 500000 >"$T/wall"
lw_uptime_set 3680
run 3
moves 1
lw_uptime_set 4060
run 2
moves 2
echo ok

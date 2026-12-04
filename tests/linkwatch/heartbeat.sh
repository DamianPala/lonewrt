# R49g, D386: at the debug level a short heartbeat `hb <passes>p <bad>bad max=<ms>ms` every 60 min
# while healthy (bad=0 and no suppressed repeats) or after 5 min when bad>0 (or repeats exist);
# the service loop naps LW_LINKWATCH_PERIOD seconds between passes. Healthy passes write nothing
# else, and at the info level nothing at all.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/linkwatch/helpers.inc
. /fw/tests/linkwatch/helpers.inc
beats() {
    if [ -f "$T/syslog.prio" ]; then
        grep -c 'lw-linkwatch: hb ' "$T/syslog.prio" || true
    else
        echo 0
    fi
}

# info level: 130 passes, 11 minutes, silence
lk_setup
LW_LINKWATCH_PASSES=130 lw-linkwatch run
lw_expect_eq "$(cat "$LKS")" "" "syslog of a healthy run at the info level"
lw_expect_eq "$(sort "$T/sleeps" | uniq -c | tr -s ' ')" " 129 sleep 5" "naps of the loop"

# debug level, healthy for 10 min: no heartbeat yet (60 min interval when healthy)
lk_setup
uci set lonewrt.log=log
uci set lonewrt.log.level=debug
uci commit lonewrt
LW_LINKWATCH_PASSES=125 lw-linkwatch run
lw_expect_eq "$(beats)" 0 "no heartbeat in 10 min while healthy"
lw_expect_eq "$(lk_debug_lines)" "" "no debug lines in 10 min while healthy"

# debug level, healthy for 60 min (61 passes x 60 s = 3600 s): one short heartbeat
lk_setup
uci set lonewrt.log=log
uci set lonewrt.log.level=debug
uci commit lonewrt
LW_LINKWATCH_PERIOD=60 LW_LINKWATCH_PASSES=61 lw-linkwatch run
lw_expect_eq "$(beats)" 1 "one heartbeat after 60 min while healthy"
lk_debug_lines | grep -F 'hb ' | head -n 1 | grep -qF "hb 61p 0bad max=0ms" ||
    lw_fail "healthy heartbeat: $(lk_debug_lines)"

# debug level, one slow answer in the first 5 minutes: bad heartbeat at 5 min, then quiet at 10 min
lk_setup
uci set lonewrt.log=log
uci set lonewrt.log.level=debug
uci commit lonewrt
# nap 10 plants the slow answer, nap 11 takes it away again
cat >"$T/on-sleep" <<'HOOK'
#!/bin/sh
n=$(cat /lwtest/naps 2>/dev/null || echo 0)
n=$((n + 1))
echo $n >/lwtest/naps
[ "$n" != 10 ] || echo '@SLOW 4' >/lwtest/uqmi/q-data
[ "$n" != 11 ] || rm -f /lwtest/uqmi/q-data
HOOK
chmod +x "$T/on-sleep"
LW_LINKWATCH_PASSES=125 lw-linkwatch run
lw_expect_eq "$(beats)" 1 "only one heartbeat in 10 min (bad window at 5 min, healthy next 5 min)"
lk_debug_lines | grep -F 'hb ' | head -n 1 | grep -qF "hb 61p 1bad max=4000ms" ||
    lw_fail "bad heartbeat: $(lk_debug_lines | grep -F 'hb ')"
# the slow call itself is in the log, and there is nothing else: no line of a healthy pass
lw_expect_eq "$(lk_debug_lines | grep -vcF -e 'lw-linkwatch: hb ' -e 'uqmi data: answer')" 0 "other lines of the watcher"
lk_debug_lines | grep -qF "uqmi data: answer '\"connected\"', exit 0, 4000 ms" || lw_fail "no line for the slow call"
lw_expect_eq "$(grep -c ' lw-linkwatch: ' "$LKS")" "$(lk_debug_lines | wc -l | tr -d ' ')" "no info line in the run"

# a different period
lk_setup
LW_LINKWATCH_PERIOD=7 LW_LINKWATCH_PASSES=3 lw-linkwatch run
lw_expect_eq "$(cat "$T/sleeps")" "sleep 7
sleep 7" "naps with LW_LINKWATCH_PERIOD=7"
echo ok

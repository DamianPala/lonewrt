# R49b, R49g, D386: only the exact answers of the measured failure start an incident. An empty
# answer, garbage, a failing uqmi, one that hangs (the timeout around it ends it) and a call that is
# not lost (settings with an address, the data status of another word) lead to no action: no start,
# no clear, no signal, no ifup, no info line. At the debug level, lk_uqmi errors are not followed by
# a duplicate `no usable answer` line, and consecutive identical errors are deduplicated with a
# repeat count on change, in the heartbeat or on return to connected. At info level none is logged.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/linkwatch/helpers.inc
. /fw/tests/linkwatch/helpers.inc

# case NAME KIND ANSWER...: the world is lost; the answers of KIND are scripted
try() {
    lk_setup
    lk_lost
    printf '%s\n' "$3" >"$T/uqmi/q-$2"
    # a uqmi call without its timeout would hang on @HANG: a FAIL here, not a stuck test
    rc=0
    timeout 30 lw-linkwatch once || rc=$?
    lw_expect_eq "$rc" 0 "exit code of the pass with $1"
    lk_no_action "$1"
}

try "empty data status" data @EMPTY
try "garbage data status" data 'garbage'
try "failing data status" data @FAIL
try "hanging data status" data @HANG
try "unknown data status" data '"suspended"'
# lost by the data status, but the settings say something else
try "empty settings" settings @EMPTY
try "garbage settings" settings 'Out of call'
try "failing settings" settings @FAIL
try "hanging settings" settings @HANG
try "settings with an address" settings '{"ipv4":{"ip":"10.9.9.9"}}'
try "a different error in the settings" settings '"Call failed"'

# no client in the data of netifd: nothing to ask
lk_setup
lk_lost
printf '{"up":true,"l3_device":"wwan0"}\n' >"$T/ifstatus/wwan.json"
lw-linkwatch once
lk_no_action "without cid_4"
lw_expect_eq "$(lk_calls_of --set-client-id)" 0 "client calls without cid_4"

# the levels: info says nothing, debug names the answer (fast non-empty garbage: lk_uqmi silent)
lk_setup
lk_lost
echo garbage >"$T/uqmi/q-data"
lw-linkwatch once
lw_expect_eq "$(lk_debug_lines)" "" "debug lines at the info level"
uci set lonewrt.log=log
uci set lonewrt.log.level=debug
uci commit lonewrt
lw-linkwatch once
lk_debug_lines | grep -qF "lw-linkwatch: data status: no usable answer 'garbage', no action" ||
    lw_fail "debug line: $(lk_debug_lines)"
lw_expect_eq "$(lk_info)" 1 "log lines of the watcher: only the debug one"

# R49g, D386: when lk_uqmi already logged a failed/empty call, no second `no usable answer` line
for kind_ans in "data:@FAIL" "data:@EMPTY" "settings:@FAIL" "settings:@EMPTY"; do
    kind=${kind_ans%%:*}
    ans=${kind_ans#*:}
    lk_setup
    lk_lost
    uci set lonewrt.log=log
    uci set lonewrt.log.level=debug
    uci commit lonewrt
    echo "$ans" >"$T/uqmi/q-$kind"
    lw-linkwatch once
    lw_expect_eq "$(lk_debug_lines | wc -l | tr -d ' ')" 1 "single debug line for $kind $ans: $(lk_debug_lines)"
    lk_debug_lines | grep -qF "uqmi $kind: answer ''" || lw_fail "missing lk_uqmi line for $kind $ans"
done

# R49g, D386: consecutive identical errors deduplicated: first line, flush on text change, flush on
# return to connected
lk_setup
uci set lonewrt.log=log
uci set lonewrt.log.level=debug
uci commit lonewrt
echo '@FAIL' >"$T/uqmi/q-data"
cat >"$T/on-sleep" <<'HOOK'
#!/bin/sh
n=$(cat /lwtest/naps 2>/dev/null || echo 0)
n=$((n + 1))
echo $n >/lwtest/naps
# passes 1..5: @FAIL (4 repeats); passes 6..9: garbage (3 repeats); pass 10: connected
[ "$n" != 5 ] || echo 'garbage' >/lwtest/uqmi/q-data
[ "$n" != 9 ] || rm -f /lwtest/uqmi/q-data
HOOK
chmod +x "$T/on-sleep"
LW_LINKWATCH_PASSES=10 lw-linkwatch run
lw_expect_eq "$(lk_debug_lines | grep -cF "uqmi data: answer '', exit 1")" 1 "one @FAIL line across 5 passes"
lw_expect_eq "$(lk_debug_lines | grep -cF "last error repeated 4x")" 1 "repeat count flushed on text change"
lw_expect_eq "$(lk_debug_lines | grep -cF "data status: no usable answer 'garbage', no action")" 1 "one garbage line across 4 passes"
lw_expect_eq "$(lk_debug_lines | grep -cF "last error repeated 3x")" 1 "repeat count flushed on return to connected"
lw_expect_eq "$(lk_debug_lines | wc -l | tr -d ' ')" 4 "exact 4 debug lines in dedup sequence: $(lk_debug_lines)"

# R49g, D386: sustained error across a 5-min heartbeat logs once + repeat count in heartbeat
lk_setup
uci set lonewrt.log=log
uci set lonewrt.log.level=debug
uci commit lonewrt
echo '@FAIL' >"$T/uqmi/q-data"
LW_LINKWATCH_PASSES=62 lw-linkwatch run
lw_expect_eq "$(lk_debug_lines | grep -cF "uqmi data: answer '', exit 1")" 1 "one @FAIL line across 5 min"
lk_debug_lines | grep -qE 'lw-linkwatch: hb 61p 61bad max=[0-9]+ms rep=60$' ||
    lw_fail "heartbeat with repeat count: $(lk_debug_lines)"
lw_expect_eq "$(lk_debug_lines | wc -l | tr -d ' ')" 2 "only error line + heartbeat in 5-min flood"

# R49g, D386: fast garbage is no bad call, yet its repeats bring the heartbeat to 5 min
lk_setup
uci set lonewrt.log=log
uci set lonewrt.log.level=debug
uci commit lonewrt
echo garbage >"$T/uqmi/q-data"
LW_LINKWATCH_PASSES=62 lw-linkwatch run
lk_debug_lines | grep -qE 'lw-linkwatch: hb 61p 0bad max=[0-9]+ms rep=60$' ||
    lw_fail "heartbeat of repeats without a bad call: $(lk_debug_lines)"

# R49g, D386: the IPv6 call of a healthy IPv4 pass: lk_uqmi's line only, no second line
for ans in @FAIL @EMPTY; do
    lk_setup
    lk_dual
    uci set lonewrt.log=log
    uci set lonewrt.log.level=debug
    uci commit lonewrt
    printf '"connected"\n%s\n' "$ans" >"$T/uqmi/q-data"
    lw-linkwatch once
    lw_expect_eq "$(lk_debug_lines | wc -l | tr -d ' ')" 1 "single debug line for data6 $ans: $(lk_debug_lines)"
    lk_debug_lines | grep -qF "uqmi data6: answer ''" || lw_fail "missing lk_uqmi line for data6 $ans"
done
echo ok

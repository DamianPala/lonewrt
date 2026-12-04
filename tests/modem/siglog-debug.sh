# R29c, D385: at the debug level lw-siglog writes a short, self-describing entry to syslog
# (daemon.debug, tag lw-siglog) only on the first run after boot, every 60 min (uptime clock) and
# on meaningful change, keeping its state in /tmp only. /tmp/lw-signal.log keeps its verbatim R28
# format at both levels, and the info level writes nothing to syslog.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/modem/helpers.inc
. /fw/tests/modem/helpers.inc
modem_setup ''
L=/tmp/lw-signal.log
S=/tmp/lw-siglog.state

# Local wrappers for ping and wg so this test can vary RTT, loss and WG handshake age precisely.
mkdir -p "$T/bin"
cat >"$T/bin/ping" <<'EOF'
#!/bin/sh
T=${LW_TEST:-/lwtest}
fam=4
for a in "$@"; do
    case $a in -6) fam=6 ;; esac
done
loss=$(cat "$T/ping-loss-$fam" 2>/dev/null || echo 0)
rtt=$(cat "$T/ping-rtt-$fam" 2>/dev/null || echo 36.459)
if [ "$loss" = 100 ]; then
    echo "3 packets transmitted, 0 packets received, 100% packet loss"
    exit 1
fi
recv=3
[ "$loss" = 0 ] || recv=1
echo "3 packets transmitted, $recv packets received, ${loss}% packet loss"
echo "round-trip min/avg/max = 20.000/${rtt}/50.000 ms"
[ "$loss" = 0 ]
EOF
cat >"$T/bin/wg" <<'EOF'
#!/bin/sh
T=${LW_TEST:-/lwtest}
[ -f "$T/wg-age" ] || exit 0
age=$(cat "$T/wg-age")
[ -n "$age" ] || exit 0
printf 'PEERKEY=\t%s\n' "$(($(date +%s) - age))"
EOF
chmod +x "$T/bin/ping" "$T/bin/wg"
PATH="$T/bin:$PATH"
export PATH

set_modem() {
    cat >"$T/modemdata.json" <<EOF
[{"device":"ZTE MF289F"},{"registration":"1"},{"mode":"$1","addon":[
{"key":"Primary band","value":"$2"},{"key":"(S1) band","value":"$3"},
{"key":"RSRP","value":"$4 dBm"},{"key":"RSRQ","value":"$5 dB"},{"key":"SINR","value":"$6 dB"},
{"key":"RSSI","value":"$7 dBm"},{"key":"PCI","value":"$8"}]}]
EOF
}

reset_world() {
    echo 6,0,0 >"$T/modem/zsnt"
    set_modem "LTE-A B3 (1800 MHz) / B1 (2100 MHz)" "B3 (1800 MHz) @20 MHz" "B1 (2100 MHz) @10 MHz" -85 -14 5.4 -53 157
    echo 0 >"$T/ping-loss-4"
    echo 36.459 >"$T/ping-rtt-4"
    echo 0 >"$T/ping-loss-6"
    echo 21.500 >"$T/ping-rtt-6"
    echo 10 >"$T/wg-age"
    uci -q batch <<'UCI'
set network.wg0=interface
set network.wg0.proto=wireguard
delete network.wg0.disabled
commit network
UCI
    lw_session v4
}

sig_count() { grep -c '^daemon\.debug lw-siglog: ' "$T/syslog.prio" || :; }
sig_last() { grep '^daemon\.debug lw-siglog: ' "$T/syslog.prio" | tail -n 1 | sed 's/^daemon\.debug lw-siglog: //'; }

reset_world
uci set lonewrt.log=log

# 1. info level: RAM log grows, syslog stays empty, no state file written
uci set lonewrt.log.level=info
uci commit lonewrt
rm -f "$S"
lw-siglog
lw_expect_eq "$(wc -l <"$L" | tr -d ' ')" 1 "lines in RAM log at info"
lw_expect_eq "$(cat "$T/syslog")" "" "syslog at info"
[ ! -e "$S" ] || lw_fail "state file written at info level"

# 2. debug level, first run after boot: short self-describing format in syslog, verbatim R28 in RAM
uci set lonewrt.log.level=debug
uci commit lonewrt
lw_uptime_set 1000
lw-siglog
lw_expect_eq "$(wc -l <"$L" | tr -d ' ')" 2 "lines in RAM log after first debug run"
tail -n 1 "$L" | grep -q 'zsnt=6 net=LTE-A_B3_(1800_MHz)_/_B1_(2100_MHz) pb=B3(1800MHz) s1=B1(2100MHz) rsrp=-85dBm ' ||
    lw_fail "RAM log lost verbatim R28 format: $(tail -n 1 "$L")"
lw_expect_eq "$(sig_count)" 1 "syslog lines after first debug run"
lw_expect_eq "$(sig_last | sed 's/ wg=[0-9]*s/ wg=10s/')" \
    "zsnt=6 net=LTE-A/B3+B1 pci=157 rsrp=-85 rsrq=-14 sinr=5.4 rssi=-53 loss=0% rtt=36 wg=10s" \
    "short syslog format on first run"
[ -f "$S" ] || lw_fail "state file missing in /tmp"

# 3. No change and sub-threshold drift: no new syslog line
lw_uptime_add 300
lw-siglog
lw_expect_eq "$(sig_count)" 1 "no syslog line when unchanged"

lw_uptime_add 300
set_modem "LTE-A B3 (1800 MHz) / B1 (2100 MHz)" "B3 (1800 MHz) @20 MHz" "B1 (2100 MHz) @10 MHz" -89 -15 9.3 -55 157
echo 85.4 >"$T/ping-rtt-4"
echo 240 >"$T/wg-age"
lw-siglog
lw_expect_eq "$(sig_count)" 1 "no syslog line on sub-threshold drift (|dRSRP|=4, |dSINR|=3.9, |dRTT|=49, wg=240s)"
lw_expect_eq "$(wc -l <"$L" | tr -d ' ')" 4 "RAM log still got every 5-min line"

# 4. Hourly baseline after 3600 s without crossing change thresholds
lw_uptime_add 3000
lw-siglog
lw_expect_eq "$(sig_count)" 2 "hourly baseline line emitted after 60 min"

# Re-baseline for individual trigger tests
reset_world
rm -f "$S"
: >"$T/syslog"
: >"$T/syslog.prio"
lw_uptime_set 1000
lw-siglog
lw_expect_eq "$(sig_count)" 1 "baseline count"
n=1
expect_emit() {
    lw_uptime_add 300
    lw-siglog
    n=$((n + 1))
    lw_expect_eq "$(sig_count)" "$n" "trigger: $1"
}
expect_quiet() {
    lw_uptime_add 300
    lw-siglog
    lw_expect_eq "$(sig_count)" "$n" "quiet: $1"
}

# 5. Trigger: mode (zsnt)
echo 0,0,0 >"$T/modem/zsnt"
expect_emit "zsnt 6 -> 0"
echo 6,0,0 >"$T/modem/zsnt"
expect_emit "zsnt 0 -> 6"

# 6. Trigger: RAT and bands (pb / s1)
set_modem "LTE B3 (1800 MHz)" "B3 (1800 MHz) @20 MHz" "" -85 -14 5.4 -53 157
expect_emit "RAT LTE-A -> LTE and s1 dropped"
lw_expect_eq "$(sig_last | sed 's/ wg=[0-9]*s/ wg=10s/')" \
    "zsnt=6 net=LTE/B3 pci=157 rsrp=-85 rsrq=-14 sinr=5.4 rssi=-53 loss=0% rtt=36 wg=10s" \
    "single-band net format"
set_modem "LTE B20 (800 MHz)" "B20 (800 MHz) @10 MHz" "" -85 -14 5.4 -53 157
expect_emit "primary band B3 -> B20"
set_modem "LTE-A B20 (800 MHz) / B7 (2600 MHz)" "B20 (800 MHz) @10 MHz" "B7 (2600 MHz) @20 MHz" -85 -14 5.4 -53 157
expect_emit "secondary band added"

# 7. Trigger: PCI
set_modem "LTE-A B20 (800 MHz) / B7 (2600 MHz)" "B20 (800 MHz) @10 MHz" "B7 (2600 MHz) @20 MHz" -85 -14 5.4 -53 200
expect_emit "PCI 157 -> 200"

# 8. Trigger: |dRSRP| >= 5 (cumulative from last logged)
set_modem "LTE-A B20 (800 MHz) / B7 (2600 MHz)" "B20 (800 MHz) @10 MHz" "B7 (2600 MHz) @20 MHz" -89 -14 5.4 -53 200
expect_quiet "RSRP -85 -> -89 (|d|=4)"
set_modem "LTE-A B20 (800 MHz) / B7 (2600 MHz)" "B20 (800 MHz) @10 MHz" "B7 (2600 MHz) @20 MHz" -90 -14 5.4 -53 200
expect_emit "RSRP cumulative -85 -> -90 (|d|=5)"

# 9. Trigger: |dSINR| >= 4
set_modem "LTE-A B20 (800 MHz) / B7 (2600 MHz)" "B20 (800 MHz) @10 MHz" "B7 (2600 MHz) @20 MHz" -90 -14 9.3 -53 200
expect_quiet "SINR 5.4 -> 9.3 (|d|=3.9)"
set_modem "LTE-A B20 (800 MHz) / B7 (2600 MHz)" "B20 (800 MHz) @10 MHz" "B7 (2600 MHz) @20 MHz" -90 -14 9.4 -53 200
expect_emit "SINR 5.4 -> 9.4 (|d|=4.0)"

# 10. Trigger: loss > 0 and return to 0%
echo 50 >"$T/ping-loss-4"
expect_emit "loss 0% -> 50%"
echo 100 >"$T/ping-loss-4"
expect_emit "loss 50% -> 100%"
echo 0 >"$T/ping-loss-4"
expect_emit "loss 100% -> 0%"
expect_quiet "loss stays 0%"

# 11. Trigger: RTT >= 100, recovery below 100, and |dRTT| >= 50
echo 105.4 >"$T/ping-rtt-4"
expect_emit "RTT >= 100 (105)"
echo 60.2 >"$T/ping-rtt-4"
expect_emit "RTT recovery 105 -> 60"
echo 10.0 >"$T/ping-rtt-4"
expect_emit "|dRTT| >= 50 (60 -> 10)"
echo 59.0 >"$T/ping-rtt-4"
expect_quiet "|dRTT| = 49 (10 -> 59)"

# 12. Trigger: dual-stack IPv6 fields and IPv6 loss/RTT triggers
lw_session dual
expect_emit "dual-stack adds loss6/rtt6"
sig_last | grep -q ' loss6=0% rtt6=22 ' || lw_fail "dual-stack short line missing loss6/rtt6: $(sig_last)"
echo 100 >"$T/ping-loss-6"
expect_emit "IPv6 loss > 0"
echo 0 >"$T/ping-loss-6"
expect_emit "IPv6 loss back to 0%"
echo 120.0 >"$T/ping-rtt-6"
expect_emit "IPv6 RTT >= 100"
echo 21.500 >"$T/ping-rtt-6"
expect_emit "IPv6 RTT recovery"
lw_session v4
expect_emit "back to IPv4-only"

# 13. Trigger: WG age > 240 or unknown while WG is on; omitted and quiet when WG is off
echo 250 >"$T/wg-age"
expect_emit "WG age > 240s"
expect_quiet "WG stays stale (no repeat until recovery or hourly)"
rm -f "$T/wg-age"
expect_quiet "WG still bad (stale -> unknown)"
echo 10 >"$T/wg-age"
expect_emit "WG recovered"
rm -f "$T/wg-age"
expect_emit "WG unknown while WG on"
sig_last | grep -q ' wg=?$' || lw_fail "missing wg=? while WG on: $(sig_last)"

# Turn WireGuard off: wg= omitted and unknown handshake does not keep triggering
uci set network.wg0.disabled=1
uci commit network
expect_emit "WG turned off (recovers from wg_bad)"
! sig_last | grep -q ' wg=' || lw_fail "wg= present while WG off: $(sig_last)"
expect_quiet "WG off stays quiet without handshake"

echo ok

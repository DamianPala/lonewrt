# R110d, R110e, R14h, R128c, R128d, R110a, R111f: what lw-internet-action state says about the live link state: the
# watcher's loss mark (`lost.newer`, `lost.active`, its time and `~`, `lte_online`), the carrier of the router's
# Wi-Fi client (`backup.connected`) and a signal log line that is too old. The mark is read only from a guarded
# directory and one that does not parse is absent; the program still runs no command and writes nothing (R109d).
# Every number and name is made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup

ACT=/usr/libexec/lw-internet-action
W=1800000000
UP=5000
STATUS=/tmp/lw-link.status
FAIL_STATE=/etc/wwan-recover.state
SIGLOG=/tmp/lw-signal.log
MARKDIR=/var/run/lw-linkwatch
MARK=$MARKDIR/lost
EDGE=/tmp/lw-edge
NETSYS=$T/sys
export LW_LINK_WALL=$T/wall LW_LINK_BOOT_ID=$T/boot_id LW_INTERNET_NETSYS=$NETSYS
export LW_INTERNET_TS_BIN=/nonexistent/lw-tailscale
echo boot-a >"$T/boot_id"

wall() { echo "$1" >"$T/wall"; }
ntp_on() { mkdir -p /var/state && echo synced >/var/state/dnsmasqsec; }
ntp_off() { rm -f /var/state/dnsmasqsec; }
local_of() { date -d "@$1" '+%Y-%m-%d %H:%M'; }
stamp() { date -d "@$1" '+%Y-%m-%d_%H:%M:%S'; }
clean() {
    rm -rf "$STATUS" "$FAIL_STATE" "$SIGLOG" "$MARKDIR" "$EDGE" "$NETSYS" /etc/lw-link.outage /tmp/lw-link.first
    wall "$W"
    lw_uptime_set "$UP"
    ntp_on
}
# status TIME RESULT NETWORK [EXTRA LINE...]
status() {
    printf 'time=%s\nresult=%s\nnetwork=%s\n' "$1" "$2" "$3" >"$STATUS"
    shift 3
    [ $# -eq 0 ] || printf '%s\n' "$@" >>"$STATUS"
}
# mark LINE: the watcher's mark in a directory of root, mode 0700
mark() {
    mkdir -p "$MARKDIR"
    chmod 700 "$MARKDIR"
    printf '%s\n' "$1" >"$MARK"
}
jv() { jsonfilter -s "$OUT" -e "$1" || :; }
state() {
    OUT=$("$ACT" state 2>"$T/act.err") || lw_fail "state exited $?"
}
# live NAME EXPECT: row, lost.newer, lost.active and lte_online in one string
live() {
    state
    lw_expect_eq "$(jv '@.row')|$(jv '@.lost.newer')|$(jv '@.lost.active')|$(jv '@.lte_online')" "$2" "$1"
}

# --- R110d: the mark and the newest cycle ------------------------------------------------------------------
clean
status $((W - 60)) online LTE
live "no mark" "7|false|false|true"
lw_expect_eq "$(jv '@.lost.since.at')" 0 "no mark: no time"

# the cycle was at uptime 4940; a loss found later is newer
mark "$((W - 30)) 1 4970"
live "mark after the cycle" "7|true|true|false"
lw_expect_eq "$(jv '@.lost.since.at')" $((W - 30)) "the time of the loss"
lw_expect_eq "$(jv '@.lost.since.local')" "$(local_of $((W - 30)))" "the time of the loss, local"
lw_expect_eq "$(jv '@.lost.since.approx')" false "the clock was set then"
mark "$((W - 120)) 1 4880"
live "mark before the cycle" "7|false|false|true"
mark "$((W - 60)) 1 4940"
live "mark in the second of the cycle" "7|false|false|true"
# a mark without its uptime second (the first two fields) is compared by the wall time
mark "$((W - 30)) 1"
live "two-field mark after the cycle" "7|true|true|false"
mark "$((W - 120)) 1"
live "two-field mark before the cycle" "7|false|false|true"

# R40b: `~` while NTP had not set the clock when the watcher found the loss
mark "$((W - 30)) 0"
live "two-field mark found before NTP" "7|true|true|false"
lw_expect_eq "$(jv '@.lost.since.approx')" true "the time is approximate"
# with the uptime second and a clock that is set now the time is dated from it, as rows 5 and 6 are
mark "$((W - 9000)) 0 4970"
live "mark found before NTP, clock set now" "7|true|true|false"
lw_expect_eq "$(jv '@.lost.since.at')" $((W - 30)) "dated from the uptime"
lw_expect_eq "$(jv '@.lost.since.approx')" false "no tilde once the clock is set and the loss is dated"
ntp_off
status $((W - 60)) online LTE
mark "$((W - 30)) 0 4970"
live "no NTP yet" "7|true|true|false"
lw_expect_eq "$(jv '@.lost.since.approx')" true "no NTP yet: approximate"
ntp_on

# no cycle in this boot: the row of R110d stands above row 2
clean
mark "$((W - 30)) 1 4970"
live "no status in this boot, a mark" "2|true|true|false"
rm -rf "$MARKDIR"
live "no status in this boot, no mark" "2|false|false|false"
# the first 10 min after a start: an offline cycle and no failure state
clean
status $((W - 60)) offline LTE
mark "$((W - 30)) 1 4970"
live "offline cycle, no failure state, a mark" "2|true|true|false"

# --- R110d: where the row does not show ---------------------------------------------------------------------
# a failure state (R21d): rows 3, 5 and 6 stay; the mark is still newer (R110e)
clean
status $((W - 60)) offline LTE $((W - 900))
printf 'cycles=2\nreboots=0\nclass=hang\npassive=0\n' >"$FAIL_STATE"
mark "$((W - 30)) 1 4970"
live "failure state" "6|true|false|false"
# the cycle after the mark ends the claim
mark "$((W - 90)) 1 4910"
live "failure, mark before the cycle" "6|false|false|false"
# automatic mode: the EDGE sample, the EDGE marker
clean
status $((W - 60)) online EDGE
mark "$((W - 30)) 1 4970"
live "EDGE sample" "4|true|false|false"
clean
status $((W - 60)) online LTE
: >"$EDGE"
mark "$((W - 30)) 1 4970"
live "EDGE marker" "7|true|false|false"
rm -f "$EDGE"
# a backup network in use: the row of R128 says it, the mark still counts for R110e
clean
status $((W - 60)) online LTE 'backup=5361766564' "backup_since=$((W - 300))" backup_manual=1
mark "$((W - 30)) 1 4970"
live "backup network in manual use" "7|true|false|false"
# a status that is too old is row 1 and nothing else
clean
status $((W - 1000)) online LTE
mark "$((W - 30)) 1 4970"
live "stale status" "1|false|false|false"
# a status from before ntpd set the clock is the oldest cycle there is
clean
lw_uptime_set 600
status 1000 online LTE
mark "$((W - 30)) 1 570"
live "status from before the clock was set" "7|true|true|false"

# --- the mark is believed only when it parses, in a directory of root that is no link (R14h) ------------------
for bad in '' 'junk' '0 1 4970' "$((W - 30)) 2 4970" "$((W - 30)) 1 4970 extra" "$((W - 30)) x 4970" "$((W - 30)) 1 x" \
    "$((W - 30)) 1 99999" "-5 1 4970" "12345678901 1 4970" "$((W - 30))1 1 4970" "$((W - 30)) 0 04970" \
    "0180000000 1 4970"; do
    clean
    status $((W - 60)) online LTE
    mark "$bad"
    live "unparsable mark '$bad'" "7|false|false|true"
done
clean
status $((W - 60)) online LTE
mark "$((W - 30)) 1 4970"
printf '%s\n' "$((W - 20)) 1 4980" >>"$MARK"
live "a mark of two lines" "7|false|false|true"
clean
status $((W - 60)) online LTE
mkdir -p /tmp/elsewhere
printf '%s\n' "$((W - 30)) 1 4970" >/tmp/elsewhere/lost
ln -s /tmp/elsewhere "$MARKDIR"
live "a link as the marker directory" "7|false|false|true"
rm -f "$MARKDIR"
mkdir -p "$MARKDIR"
ln -s /tmp/elsewhere/lost "$MARK"
live "a link as the mark" "7|false|false|true"
rm -rf "$MARKDIR" /tmp/elsewhere
mkdir -p "$MARK"
live "a directory as the mark" "7|false|false|true"
rm -rf "$MARKDIR"
# a directory that is not root's
clean
status $((W - 60)) online LTE
mark "$((W - 30)) 1 4970"
# the sandbox may map no other user; then the links above are the whole check of the guard
if chown 1000:1000 "$MARKDIR" 2>/dev/null; then
    live "a marker directory of another owner" "7|false|false|true"
fi

# --- R128c: the carrier of the router's Wi-Fi client ----------------------------------------------------------
clean
status $((W - 60)) online LTE 'backup=5361766564' "backup_since=$((W - 300))"
carrier() { mkdir -p "$NETSYS/lwbackup0"; printf '%s\n' "$1" >"$NETSYS/lwbackup0/carrier"; }
state
lw_expect_eq "$(jv '@.backup.active')|$(jv '@.backup.connected')" "true|false" "a backup network in use, no carrier file"
carrier 1
state
lw_expect_eq "$(jv '@.backup.connected')" true "carrier 1"
carrier 0
state
lw_expect_eq "$(jv '@.backup.connected')" false "carrier 0"
carrier ''
state
lw_expect_eq "$(jv '@.backup.connected')" false "an empty carrier file"
rm -f "$NETSYS/lwbackup0/carrier"
mkdir "$NETSYS/lwbackup0/carrier"
state
lw_expect_eq "$(jv '@.backup.connected')" false "a carrier that cannot be read"
[ ! -s "$T/act.err" ] || lw_fail "an unreadable carrier wrote to stderr: $(cat "$T/act.err")"
rm -rf "$NETSYS/lwbackup0/carrier"
carrier 0
status $((W - 60)) online LTE 'backup=5361766564' "backup_since=$((W - 300))" backup_manual=1
state
lw_expect_eq "$(jv '@.backup.manual')|$(jv '@.backup.connected')" "true|false" "manual use, carrier 0"
# no backup network in use: the carrier is not looked at
status $((W - 60)) online LTE
state
lw_expect_eq "$(jv '@.backup.active')|$(jv '@.backup.connected')" "false|true" "no backup network: connected is not a fault"

# --- R111f: a signal log line older than 11 min ----------------------------------------------------------------
clean
status $((W - 60)) online LTE
LINE='zsnt=6 net=LTE-A_B3_(1800_MHz)_/_B1_(2100_MHz) pb=B3(1800_MHz) s1=B1(2100_MHz) rsrp=-95dBm rsrq=-10dB sinr=12dB rssi=-65dBm pci=157 loss=0% rtt=41.4 wg_age=?'
line_at() { printf '%s %s\n' "$(stamp "$1")" "$LINE" >"$SIGLOG"; }
line_at $((W - 600))
state
lw_expect_eq "$(jv '@.net')|$(jv '@.signal')|$(jv '@.rsrp')|$(jv '@.ping')" "4G+|good|-95|41" "a line of 10 min is the present"
line_at $((W - 660))
state
lw_expect_eq "$(jv '@.net')" 4G+ "a line of exactly 11 min still counts"
line_at $((W - 720))
state
lw_expect_eq "$(jv '@.net')|$(jv '@.bands')|$(jv '@.signal')|$(jv '@.rsrp')|$(jv '@.sinr')|$(jv '@.ping')" "||unknown|||" "a line of 12 min reads unknown"
lw_expect_eq "$(jv '@.check.at')|$(jv '@.check.local')" "$((W - 720))|$(local_of $((W - 720)))" "the time of the last check stays"
lw_expect_eq "$(jv '@.row')" 7 "the row does not follow the signal log"

# --- R109d: still no command and no write -------------------------------------------------------------------------
clean
status $((W - 60)) online LTE 'backup=5361766564' "backup_since=$((W - 300))"
mark "$((W - 30)) 1 4970"
carrier 0
touch "$T/ref"
sleep 1
state
lw_expect_eq "$(find "$MARKDIR" /tmp /etc -newer "$T/ref" 2>/dev/null | tr '\n' ' ')" "" "no file written or touched"
echo ok

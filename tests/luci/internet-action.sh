# The program behind the Overview widget Internet and Status > Internet, /usr/libexec/lw-internet-action
# (SPEC R109d, R110, R110a, R111a to R111d, R112, R112a, D401): every row of the table of R110 from planted
# files, the scenario of R110a (a hang, an unreadable file, readable again), a status that is too old or does
# not parse, no status in this boot, a SIM that wants its PIN and one that does not, the values of R111a to
# R111d with the unknown ones empty, `~` where the clock was not set, and that the program runs no modem
# command and writes nothing. Every number, name and time is made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup

ACT=/usr/libexec/lw-internet-action
W=1800000000
STATUS=/tmp/lw-link.status
FAIL_STATE=/etc/wwan-recover.state
OUTAGE=/etc/lw-link.outage
CLOSING=/tmp/lw-link.close
BOOT=/tmp/lw-link.boot
FIRST=/tmp/lw-link.first
SIGLOG=/tmp/lw-signal.log
QDIR=/var/run/lw-quality
export LW_LINK_WALL=$T/wall LW_LINK_BOOT_ID=$T/boot_id LW_QUALITY_RUN=$QDIR
export LW_INTERNET_TS_BIN=/nonexistent/lw-tailscale
echo boot-a >"$T/boot_id"

# stand-ins for everything that would touch the modem or the network: a call is a failure of the test
mkdir -p "$T/bin"
for p in sms_tool ping uqmi tailscale ubus logger; do
    printf '#!/bin/sh\necho "%s $*" >>"%s/forbidden"\nexit 1\n' "$p" "$T" >"$T/bin/$p"
    chmod +x "$T/bin/$p"
done
PATH=$T/bin:$PATH
: >"$T/at-calls"
: >"$T/forbidden"

wall() { echo "$1" >"$T/wall"; }
ntp_on() { mkdir -p /var/state && echo synced >/var/state/dnsmasqsec; }
ntp_off() { rm -f /var/state/dnsmasqsec; }
local_of() { date -d "@$1" '+%Y-%m-%d %H:%M'; }
clean() {
    rm -rf "$STATUS" "$FAIL_STATE" "$OUTAGE" "$CLOSING" "$BOOT" "$FIRST" "$SIGLOG" "$QDIR" /etc/lw-build /etc/openwrt_release
    rm -rf /etc/lw-data /var/run/lw-data-off "$T/elsewhere"
    wall "$W"
    lw_uptime_set 5000
    ntp_on
}
# status TIME RESULT NETWORK [FIRST_OFFLINE [CPIN]]
status() {
    {
        printf 'time=%s\nresult=%s\nnetwork=%s\n' "$1" "$2" "$3"
        [ -z "${4:-}" ] || printf 'first_offline=%s\n' "$4"
        [ -z "${5:-}" ] || printf 'cpin=%s\n' "$5"
    } >"$STATUS"
}
# failure CLASS CYCLES REBOOTS PASSIVE
failure() { printf 'cycles=%s\nreboots=%s\nclass=%s\npassive=%s\n' "$2" "$3" "$1" "$4" >"$FAIL_STATE"; }

act() {
    RC=0
    OUT=$("$ACT" "$@" 2>"$T/act.err") || RC=$?
    ERR=$(cat "$T/act.err")
}
# jv EXPR: a value of the reply (jsonfilter)
jv() { jsonfilter -s "$OUT" -e "$1" || :; }
state() {
    act state
    lw_expect_eq "$RC" 0 "state: exit"
    lw_expect_eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 1 "state: one line"
    lw_expect_eq "$(jv '@.ok')$(jv '@.code')" truestate "state: ok and code"
}
row() { state; lw_expect_eq "$(jv '@.row')" "$1" "$2"; }

# --- calls the page never makes -------------------------------------------------------------------------------
for args in '' 'status' 'state now' 'STATE' 'summary'; do
    # shellcheck disable=SC2086
    act $args
    lw_expect_eq "$RC" 2 "usage exit of '$args'"
    lw_expect_eq "$OUT" "" "usage: nothing on stdout for '$args'"
    case $ERR in *"usage: lw-internet-action"*) ;; *) lw_fail "usage line for '$args'" ;; esac
done

# --- the rows of R110 -------------------------------------------------------------------------------------------
clean
row 2 "row 2: nothing planted, no status in this boot"
lw_expect_eq "$(jv '@.signal')" unknown "row 2: no reading is unknown"
lw_expect_eq "$(jv '@.check.at')" 0 "row 2: no signal log line"
failure hang 3 1 0
row 2 "row 2: a failure state from before the restart and no status yet"

# R110 row 2, R17: in the first 10 min after a start the repair writes an offline status and starts no failure
clean
status $((W - 60)) offline LTE
row 2 "row 2: an offline status and no failure state (the grace of the first 10 min)"
status $((W - 60)) offline LTE $((W - 60))
row 2 "row 2: an offline status with a first_offline mark and no failure state"
status $((W - 60)) offline EDGE
row 2 "row 2: offline on EDGE and no failure"
failure hang 0 0 0
row 2 "row 2: a failure state with no cycles counted is no failure"
failure hang 1 0 0
row 6 "row 6: the first cycle of a failure leaves the grace row"
status $((W - 16 * 60)) offline LTE
failure hang 0 0 0
row 1 "row 1: a stale offline status stays row 1 before row 2"

clean
status $((W - 60)) online LTE
row 7 "row 7: online on LTE, no failure"
lw_expect_eq "$(jv '@.network')" LTE "row 7: the network type"

status $((W - 60)) online EDGE
row 4 "row 4: online on EDGE"
for radio in lte 3g 2g unknown invalid; do
    status $((W - 60)) online EDGE
    printf 'radio=%s\n' "$radio" >>/tmp/lw-link.status
    row 4 "row 4: EDGE on $radio"
    expected=$radio
    [ "$radio" != invalid ] || expected=unknown
    lw_expect_eq "$(jv '@.radio')" "$expected" "radio of row 4"
done
failure hang 4 1 0
row 4 "row 4: EDGE with a failure going on stays row 4"

clean
failure sim 3 0 0
status $((W - 60)) offline LTE $((W - 900)) '+CPIN: SIM PIN'
row 3 "row 3: class sim"
lw_expect_eq "$(jv '@.sim_pin')" true "row 3: the modem answered SIM PIN"
status $((W - 60)) offline LTE $((W - 900)) '+CPIN: SIM PUK'
row 3 "row 3: class sim, another answer"
lw_expect_eq "$(jv '@.sim_pin')" false "row 3: SIM PUK is not SIM PIN"
status $((W - 60)) offline LTE $((W - 900)) '+CME ERROR: SIM not inserted'
row 3 "row 3: a pulled SIM"
lw_expect_eq "$(jv '@.sim_pin')" false "row 3: a pulled SIM is not SIM PIN, the card text shows"
status $((W - 60)) offline LTE $((W - 900)) '+CPIN: SIM PIN2'
lw_expect_eq "$(jv '@.sim_pin')" false "row 3: SIM PIN2 is not SIM PIN"
status $((W - 60)) offline LTE $((W - 900))
lw_expect_eq "$(jv '@.sim_pin')" false "row 3: no answer recorded"
state
status $((W - 60)) offline LTE $((W - 900)) '+CPIN: SIM PIN'
failure sim 3 0 0
status $((W - 60)) offline EDGE $((W - 900)) '+CPIN: SIM PIN'
row 3 "row 3 comes before row 4"

clean
failure hang 9 6 1
status $((W - 60)) offline LTE $((W - 7200))
row 5 "row 5: the repair at its limit (passive)"
lw_expect_eq "$(jv '@.since.at')" $((W - 7200)) "row 5: since, as epoch"
lw_expect_eq "$(jv '@.since.local')" "$(local_of $((W - 7200)))" "row 5: since, local"

clean
failure hang 2 2 0
status $((W - 60)) offline LTE $((W - 600))
row 6 "row 6: a failure of class hang, 2 restarts, passive off"
lw_expect_eq "$(jv '@.since.local')" "$(local_of $((W - 600)))" "row 6: since"
lw_expect_eq "$(jv '@.since.approx')" false "row 6: the clock is set, since is exact"
failure unknown 2 0 0
row 6 "row 6: class unknown"
failure account 2 1 0
row 6 "row 6: class account"

# R110a, the scenario: row 6, the state file unreadable (a directory here: root reads any file), row 1, readable again
clean
failure hang 2 2 0
status $((W - 60)) offline LTE $((W - 600))
row 6 "R110a: the failure state is read"
rm "$FAIL_STATE"
mkdir "$FAIL_STATE"
row 1 "R110a: the state file exists and cannot be read: row 1"
lw_expect_eq "$(jv '@.ok')" true "R110a: the program still answers"
rmdir "$FAIL_STATE"
failure hang 2 2 0
row 6 "R110a: readable again, the right row again"
# the status unreadable and garbled
rm "$STATUS"
mkdir "$STATUS"
row 1 "an unreadable status: row 1"
rmdir "$STATUS"
echo 'time=notanumber' >"$STATUS"
row 1 "a status that does not parse: row 1"
: >"$STATUS"
row 1 "an empty status: row 1"
status $((W - 60)) maybe LTE
row 1 "a result that is neither online nor offline: row 1"
status $((W - 60)) offline LTE $((W - 600))
row 6 "a good status again"
# an unreadable failure state without any status is row 1 as well, before row 2
rm "$STATUS" "$FAIL_STATE"
mkdir "$FAIL_STATE"
row 1 "no status and an unreadable failure state: row 1 before row 2"
rmdir "$FAIL_STATE"

# a status older than 15 min
clean
status $((W - 14 * 60)) online LTE
row 7 "a status 14 min old is good"
status $((W - 16 * 60)) online LTE
row 1 "a status 16 min old: row 1"
failure hang 2 2 0
status $((W - 16 * 60)) offline LTE $((W - 2000))
row 1 "a stale status hides the failure rows too"
status $((W - 60)) offline LTE $((W - 600))
row 6 "the next cycle writes a new status: the failure row again"
# a clock that was set after the status was written (R110a, R40b): the status is much older than the clock says
clean
status 1000 online LTE
lw_uptime_set 200
row 7 "a status written before ntpd set the clock, 200 s after start: not stale"
lw_uptime_set 1500
row 1 "the same status 1500 s after start: stale"
ntp_off
wall 1100
lw_uptime_set 200
status 1000 online LTE
row 7 "no synced clock: ages are the clock's own"

# --- the values of R111a: the signal log -----------------------------------------------------------------------------
clean
status $((W - 60)) online LTE
stamp() { date -d "@$1" '+%Y-%m-%d_%H:%M:%S'; }
LINE_AT=$((W - 150))
printf '%s zsnt=6 net=LTE-A_B3_(1800_MHz)_/_B1_(2100_MHz) pb=B3(1800_MHz) s1=B1(2100_MHz) rsrp=-95dBm rsrq=-10dB sinr=12dB rssi=-65dBm pci=157 loss=0%% rtt=41.4 wg_age=?\n' "$(stamp $((LINE_AT - 300)))" >"$SIGLOG"
printf '%s zsnt=6 net=LTE-A_B3_(1800_MHz)_/_B1_(2100_MHz) pb=B3(1800_MHz) s1=B1(2100_MHz) rsrp=-95dBm rsrq=-10dB sinr=12dB rssi=-65dBm pci=157 loss=0%% rtt=41.4 wg_age=?\n' "$(stamp "$LINE_AT")" >>"$SIGLOG"
state
lw_expect_eq "$(jv '@.check.at')" "$LINE_AT" "the newest line decides the time of the last check"
lw_expect_eq "$(jv '@.check.local')" "$(local_of "$LINE_AT")" "the check, local"
lw_expect_eq "$(jv '@.net')" 4G+ "the network of LTE-A"
lw_expect_eq "$(jv '@.bands')" B3+B1 "the bands of the line"
lw_expect_eq "$(jv '@.signal')" good "RSRP -95 and SINR 12 are good (R39e)"
lw_expect_eq "$(jv '@.rsrp')" -95 "RSRP"
lw_expect_eq "$(jv '@.sinr')" 12 "SINR"
lw_expect_eq "$(jv '@.ping')" 41 "ping, rounded to ms"
rate() {
    printf '%s zsnt=6 net=LTE pb=B3(1800_MHz) s1=- rsrp=%s rsrq=-10dB sinr=%s rssi=-65dBm pci=157 loss=0%% rtt=? wg_age=?\n' "$(stamp "$LINE_AT")" "$1" "$2" >"$SIGLOG"
    state
    lw_expect_eq "$(jv '@.signal')" "$3" "signal rating of $1 $2"
}
rate -96dBm 12dB fair
rate -95dBm 9.9dB fair
rate -106dBm 20dB poor
rate -80dBm -1dB poor
rate -80dBm '?' unknown
rate '?' '?' unknown
rate '?' -2dB poor
lw_expect_eq "$(jv '@.bands')" B3 "one band and a dash for the second"
lw_expect_eq "$(jv '@.net')" 4G "plain LTE"
lw_expect_eq "$(jv '@.ping')" "" "a missing ping is empty, not a number"
printf '%s zsnt=6 net=LTE pb=B3 s1=- rsrp=-90dBm rsrq=-10dB sinr=11dB rssi=-65dBm pci=157 loss=0%% rtt=-4.6 wg_age=?\n' "$(stamp "$LINE_AT")" >"$SIGLOG"
state
lw_expect_eq "$(jv '@.ping')" "" "a negative round trip is no reading"
printf '%s zsnt=? net=? pb=? s1=? rsrp=? rsrq=? sinr=? rssi=? pci=? loss=? rtt=? wg_age=?\n' "$(stamp "$LINE_AT")" >"$SIGLOG"
state
lw_expect_eq "$(jv '@.net')$(jv '@.bands')$(jv '@.rsrp')$(jv '@.sinr')$(jv '@.ping')" "" "a line of question marks: nothing known"
lw_expect_eq "$(jv '@.signal')" unknown "unknown signal"
lw_expect_eq "$(jv '@.check.at')" "$LINE_AT" "the time of the line is still known"
printf 'garbage without a stamp rsrp=-60dBm\n' >"$SIGLOG"
state
lw_expect_eq "$(jv '@.check.at')" 0 "a line without a time stamp is no line"
lw_expect_eq "$(jv '@.rsrp')" "" "and gives no reading"
printf '%s zsnt=6 net=EDGE pb=? s1=? rsrp=? rsrq=? sinr=? rssi=? pci=? loss=0%% rtt=610.2 wg_age=?\n' "$(stamp "$LINE_AT")" >"$SIGLOG"
state
lw_expect_eq "$(jv '@.net')" 2G "EDGE is 2G"
lw_expect_eq "$(jv '@.ping')" 610 "the ping of an EDGE line"
printf '%s zsnt=6 net=LTE pb=B3(1800_MHz) s1=- rsrp=-105.5dBm rsrq=-10dB sinr=-0.5dB rssi=-65dBm pci=157 loss=0%% rtt=41.5 wg_age=?\n' "$(stamp "$LINE_AT")" >"$SIGLOG"
state
lw_expect_eq "$(jv '@.ping')" 42 "the ping is rounded half up"
lw_expect_eq "$(jv '@.rsrp')$(jv '@.sinr')" "-105.5-0.5" "readings keep their decimals"
lw_expect_eq "$(jv '@.signal')" poor "a decimal below the limit is poor"
lw_expect_eq "$(jv '@.bands')" B3 "one band alone"
printf '%s zsnt=6 net=LTE pb=B3(1800_MHz) rtt=0.4 wg_age=?\n' "$(stamp "$LINE_AT")" >"$SIGLOG"
state
lw_expect_eq "$(jv '@.ping')" 0 "a ping under half a ms is 0"
lw_expect_eq "$(jv '@.signal')" unknown "no rsrp or sinr in the line is unknown"
rm -f "$SIGLOG"
ntp_off
state
lw_expect_eq "$(jv '@.check.at')" 0 "no log: no check time"
lw_expect_eq "$(jv '@.clock')" false "no synced clock"

# --- self-repair (R111b) ---------------------------------------------------------------------------------------------------
clean
status $((W - 60)) offline LTE $((W - 600))
failure hang 2 2 0
state
lw_expect_eq "$(jv '@.repair.active')$(jv '@.repair.used')/$(jv '@.repair.limit')$(jv '@.repair.cause')$(jv '@.repair.at_limit')" "true2/6hangfalse" "hang: 2 of 6"
failure account 2 1 0
state
lw_expect_eq "$(jv '@.repair.used')/$(jv '@.repair.limit')$(jv '@.repair.cause')" "1/2account" "account: the limit is 2 (R19)"
failure unknown 5 6 1
state
lw_expect_eq "$(jv '@.repair.at_limit')$(jv '@.repair.limit')" "true6" "passive: at the limit"
failure hang 5 6 0
state
lw_expect_eq "$(jv '@.repair.at_limit')" true "6 restarts of 6: at the limit"
failure sim 3 0 0
state
lw_expect_eq "$(jv '@.repair.cause')$(jv '@.repair.limit')" "sim2" "sim: the cause and the limit 2"
rm -f "$FAIL_STATE"
status $((W - 60)) online LTE
state
lw_expect_eq "$(jv '@.repair.active')" false "no failure: no self-repair row"

# --- the slow-cell check (R95, R111b) ---------------------------------------------------------------------------
clean
status $((W - 60)) online LTE
mkdir -p "$QDIR"
q_row() { printf '1 7 5 157/1 %s %s 1 %s 0 0 - 0 1100 0 - 0 -\n' "$1" "$2" "$3" >"$QDIR/record"; }
q_row 3 held 5600
state
lw_expect_eq "$(jv '@.slow_cell.active')$(jv '@.slow_cell.band')" "true3" "a checked exclusion: band 3"
lw_expect_eq "$(jv '@.slow_cell.until.at')" $((W + 600)) "its planned end, from the uptime clock"
lw_expect_eq "$(jv '@.slow_cell.until.local')" "$(local_of $((W + 600)))" "its end, local"
lw_expect_eq "$(jv '@.slow_cell.until.approx')" false "the clock is set"
ntp_off
state
lw_expect_eq "$(jv '@.slow_cell.until.approx')" true "no synced clock: the end is approximate"
ntp_on
for step in recorded sending unsure checking due ended; do
    q_row 3 "$step" 5600
    state
    lw_expect_eq "$(jv '@.slow_cell.active')" false "the step $step is no band left out"
done
q_row 99 held 5600
state
lw_expect_eq "$(jv '@.slow_cell.active')" false "a band outside 1 to 64 is no record"
echo garbage >"$QDIR/record"
state
lw_expect_eq "$(jv '@.slow_cell.active')" false "a damaged record is none"
rm -rf "$QDIR"
state
lw_expect_eq "$(jv '@.slow_cell.active')" false "no record"

# --- history (R111c, R112, R112a) -------------------------------------------------------------------------------------------
clean
status $((W - 60)) online LTE
state
lw_expect_eq "$(jv '@.outage.state')" none "no record"
lw_expect_eq "$(jv '@.outage.start.at')" 0 "no record: no start"
printf 'state=closed\nstart=%s\nntp=1\nid=x\nrestarts=1\ndur=1920\nstart_approx=0\ndur_approx=0\n' $((W - 40000)) >"$OUTAGE"
state
lw_expect_eq "$(jv '@.outage.state')$(jv '@.outage.dur')$(jv '@.outage.restarts')" "closed19201" "a closed record"
lw_expect_eq "$(jv '@.outage.start.at')" $((W - 40000)) "its start"
lw_expect_eq "$(jv '@.outage.start.local')" "$(local_of $((W - 40000)))" "its start, local"
lw_expect_eq "$(jv '@.outage.start.approx')$(jv '@.outage.dur_approx')" "falsefalse" "exact start and length"
printf 'state=closed\nstart=%s\nntp=0\nid=x\nrestarts=0\ndur=1500\nstart_approx=1\ndur_approx=1\n' $((W - 40000)) >"$OUTAGE"
state
lw_expect_eq "$(jv '@.outage.start.approx')$(jv '@.outage.dur_approx')$(jv '@.outage.restarts')" "truetrue0" "a record from before the clock was set: ~ on both"
printf 'state=closed\nstart=%s\nntp=1\nid=x\ndur=60\nstart_approx=0\ndur_approx=0\n' $((W - 40000)) >"$OUTAGE"
state
lw_expect_eq "$(jv '@.outage.restarts')" "" "a record without a restart count: null, not 0"
printf 'state=closed\nstart=%s\nntp=1\nid=x\nrestarts=2\ndur=700\nstart_approx=0\ndur_approx=0\n' $((W - 20000)) >"$CLOSING"
state
lw_expect_eq "$(jv '@.outage.dur')" 700 "a closing record that the repair has not yet saved is read first (R104k)"
rm -f "$CLOSING"
printf 'state=open\nstart=%s\nntp=1\nid=x\nrestarts=1\n' $((W - 900)) >"$OUTAGE"
failure hang 4 1 0
status $((W - 60)) offline LTE $((W - 900))
state
lw_expect_eq "$(jv '@.outage.state')$(jv '@.outage.restarts')" "open1" "an outage going on: the restarts come from the failure state"
lw_expect_eq "$(jv '@.outage.start.at')" $((W - 900)) "its start"
failure hang 5 3 0
state
lw_expect_eq "$(jv '@.outage.restarts')" 3 "restarts follow the failure state while it lasts (R112)"
printf 'state=open\nstart=%s\nntp=0\nid=x\nrestarts=1\n' $((W - 900)) >"$OUTAGE"
failure hang 4 1 0
state
lw_expect_eq "$(jv '@.outage.start.approx')" true "an open record from before the clock: approximate"
lw_expect_eq "$(jv '@.outage.start.at')" $((W - 4 * 300)) "dated from the cycles when the clock is set (R40b)"
echo 'state=closed' >"$OUTAGE"
state
lw_expect_eq "$(jv '@.outage.state')" unknown "a record without a start is unknown, not none"
rm -f "$OUTAGE"
mkdir "$OUTAGE"
state
lw_expect_eq "$(jv '@.outage.state')" unknown "a record that cannot be read is unknown"
rmdir "$OUTAGE"

# the approx flag of `since` (R40b): the repair's first mark, then the open record, then the clock
clean
failure hang 3 1 0
status $((W - 60)) offline LTE $((W - 900))
printf '%s 1 id-1\n' $((W - 900)) >"$FIRST"
state
lw_expect_eq "$(jv '@.since.approx')" false "the first cycle had the clock: exact"
printf '%s 0 id-1\n' $((W - 900)) >"$FIRST"
state
lw_expect_eq "$(jv '@.since.approx')" true "the first cycle had no clock: ~"
status $((W - 60)) offline LTE 1000
printf '1000 0 id-1\n' >"$FIRST"
state
lw_expect_eq "$(jv '@.since.at')" $((W - 3 * 300)) "a start from before the clock is dated from the cycles, as History (R40b)"
status $((W - 60)) offline LTE $((W - 900))
rm -f "$FIRST"
printf 'state=open\nstart=%s\nntp=1\nid=x\nrestarts=1\n' $((W - 900)) >"$OUTAGE"
state
lw_expect_eq "$(jv '@.since.approx')" false "without the mark the open record says: exact"
printf 'state=open\nstart=%s\nntp=0\nid=x\nrestarts=1\n' $((W - 900)) >"$OUTAGE"
state
lw_expect_eq "$(jv '@.since.approx')" true "the open record says: ~"
rm -f "$OUTAGE"
state
lw_expect_eq "$(jv '@.since.approx')" false "no mark and no record, the clock is set now: exact"
ntp_off
state
lw_expect_eq "$(jv '@.since.approx')" true "no mark and no record and no clock: ~"
ntp_on

# --- the last restart and its cause (R111c, R112a) ----------------------------------------------------------------------
clean
status $((W - 60)) online LTE
lw_uptime_set 7200
state
lw_expect_eq "$(jv '@.restart.cause')" power "no boot record: a power cut or manual restart, as /status says"
lw_expect_eq "$(jv '@.restart.start.at')" $((W - 7200)) "the start is the clock minus the uptime"
lw_expect_eq "$(jv '@.restart.start.approx')$(jv '@.restart.uptime')" "false7200" "exact, with the uptime"
echo selfrepair >"$BOOT"
state
lw_expect_eq "$(jv '@.restart.cause')" selfrepair "restarted by the repair"
echo guard >"$BOOT"
state
lw_expect_eq "$(jv '@.restart.cause')|$(jv '@.restart.who')" "guard|" "put back by the change guard (R144b)"
echo 'sms +15550100' >"$BOOT"
state
lw_expect_eq "$(jv '@.restart.cause')|$(jv '@.restart.who')" "sms|+15550100" "restarted by SMS"
echo 'tg Ann <b>"A"</b>' >"$BOOT"
state
lw_expect_eq "$(jv '@.restart.cause')|$(jv '@.restart.who')" 'tg|Ann <b>"A"</b>' "a name from the chat stays text, quotes and tags included"
echo power >"$BOOT"
state
lw_expect_eq "$(jv '@.restart.cause')" power "power"
ntp_off
state
lw_expect_eq "$(jv '@.restart.start.at')$(jv '@.restart.start.approx')" "0true" "no synced clock: no start time, the page shows Up <span>"
lw_expect_eq "$(jv '@.restart.uptime')" 7200 "but the uptime is there"
ntp_on

# --- firmware (R111d) ---------------------------------------------------------------------------------------------------------
clean
status $((W - 60)) online LTE
state
lw_expect_eq "$(jv '@.firmware.version')|$(jv '@.firmware.profile')|$(jv '@.firmware.built')|$(jv '@.firmware.openwrt')" "unknown|unknown|unknown|unknown" "no build file, no release file: unknown, never a guess"
lw_expect_eq "$(jv '@.firmware.tailscale_image')" false "not a tailscale image"
printf 'version=0.10.0\nprofile=mine\nbuilt=2026-12-04T10:11:12Z\nsrc_sha256=abc\n' >/etc/lw-build
printf "DISTRIB_ID='OpenWrt'\nDISTRIB_RELEASE='25.12.6'\nDISTRIB_REVISION='r1'\n" >/etc/openwrt_release
state
lw_expect_eq "$(jv '@.firmware.version')|$(jv '@.firmware.profile')|$(jv '@.firmware.built')|$(jv '@.firmware.openwrt')" "0.10.0|mine|2026-12-04|25.12.6" "the build file and the release"
touch "$T/lw-tailscale"
export LW_INTERNET_TS_BIN=$T/lw-tailscale
state
lw_expect_eq "$(jv '@.firmware.tailscale_image')|$(jv '@.firmware.tailscale')" "true|unknown" "a tailscale image whose build file has no version: unknown"
echo tailscale=1.104.6 >>/etc/lw-build
state
lw_expect_eq "$(jv '@.firmware.tailscale')" 1.104.6 "the package's version (R63b)"
printf 'version=<img src=x onerror=1>\nprofile=a"b\\c\nbuilt=today\n' >/etc/lw-build
state
lw_expect_eq "$(jv '@.firmware.version')|$(jv '@.firmware.profile')|$(jv '@.firmware.built')" '<img src=x onerror=1>|a"b\c|unknown' "markup and quotes stay one string; a built value that is no date is unknown"
export LW_INTERNET_TS_BIN=/nonexistent/lw-tailscale

# --- data off by SMS (R110, R110a, R111b, R148, R148f, R148c) ---------------------------------------------------------------
# the flag is read as lw_data_off reads it (S6): /etc/lw-data/off holding `off`, or the RAM flag; a damaged or
# unreadable flag, a link and a directory are data on
off_flag() { mkdir -p /etc/lw-data && printf 'off\n' >/etc/lw-data/off; }
off_of() { state; lw_expect_eq "$(jv '@.data_off')" "$1" "$2"; }
clean
off_of false "data on: no flag, data_off is false"
status $((W - 60)) online LTE
off_of false "data on with a good status: data_off is false"
off_flag
off_of true "R148: the flag on flash"
lw_expect_eq "$(jv '@.row')|$(jv '@.lte_online')" "7|false" "R148b: the row stays the status's own, but the old sample of 4G says nothing now"
clean
off_flag
row 2 "R110a: data off and no status of the repair in this boot: row 2 under the data-off row"
lw_expect_eq "$(jv '@.data_off')" true "R110a: data off with no status"
status $((W - 16 * 60)) online LTE
row 1 "R110a: a status older than 15 min is row 1 for the table"
lw_expect_eq "$(jv '@.data_off')" true "R110a: the data-off row stands on a status older than 15 min"
echo 'not a status' >"$STATUS"
row 1 "R110a: a status that does not parse is row 1 for the table"
lw_expect_eq "$(jv '@.data_off')" true "R110a: the data-off row stands on a status that does not parse"
clean
rm -rf /etc/lw-data
printf 'off\n' >/var/run/lw-data-off
off_of true "R148: the RAM flag (a failed flash write) holds data off"
status $((W - 60)) offline LTE $((W - 900))
failure hang 3 1 0
printf 'x\n' >"$FIRST"
state
lw_expect_eq "$(jv '@.data_off')|$(jv '@.repair.active')" "true|false" "R111b: Self-repair is empty while data is off, although a failure state is left"
rm -f /var/run/lw-data-off "$FIRST"
off_of false "the flag gone: data is on again"
lw_expect_eq "$(jv '@.repair.active')" true "R111b: the failure shows again once data is on"
# a damaged, unreadable or linked flag is data on, the way lw_data_off reads it
clean
status $((W - 60)) online LTE
mkdir -p /etc/lw-data
for body in '' 'of' 'off off' 'OFF' 'on' ' off'; do
    printf '%s\n' "$body" >/etc/lw-data/off
    off_of false "a flag that says '$body' is data on"
done
printf 'off' >/etc/lw-data/off
off_of true "the word without a line end is the flag"
rm -f /etc/lw-data/off
mkdir /etc/lw-data/off
off_of false "a directory in place of the flag is data on"
rmdir /etc/lw-data/off
mkdir -p "$T/elsewhere"
printf 'off\n' >"$T/elsewhere/off"
ln -s "$T/elsewhere/off" /etc/lw-data/off
off_of false "a link in place of the flag is data on"
rm -f /etc/lw-data/off
rmdir /etc/lw-data
ln -s "$T/elsewhere" /etc/lw-data
off_of false "a link in place of /etc/lw-data is data on"
rm -f /etc/lw-data
ln -s "$T/elsewhere/off" /var/run/lw-data-off
off_of true "the RAM flag is read as lw_data_off reads it (a file the link leads to counts)"
rm -f /var/run/lw-data-off
# row 1 of a file that exists but cannot be read stands before the data-off row (R110)
clean
off_flag
mkdir "$STATUS"
row 1 "a status that cannot be read: row 1"
lw_expect_eq "$(jv '@.data_off')" false "row 1 first: no data-off row over an unreadable file"
rmdir "$STATUS"
status $((W - 60)) online LTE
mkdir "$FAIL_STATE" 2>/dev/null || { rm -f "$FAIL_STATE"; mkdir "$FAIL_STATE"; }
row 1 "a failure state that cannot be read: row 1"
lw_expect_eq "$(jv '@.data_off')" false "row 1 first: no data-off row over an unreadable failure state"
rmdir "$FAIL_STATE"
# R148f: a backup network in use while data is off keeps its fields; the page words them
clean
off_flag
status $((W - 60)) online EDGE
printf 'backup=%s\nbackup_since=%s\nbackup_manual=0\n' 486f7473706f74 $((W - 600)) >>"$STATUS"
state
lw_expect_eq "$(jv '@.data_off')|$(jv '@.backup.active')|$(jv '@.backup.ssid_hex')|$(jv '@.lte_online')" "true|true|486f7473706f74|false" "R148f: the backup network in use and data off in one reply"

# --- no modem, no network, no write (R109d) --------------------------------------------------------------------------------------
clean
failure hang 2 2 0
status $((W - 60)) offline LTE $((W - 600)) '+CPIN: SIM PIN'
printf 'state=open\nstart=%s\nntp=1\nid=x\nrestarts=1\n' $((W - 600)) >"$OUTAGE"
echo selfrepair >"$BOOT"
printf '%s zsnt=6 net=LTE pb=B3 s1=- rsrp=-90dBm rsrq=-10dB sinr=11dB rssi=-65dBm pci=157 loss=0%% rtt=40 wg_age=?\n' "$(stamp "$W")" >"$SIGLOG"
mkdir -p "$QDIR"
q_row 3 held 5600
printf 'version=0.10.0\nprofile=mine\nbuilt=2026-12-04T10:11:12Z\n' >/etc/lw-build
off_flag
listing() {
    find /etc /tmp /root /var /lwtest/bin -exec ls -ldi {} + 2>/dev/null | sort
    find /etc /tmp /root /var /lwtest/bin -type f -exec md5sum {} + 2>/dev/null | sort
}
before=$(listing)
touch "$T/ref"
sleep 1
for _ in 1 2 3; do state; done
lw_expect_eq "$(listing)" "$before" "the files before and after the program"
lw_expect_eq "$(find /etc /tmp /root /var -newer "$T/ref" 2>/dev/null | tr '\n' ' ')" "" "no file or directory written or touched"
lw_expect_eq "$(cat "$T/forbidden")" "" "no sms_tool, ping, uqmi, tailscale, ubus or logger call"
lw_expect_eq "$(cat "$T/at-calls")" "" "no AT command"
echo ok

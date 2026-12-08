# R128a, R127b, R110a: lw-internet-action state returns the backup network in use from the repair's status
# (its name in hex, since when it carries and since when 4G is down, `~` as R40b says) and the time a backup
# network carried in the outage record; nothing from a status that lacks the lines or has bad ones. Every
# name and number is made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup

ACT=/usr/libexec/lw-internet-action
W=1800000000
STATUS=/tmp/lw-link.status
OUTAGE=/etc/lw-link.outage
export LW_LINK_WALL=$T/wall LW_LINK_BOOT_ID=$T/boot_id
export LW_INTERNET_TS_BIN=/nonexistent/lw-tailscale
echo boot-a >"$T/boot_id"
echo "$W" >"$T/wall"
mkdir -p /var/state
echo synced >/var/state/dnsmasqsec
lw_uptime_set 5000

act() { OUT=$("$ACT" state 2>"$T/act.err") || lw_fail "state exited $?"; }
jv() { jsonfilter -s "$OUT" -e "$1" || :; }
status() {
    printf 'time=%s\nresult=offline\nnetwork=LTE\nradio=unknown\nfirst_offline=%s\n' "$((W - 60))" "$((W - 900))" >"$STATUS"
    printf '%s\n' "$@" >>"$STATUS"
}
printf 'cycles=3\nreboots=0\nclass=hang\npassive=0\n' >/etc/wwan-recover.state

# none in use
status
act
lw_expect_eq "$(jv '@.backup.active')" false "no backup lines"
lw_expect_eq "$(jv '@.backup.ssid_hex')" "" "no name"
lw_expect_eq "$(jv '@.backup.since.at')" 0 "no start"
lw_expect_eq "$(jv '@.row')" 6 "the row of the cellular state stays"

# in use, the clock set at the start of the outage
status backup=5361766564 backup_since=$((W - 300)) down_since=$((W - 900)) down_ntp=1
act
lw_expect_eq "$(jv '@.backup.active')" true "in use"
lw_expect_eq "$(jv '@.backup.ssid_hex')" 5361766564 "the name in hex"
lw_expect_eq "$(jv '@.backup.since.at')" $((W - 300)) "carrying since"
lw_expect_eq "$(jv '@.backup.since.approx')" false "the clock is set now"
lw_expect_eq "$(jv '@.backup.down.at')" $((W - 900)) "4G down since"
lw_expect_eq "$(jv '@.backup.down.approx')" false "the clock was set then"
lw_expect_eq "$(jv '@.backup.down.local')" "$(date -d "@$((W - 900))" '+%Y-%m-%d %H:%M')" "local time"
lw_expect_eq "$(jv '@.row')" 6 "the row of the cellular state stays with a backup network"
lw_expect_eq "$(jv '@.network')" LTE "the cellular network stays"
lw_expect_eq "$(jv '@.radio')" unknown "the cellular radio stays"

# a click's time without NTP at the check
status backup=5361766564 backup_since=$((W - 300)) down_since=$((W - 900)) down_ntp=0
act
lw_expect_eq "$(jv '@.backup.down.approx')" true "an approximate time of 4G down"
lw_expect_eq "$(jv '@.backup.down.at')" $((W - 3 * 300)) "dated from the 3 cycles, as the bot does"
status backup=5361766564 backup_since=$((W - 300)) down_since=1700000000 down_ntp=0
act
lw_expect_eq "$(jv '@.backup.down.at')" $((W - 3 * 300)) "a pre-NTP time days off is replaced by the cycles"

# R131f, R131i, R131g, R131j: a network in manual use. `manual` says so; with 4G working there is no time 4G
# went down (time 0), and `lte_online` is what the page keys Back to 4G, Test and `4G works too` on
status backup=5361766564 backup_since=$((W - 300)) backup_manual=1 down_since= down_ntp=
act
lw_expect_eq "$(jv '@.backup.active')|$(jv '@.backup.manual')" "true|true" "manual use"
lw_expect_eq "$(jv '@.backup.down.at')|$(jv '@.backup.down.local')|$(jv '@.backup.down.approx')" "0||false" "no 4G down time"
lw_expect_eq "$(jv '@.backup.since.at')" $((W - 300)) "carrying since"
# the page's refresh must stay quiet with an empty or missing 4G down time (R131i)
[ ! -s "$T/act.err" ] || lw_fail "an empty 4G down time wrote to stderr: $(cat "$T/act.err")"
status backup=5361766564 backup_since=$((W - 300)) backup_manual=1
act
lw_expect_eq "$(jv '@.backup.down.at')" 0 "no 4G down line at all"
[ ! -s "$T/act.err" ] || lw_fail "a missing 4G down time wrote to stderr: $(cat "$T/act.err")"
status backup=5361766564 backup_since=$((W - 300)) backup_manual=1 down_since= down_ntp=
act
sed -i 's/^result=offline/result=online/; /^first_offline=/d' "$STATUS"
act
lw_expect_eq "$(jv '@.lte_online')|$(jv '@.backup.manual')" "true|true" "4G works, in manual use"
lw_expect_eq "$(jv '@.row')" 7 "the row of a working internet"
# 4G down while it is manual
status backup=5361766564 backup_since=$((W - 300)) backup_manual=1 down_since=$((W - 600)) down_ntp=1
act
lw_expect_eq "$(jv '@.lte_online')|$(jv '@.backup.manual')" "false|true" "4G down, in manual use"
lw_expect_eq "$(jv '@.backup.down.at')" $((W - 600)) "4G down since"
# an automatic network is not manual, 4G offline
status backup=5361766564 backup_since=$((W - 300)) down_since=$((W - 900)) down_ntp=1
act
lw_expect_eq "$(jv '@.lte_online')|$(jv '@.backup.manual')" "false|false" "automatic use"
# a manual line with no network in use is nothing
status backup_manual=1
act
lw_expect_eq "$(jv '@.backup.active')|$(jv '@.backup.manual')" "false|false" "manual without a network"
# lte_online: online on LTE, in automatic mode only on radio lte; never on 2G or 3G, never offline
for case_ in 'online LTE unknown|true' 'online EDGE lte|true' 'online EDGE 2g|false' 'online EDGE 3g|false' 'online EDGE unknown|false' 'offline LTE unknown|false'; do
    set -- ${case_%|*}
    printf 'time=%s\nresult=%s\nnetwork=%s\nradio=%s\n' "$((W - 60))" "$1" "$2" "$3" >"$STATUS"
    act
    lw_expect_eq "$(jv '@.lte_online')" "${case_#*|}" "lte_online for $case_"
done
printf 'time=%s\nresult=online\nnetwork=LTE\nradio=unknown\n' "$((W - 5000))" >"$STATUS"
act
lw_expect_eq "$(jv '@.lte_online')" false "a stale sample is no sample"
rm -f "$STATUS"
act
lw_expect_eq "$(jv '@.lte_online')" false "no sample"

# bad lines are no network: a name that is not hex, one too long, an empty one
for bad in 'backup=Net;rm' 'backup=ABC' "backup=$(printf '%065d' 0)" 'backup='; do
    status "$bad" backup_since="$W" down_since="$W" down_ntp=1
    act
    lw_expect_eq "$(jv '@.backup.active')" false "bad line: $bad"
    lw_expect_eq "$(jv '@.backup.ssid_hex')" "" "bad name: $bad"
done

# the record
printf 'state=closed\nstart=%s\nntp=1\nid=a\nrestarts=1\ndur=3600\nstart_approx=0\ndur_approx=0\nbackup_carry=1500\nbackup_approx=1\n' \
    "$((W - 3600))" >"$OUTAGE"
rm -f /etc/wwan-recover.state
status
act
lw_expect_eq "$(jv '@.outage.backup_carry')" 1500 "carry of the outage"
lw_expect_eq "$(jv '@.outage.backup_approx')" true "carry is approximate"
printf 'state=closed\nstart=%s\nntp=1\nid=a\nrestarts=1\ndur=3600\nstart_approx=0\ndur_approx=0\n' "$((W - 3600))" >"$OUTAGE"
act
lw_expect_eq "$(jv '@.outage.backup_carry')" 0 "no carry"
lw_expect_eq "$(jv '@.outage.backup_approx')" false "no approximate carry"
echo ok

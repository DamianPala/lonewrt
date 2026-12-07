# R122a, R125b, R118e, R131a: the checks the link repair and the page's remove action make on the
# real lifecycle (lw-wifi-backup): `check` of the network in use, `removed`, a try that skips the
# network just left, an empty list, and a try that takes over a lock the click already holds.
. /fw/tests/lib.sh
lw_setup

b=$T/b2
mkdir -p "$b/bin" "$T/wifi-scan" /var/run
for name in wifi iw ip ifstatus logread ping sleep wg nft flock ucode; do
    cp /fw/tests/wifi-backup/fixtures/b2/command "$b/bin/$name"
    chmod +x "$b/bin/$name"
done
cp /fw/tests/wifi-backup/fixtures/b2/command /etc/init.d/dnsmasq
chmod +x /etc/init.d/dnsmasq
export PATH="$b/bin:$PATH"
cat >/etc/config/wireless <<'UCI'
config wifi-device 'radio0'
    option band '2g'
    option htmode 'HT40+'
    option channel '11'
UCI
cat >/etc/config/dhcp <<'UCI'
config dnsmasq 'main'
    option resolvfile '/tmp/original-resolv'
    list server '192.0.2.17'
UCI
printf '%s\n' '{"radio0":{"pending":false,"interfaces":[{"ifname":"test-ap","config":{"mode":"ap"}}]}}' \
    >"$T/wifi-scan/status"
cat >"$T/wifi-scan/1" <<'JSON'
{"results":[{"ssid":"Saved","channel":8,"signal":-61,"encryption":{"enabled":true,"wpa":[2],"authentication":["psk"],"ciphers":["ccmp"]}}]}
JSON
for item in 2 3; do cp "$T/wifi-scan/1" "$T/wifi-scan/$item"; done
cp "$T/wifi-scan/1" "$b/scan"
ln -sf /tmp/original-resolv /tmp/resolv.conf
. /usr/lib/lw/common.sh
. /usr/lib/lw/link-records.sh

hex=5361766564
canary="MadeUp-Key-Check"
pwhex=$(printf '%s' "$canary" | hexdump -ve '1/1 "%02x"')
ctl=/usr/sbin/lw-wifi-backup
run=/var/run/lw-wifi-backup
save_network() {
    printf '{"ssid_hex":"%s","security":"psk","password_hex":"%s"}\n' "$hex" "$pwhex" |
        /usr/libexec/lw-wifi-backup-action add >/dev/null
}
remove_network() {
    printf '{"ssid_hex":"%s"}\n' "$hex" | /usr/libexec/lw-wifi-backup-action remove >/dev/null
}
outcome() { jsonfilter -i "$run/outcomes.json" -e "@.outcomes[\"$hex\"]"; }
active() { "$ctl" status; }
join() {
    rm -f "$T/wifi-scan/calls"
    echo good >"$b/case"
    rm -f "$b/wifi"
    "$ctl" try 90 >"$T/join.out" 2>&1 || lw_fail "the join did not work: $(cat "$T/join.out" "$b/stderr" 2>/dev/null) $(cat "$run/outcomes.json")"
    lw_expect_eq "$(active)" "$hex" "joined"
    lw_link_backup_start "$hex" "$(date +%s)" 0
}
clean() {
    ! uci -q get wireless.lwbackup >/dev/null || lw_fail 'station left behind'
    ! uci -q get network.lwbackup >/dev/null || lw_fail 'backup DHCP interface left behind'
    [ ! -e "$b/default" ] || lw_fail 'backup default still selected'
}
rc_of() { rc=0; "$@" >"$T/out" 2>&1 || rc=$?; echo "$rc"; }

save_network
mkdir -p "$run"
# nothing in use: 4
lw_expect_eq "$(rc_of "$ctl" check)" 4 "check with no network in use"

# in use and working: 0, nothing changes
join
lw_expect_eq "$(rc_of "$ctl" check)" 0 "check of a working network"
lw_expect_eq "$(active)" "$hex" "still in use"
[ ! -e "$run/lease" ] || lw_fail "the lease file of the check stayed"

# a network that stopped working is left, named on stdout, and its outcome says why
for case_outcome in 'silent:No internet' 'redirect:Needs a sign-in page' 'offline:No internet' \
    'overlap:Same address range as this router' 'lease-lost:No internet'; do
    echo "${case_outcome%%:*}" >"$b/case"
    lw_expect_eq "$(rc_of "$ctl" check)" 1 "check with ${case_outcome%%:*}"
    lw_expect_eq "$(cat "$T/out")" "$hex" "the network that was left"
    lw_expect_eq "$(active)" "" "left"
    lw_expect_eq "$(outcome)" "${case_outcome#*:}" "outcome for ${case_outcome%%:*}"
    clean
    lw_expect_no_grep /tmp/lw-link.backup '^ssid='
    join
done
echo good >"$b/case"

# the record: what the network carried goes into the carry total when it is left
lw_uptime_add 400
echo silent >"$b/case"
"$ctl" check >/dev/null || :
lw_expect_eq "$(lw_link_backup_carry)" 400 "the carry total after a failed check"
echo good >"$b/case"
lw_link_backup_reset

# R118e: the removal of the network in use leaves it at once, and the marker is consumed
join
remove_network
lw_expect_eq "$(cat "$run/remove-requested")" "$hex" "the page left its marker"
lw_expect_eq "$(rc_of "$ctl" removed)" 0 "removed"
lw_expect_eq "$(active)" "" "left after the removal"
[ ! -e "$run/remove-requested" ] || lw_fail "marker not consumed"
clean
# a network added again before the marker is acted on is not left
save_network
join
remove_network
save_network
lw_expect_eq "$(rc_of "$ctl" removed)" 0 "removed after a re-add"
lw_expect_eq "$(active)" "$hex" "kept after a re-add"
[ ! -e "$run/remove-requested" ] || lw_fail "marker not consumed after a re-add"
# no marker: nothing happens; a marker of another network is consumed and nothing is left
lw_expect_eq "$(rc_of "$ctl" removed)" 0 "removed with no marker"
echo 6f74686572 >"$run/remove-requested"
lw_expect_eq "$(rc_of "$ctl" removed)" 0 "removed for another network"
lw_expect_eq "$(active)" "$hex" "kept"
[ ! -e "$run/remove-requested" ] || lw_fail "marker of another network not consumed"
echo 'not hex' >"$run/remove-requested"
lw_expect_eq "$(rc_of "$ctl" removed)" 0 "removed with a bad marker"
[ ! -e "$run/remove-requested" ] || lw_fail "bad marker not consumed"
"$ctl" leave

# R125b: a try that skips the network just left does not join it, and says so by its exit code
echo good >"$b/case"
rm -f "$b/wifi"
lw_expect_eq "$(rc_of "$ctl" try 90 "$hex")" 1 "try that skips the only network"
[ ! -s "$b/wifi" ] || lw_fail "the skipped network was joined"
lw_expect_eq "$(rc_of "$ctl" try 90 not-hex)" 2 "a skip argument that is not a hex string"
lw_expect_eq "$(rc_of "$ctl" try 90 "$hex" extra)" 2 "too many arguments"

# an empty list is not an error and tries nothing
remove_network
rm -f "$b/wifi"
lw_expect_eq "$(rc_of "$ctl" try 90)" 4 "try with an empty list"
[ ! -s "$b/wifi" ] || lw_fail "something was joined from an empty list"
save_network

# R131a: the click holds the lock before it answers and hands it to the try; any other try is busy
(
    exec 9>>"$run/lifecycle.lock"
    flock -n 9 || exit 1
    lw_expect_eq "$(rc_of "$ctl" try 90)" 3 "try while another holds the lock"
    lw_expect_eq "$(cat "$T/out")" busy "the word"
    lw_expect_eq "$(rc_of "$ctl" check)" 3 "check while another holds the lock"
    lw_expect_eq "$(rc_of "$ctl" removed)" 0 "removed with no marker and a held lock"
    lw_expect_eq "$(LW_WB_LOCK_HELD=1 rc_of "$ctl" try 90)" 0 "try of the click worker on the lock it holds"
    lw_expect_eq "$(active)" "$hex" "joined under the held lock"
) || exit 1
"$ctl" leave
# the variable alone takes nothing: without the descriptor the lock is taken as always
(
    exec 8>>"$run/lifecycle.lock"
    flock -n 8 || exit 1
    lw_expect_eq "$(LW_WB_LOCK_HELD=1 rc_of "$ctl" try 90)" 3 "the variable without the descriptor"
    exec 9>>"$T/other.lock"
    lw_expect_eq "$(LW_WB_LOCK_HELD=1 rc_of "$ctl" try 90)" 3 "the variable with a descriptor of another file"
) || exit 1
! grep -rF -- "$canary" "$T/out" "$run" /var/run "$T/syslog" ||
    lw_fail 'password leaked'
echo ok

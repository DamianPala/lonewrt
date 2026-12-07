# R125c, R21b: with DRYRUN=1 the cycle joins and leaves nothing, calls nothing of the backup Wi-Fi
# lifecycle and writes nothing, and logs what it would do with the [DRY-RUN] mark.
# shellcheck source=tests/ladder/backup.inc
. /fw/tests/ladder/backup.inc

lw_net down down
lw_dns down down
bk_set try-rc 0
state_set cycles=3 reboots=0 class=hang passive=0 uptime=4000
printf '%s\n' 'a previous record' >"$T/prev"
# the lock of the operator DNS helper (R18c) is made by a dry run's query too
tmp_list() { find /tmp -mindepth 1 ! -name lw-at.lock ! -name cell-dns.lock | sort; }
fingerprint() {
    for f in "$STATE" "$RUN_DIR/outcomes.json"; do
        [ ! -e "$f" ] || { ls -i "$f"; md5sum <"$f"; }
    done
}

# try
tmp_before=$(tmp_list)
before=$(fingerprint)
DRYRUN=1 "$WR" >"$T/dry.out" 2>&1 || lw_fail "dry run failed"
lw_expect_grep "$T/syslog" '\[DRY-RUN\] would try the saved backup Wi-Fi networks'
lw_expect_eq "$(grep -c . "$BK/calls")" 0 "the lifecycle was not called"
lw_expect_eq "$(fingerprint)" "$before" "files after a dry try"
[ ! -e "$RUN_DIR/outcomes.json" ] || lw_fail "a network was joined"

# in use: the check is only said, and the return rules only say they would leave
bk_put_active
tmp_before=$(tmp_list)
before=$(fingerprint)
DRYRUN=1 "$WR" >"$T/dry.out" 2>&1 || lw_fail "dry run failed"
lw_expect_grep "$T/syslog" '\[DRY-RUN\] would check that the backup Wi-Fi in use still works'
lw_net up down
DRYRUN=1 "$WR" >"$T/dry.out" 2>&1 || lw_fail "dry run failed"
lw_expect_grep "$T/syslog" '\[DRY-RUN\] would leave backup Wi-Fi: 4G online in LTE-only mode'
lw_net down down
echo "$HEX" >"$RUN_DIR/remove-requested"
tmp_before=$(tmp_list)
DRYRUN=1 "$WR" >"$T/dry.out" 2>&1 || lw_fail "dry run failed"
lw_expect_grep "$T/syslog" '\[DRY-RUN\] would leave backup Wi-Fi: its network was removed'
lw_expect_eq "$(grep -c . "$BK/calls")" 0 "no call in any dry run"
lw_expect_eq "$(bk_active)" "$HEX" "still in use"
[ -e "$RUN_DIR/remove-requested" ] || lw_fail "the marker was consumed"
lw_expect_eq "$(tmp_list)" "$tmp_before" "files in /tmp"
lw_expect_eq "$(grep -c . "$T/syslog")" "$(grep -c '\[DRY-RUN\]' "$T/syslog")" "all entries marked"
echo ok

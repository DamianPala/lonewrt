# R140, R144, R144c: a full RAM disk never makes putting back report a success it did not reach. The lists of the
# guard live in a small file system (tmpfs of 96 KiB at /smallfs) that is filled up to every size from "no room"
# to "enough"; at each size `start` prints one line, and putting back either ends with /etc as it was or ends
# `failed` with the snapshot kept (and the next `undo`, with room again, finishes it). No size may end with the
# record gone and /etc still changed.
# smallfs: 96
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
export LW_GUARD_WORK=/smallfs/work
guard_setup

STARTED='lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'
echo 'good-network' >/etc/config/guard-net
mkdir -p /etc/guard-tree/sub
echo x >/etc/guard-tree/sub/file
etc_sig >"$T/sig.good"

# fill FREE_KIB: the file system has that much room left
fill() {
    rm -rf /smallfs/fill /smallfs/work
    dd if=/dev/zero of=/smallfs/fill bs=1k count=$((96 - $1)) 2>/dev/null || :
}
unfill() { rm -rf /smallfs/fill /smallfs/work; }

armed=0 refused=0 done_ok=0 failed=0
for free in 0 4 8 12 16 20 24 28 32 36 40 44 48 52 56 60 64 72 80 88; do
    guard_setup
    rm -f "$T/syslog"
    : >"$T/events"
    fill "$free"
    run_g start 5
    if [ "$RC" = 0 ]; then
        lw_expect_eq "$OUT" "$STARTED" "start with $free KiB free"
        armed=$((armed + 1))
    else
        lw_expect_eq "$RC:$OUT" "1:lw-guard: the snapshot failed: cannot write the work files. Nothing armed." "start with $free KiB free"
        [ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] || lw_fail "a refused start left files at $free KiB free"
        refused=$((refused + 1))
        unfill
        continue
    fi
    unfill
    echo 'broken-network' >/etc/config/guard-net
    rm -r /etc/guard-tree
    echo junk >/etc/config/guard-junk
    # many added names: the lists of putting back are longer than those of the start
    mkdir -p /etc/guard-junk-dir/deep
    _n=0
    while [ "$_n" -lt 300 ]; do
        : >"/etc/guard-junk-dir/deep/an-added-file-with-a-long-name-$_n"
        _n=$((_n + 1))
    done
    etc_sig >"$T/sig.changed"
    fill "$free"
    SSH_CONNECTION=$CONN_B run_g undo
    unfill
    lw_expect_eq "$OUT" 'lw-guard: putting back now, the router restarts.' "undo with $free KiB free"
    if [ -e "$GD/state" ]; then
        lw_expect_eq "$(state_get phase)" failed "phase with $free KiB free"
        [ -f "$GD/snapshot.tar.gz" ] || lw_fail "the snapshot went although putting back failed ($free KiB free)"
        syslog_has 'lw-guard: putting back failed: ' || lw_fail "no failure in the log ($free KiB free)"
        ! syslog_has 'settings put back' || lw_fail "a success in the log of a failed putting back ($free KiB free)"
        failed=$((failed + 1))
        # with room again the next undo finishes it
        SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
        [ ! -e "$GD/state" ] || lw_fail "the retry did not finish ($free KiB free): $(state_get error)"
    else
        done_ok=$((done_ok + 1))
    fi
    etc_sig >"$T/sig.after"
    cmp -s "$T/sig.good" "$T/sig.after" || {
        cat "$T/sig.good" "$T/sig.after" | sort | uniq -u | head -n 6 >&2
        lw_fail "the guard is done with $free KiB free and /etc is not as it was"
    }
done
# the sizes cover both ends, or the test proves nothing
[ "$refused" -ge 1 ] && [ "$failed" -ge 1 ] && [ "$done_ok" -ge 1 ] || lw_fail "the sizes miss a case: refused $refused, failed $failed, done $done_ok (armed $armed)"
echo ok

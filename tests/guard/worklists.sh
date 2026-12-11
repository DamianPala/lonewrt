# R140, R144, R144c: the lists the guard keeps in /tmp while it takes a snapshot and puts back are written through
# commands that fail loudly, and a list that is cut short stops the work before it changes a file. The stand-ins
# sort, sed, cut, cat and cp write the first lines of their output and fail, as a full /tmp does (tests/guard/
# stubs). Putting back then ends `failed`, with the snapshot kept, nothing removed or written, and the log line of
# a failure, never the line of a success; the next `undo` finishes the job. A start prints its one line and arms
# nothing.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup
guard_stubs

STARTED='lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'
echo 'good-network' >/etc/config/guard-net
echo 'saved' >/etc/config/guard-keep
mkdir -p /etc/guard-tree/sub
echo x >/etc/guard-tree/sub/file

# putback_fails STUB PATTERN ERROR: the change is made, the stand-in fails during undo, and putting back stops
# before it has touched /etc; then the stand-in is fine again and undo puts everything back
putback_fails() {
    _pf=$1 _pp=$2 _pe=$3
    guard_setup
    : >"$T/events"
    rm -f "$T"/*-fail "$T/syslog"
    expect_g 0 "$STARTED" start 5
    echo 'broken-network' >/etc/config/guard-net
    rm -r /etc/guard-tree
    echo junk >/etc/config/guard-junk
    mkdir -p /etc/guard-junk-dir/deep
    echo j >/etc/guard-junk-dir/deep/j
    etc_sig >"$T/sig.changed"
    printf '%s' "$_pp" >"$T/$_pf-fail"
    SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
    rm -f "$T/$_pf-fail"
    lw_expect_eq "$(state_get phase)" failed "phase after a $_pf that fails"
    case $(state_get error) in "$_pe"*) ;; *) lw_fail "error after a $_pf that fails: $(state_get error)" ;; esac
    [ -f "$GD/snapshot.tar.gz" ] || lw_fail "the snapshot went after a $_pf that fails"
    lw_expect_eq "$(reboots)" 1 "restarts after a $_pf that fails (R144c)"
    etc_sig >"$T/sig.after"
    cmp -s "$T/sig.changed" "$T/sig.after" || lw_fail "/etc was touched after a $_pf that fails"
    syslog_has 'lw-guard: putting back failed: ' || lw_fail "no failure in the log after a $_pf that fails"
    ! syslog_has 'settings put back' || lw_fail "a success in the log after a $_pf that fails: $(cat "$T/syslog")"
    expect_g 0 "lw-guard: putting back failed: $(state_get error). lw-guard undo tries again." status
    # the retry
    SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
    [ ! -e "$GD/state" ] || lw_fail "the retry after a $_pf that failed did not finish: $(state_get error)"
    lw_expect_eq "$(cat /etc/config/guard-net)" good-network "the retry after a $_pf that failed"
    [ ! -e /etc/config/guard-junk ] && [ ! -e /etc/guard-junk-dir ] || lw_fail "the retry left what the change added"
    lw_expect_eq "$(cat /etc/guard-tree/sub/file)" x "a removed tree after the retry"
}

# the depth sort, the cut that follows it: the list of entries to put back
putback_fails sort '-n' 'cannot prepare the list of the entries to put back'
putback_fails cut '-f2-' 'cannot prepare the list of the entries to put back'
# the list of the saved names, the list of what is there, the list of what goes
putback_fails sed 's/^[^ ]* [^ ]* [^ ]* [^ ]* //' 'cannot prepare the list of the entries to keep'
putback_fails sort '-u' 'cannot prepare the list of the entries to remove'
putback_fails sort '-ru' 'cannot prepare the list of the entries to remove'

# start: one line and nothing armed, whichever list is cut short
start_fails() {
    _sf=$1 _sp=$2 _sm=${3:-cannot write the work files}
    guard_setup
    rm -f "$T"/*-fail "$T/$_sf-calls"
    printf '%s' "$_sp" >"$T/$_sf-fail"
    run_g start 5
    rm -f "$T/$_sf-fail"
    lw_expect_eq "$RC" 1 "start after a $_sf that fails"
    lw_expect_eq "$OUT" "lw-guard: the snapshot failed: $_sm. Nothing armed." "start after a $_sf that fails"
    [ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] && [ ! -e "$GD/snapshot.tar.gz.tmp" ] && [ ! -e "$GD/manifest" ] ||
        lw_fail "a start after a $_sf that failed left files: $(ls "$GD")"
    expect_g 0 'lw-guard: not armed.' status
}
# every list of the snapshot goes through cat, sed or the manifest copy: the first cat writes the list of /etc, the
# second the list without doubles; the sed writes the list of the files for tar
start_fails cat ANY
start_fails cat 1
start_fails cat 2
start_fails sed '-n'
start_fails cp /manifest 'cannot write the list of the snapshot'
echo ok

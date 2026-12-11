# R141d, R144c, R140b, R142c, D471: a damaged snapshot (truncated, wrong checksum, wrong count, missing) removes
# and writes nothing, keeps the snapshot, ends the countdown, still asks for the restart and shows the failure;
# a write or a removal that fails does not stop the rest; `start` refuses until `ok` drops the snapshot or
# `undo` puts it back.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup
guard_stubs

STARTED='lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'
plant() {
    rm -f /etc/config/guard-added
    echo data >/etc/config/guard-a
    echo data2 >/etc/config/guard-b
}

# damage CASE: a start, a change, then the damage of the case
damage() {
    expect_g 0 "$STARTED" start 5
    echo changed >/etc/config/guard-a
    echo added >/etc/config/guard-added
    rm /etc/config/guard-b
    case $1 in
        truncated) head -c 1000 "$GD/snapshot.tar.gz" >"$GD/x" && mv "$GD/x" "$GD/snapshot.tar.gz" ;;
        flipped) { head -c 5000 "$GD/snapshot.tar.gz"; printf 'X'; tail -c +5002 "$GD/snapshot.tar.gz"; } >"$GD/x" && mv "$GD/x" "$GD/snapshot.tar.gz" ;;
        checksum) sed -i 's/^sha256=.*/sha256=0000000000000000000000000000000000000000000000000000000000000000/' "$GD/state" ;;
        entries) sed -i 's/^entries=.*/entries=3/' "$GD/state" ;;
        missing) rm "$GD/snapshot.tar.gz" ;;
        emptyrecord) sed -i -e 's/^sha256=.*/sha256=/' -e 's/^entries=.*/entries=/' "$GD/state" ;;
    esac
    etc_inodes >"$T/ino.before"
}

for case in truncated flipped checksum entries missing emptyrecord; do
    guard_setup
    plant
    : >"$T/events"
    damage "$case"
    SSH_CONNECTION=$CONN_B run_g undo
    lw_expect_eq "$RC" 0 "undo with a damaged snapshot ($case)"
    # nothing removed and nothing written (R144c)
    etc_inodes >"$T/ino.after"
    cmp -s "$T/ino.before" "$T/ino.after" || lw_fail "$case: /etc changed, the snapshot did not match its record"
    [ -e /etc/config/guard-added ] || lw_fail "$case: a file was removed"
    lw_expect_eq "$(cat /etc/config/guard-a)" changed "$case: a file was written"
    # the router still restarts, nothing is armed, the failure is shown
    lw_expect_eq "$(reboots)" 1 "$case: restarts"
    syslog_has 'lw-guard: putting back failed: ' || lw_fail "$case: no log line"
    lw_expect_eq "$(state_get phase)" failed "$case: phase"
    expect_g 0 "lw-guard: putting back failed: $(state_get error). lw-guard undo tries again." status
    case $case in
        missing) [ ! -e "$GD/snapshot.tar.gz" ] ;;
        *) [ -f "$GD/snapshot.tar.gz" ] ;;
    esac || lw_fail "$case: the snapshot is not kept as it was"
    [ ! -e /tmp/lw-guard-stage ] || lw_fail "$case: the staging directory stays"
    # R140b: start refuses while it waits; R142c: ok drops it
    sig=$(cat "$GD/state")
    expect_g 1 'lw-guard: a failed putting back is waiting. Send lw-guard undo to try again or lw-guard ok to drop it.' start 5
    lw_expect_eq "$(cat "$GD/state")" "$sig" "$case: the record after a refused start"
    SSH_CONNECTION=$CONN_A expect_g 0 'lw-guard: snapshot dropped, the settings stay as they are.' ok
    [ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] || lw_fail "$case: ok kept files"
    expect_g 0 'lw-guard: not armed.' status
    lw_expect_eq "$(cat /etc/config/guard-a)" changed "$case: the settings after ok"
    expect_g 0 "$STARTED" start 5
    SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok
done

# the deadline with a damaged snapshot: the countdown ends, the router restarts, the bot is told it failed
guard_setup
plant
: >"$T/events"
uci -q set lonewrt.notify=notify
uci -q set lonewrt.notify.token='123456789:TESTtoken'
uci -q set lonewrt.notify.chat=-100123
uci -q commit lonewrt
damage checksum
tick 400
wait_for 12 reboot_seen || lw_fail "no restart at the deadline with a damaged snapshot"
sleep 1
lw_expect_eq "$(reboots)" 1 "restarts at the deadline"
lw_expect_eq "$(lw_link_get kind "$GD/mark" 2>/dev/null || sed -n 's/^kind=//p' "$GD/mark")" failed "the bot's message after a failed putting back"
wait_for 5 countdown_gone || lw_fail "the countdown stays after a failed putting back"
etc_inodes >"$T/ino.after"
cmp -s "$T/ino.before" "$T/ino.after" || lw_fail "/etc changed at the deadline with a damaged snapshot"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: snapshot dropped, the settings stay as they are.' ok
[ -f "$GD/mark" ] || lw_fail "ok deleted the mark of the bot's message"
rm -f "$GD/mark"
uci -q delete lonewrt.notify
uci -q commit lonewrt

# --- a write that fails: the rest is put back, the error names the file, `undo` tries again
guard_setup
plant
: >"$T/events"
damage none
echo 'etc/config/guard-a' >"$T/cp-fail"
run_g undo
lw_expect_eq "$RC" 0 "undo with a write that fails"
lw_expect_eq "$OUT" 'lw-guard: putting back now, the router restarts.' "the one line of undo with a write that fails (R140)"
lw_expect_eq "$(cat /etc/config/guard-a)" changed "a file whose write failed"
lw_expect_eq "$(cat /etc/config/guard-b)" data2 "a file after the one that failed is put back"
[ ! -e /etc/config/guard-added ] || lw_fail "a file added stays after a failed write elsewhere"
lw_expect_eq "$(find /etc -name '.lw-guard*' | wc -l | tr -d ' ')" 0 "temp files after a failed write"
lw_expect_eq "$(reboots)" 1 "restarts after a failed write"
lw_expect_eq "$(state_get phase)" failed "phase after a failed write"
expect_g 0 'lw-guard: putting back failed: cannot write /etc/config/guard-a. lw-guard undo tries again.' status
rm -f "$T/cp-fail"
: >"$T/events"
run_g undo
lw_expect_eq "$RC" 0 "the second undo"
lw_expect_eq "$(cat /etc/config/guard-a)" data "the file after the second undo"
lw_expect_eq "$(reboots)" 1 "restarts after the second undo"
expect_g 0 'lw-guard: not armed.' status

# a removal that fails: the writes still happen
guard_setup
plant
: >"$T/events"
damage none
echo '/etc/config/guard-added' >"$T/rm-fail"
run_g undo
lw_expect_eq "$RC" 0 "undo with a removal that fails"
lw_expect_eq "$(cat /etc/config/guard-a)" data "a file put back after a failed removal"
lw_expect_eq "$(cat /etc/config/guard-b)" data2 "a removed file put back after a failed removal"
expect_g 0 'lw-guard: putting back failed: cannot remove /etc/config/guard-added. lw-guard undo tries again.' status
lw_expect_eq "$(reboots)" 1 "restarts after a failed removal"
echo ok

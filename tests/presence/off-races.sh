# R84c/R84e: barriers in the class writer and the RAM wipe exercise off and class races.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

wait_for_file() {
    for _ in $(seq 1 10); do
        [ ! -e "$1" ] || return 0
        sleep 1
    done
    lw_fail "did not reach $1"
}

setup_race() {
    pr_setup
    lw-presence on
    lw-presence class "$HUB" home
    mkdir -p "$T/pr/bin"
    cat >"$T/pr/bin/$1" <<'HOOK'
#!/bin/sh
cmd=${0##*/}
pause() {
    : >/lwtest/pr/writer-paused
    for _ in $(seq 1 12); do
        [ ! -e /lwtest/pr/resume ] || return
        sleep 1
    done
}
case "${BARRIER:-} $cmd $*" in
    setup\ awk*classes | request\ tr\ -d\ : | queue\ flock\ -x\ 9 | \
    rename\ mv*classes*classes | \
    auto\ mv*classes*last | auto\ rm*classes.tmp.*classes)
        [ "${BARRIER:-}" != auto ] || flock -u 5
        pause ;;
    buffer\ awk*classes)
        # BusyBox awk can exit 0 after a buffered stdout write hits ENOSPC.
        case $(readlink "/proc/$$/fd/1") in */.class-*/classes) exit 0 ;; esac
        ;;
    visible\ mv*classes*classes)
        /bin/busybox mv "$@" || exit "$?"
        pause
        exit 0 ;;
esac
[ "$cmd" != flock ] || exec /usr/bin/flock "$@"
exec /bin/busybox "$cmd" "$@"
HOOK
    chmod +x "$T/pr/bin/$1"
}

start_writer() {
    BARRIER="$1" PATH="$T/pr/bin:$PATH" lw-presence class "${2:-$TV}" "${3:-guest}" \
        2>"$T/pr/writer.err" &
    writer=$!
    wait_for_file "$T/pr/writer-paused"
}

resume_writer() {
    : >"$T/pr/resume"
    writer_rc=0
    wait "$writer" || writer_rc=$?
}

expect_revoked() {
    lw_expect_eq "$writer_rc" 1 "a revoked class write exits 1"
    lw_expect_eq "$(cat "$T/pr/writer.err")" \
        "lw-presence: presence is off, the setting was not stored" \
        "a revoked class write prints one error"
}

hold_ram() {
    (
        flock -x 8
        : >"$T/pr/ram-held"
        for _ in $(seq 1 18); do
            [ ! -e "$T/pr/release-ram" ] || exit 0
            sleep 1
        done
    ) 8>/tmp/lw-presence/data.lock &
    holder=$!
    wait_for_file "$T/pr/ram-held"
}

start_off() {
    LW_PRESENCE_CLASS_WAIT=1 lw-presence off &
    off=$!
    for _ in $(seq 1 10); do
        [ "$(uci -q get lw_state.settings.presence)" != 0 ] || return 0
        sleep 1
    done
    lw_fail "off never stored the switch"
}

finish_off() {
    : >"$T/pr/release-ram"
    wait "$holder"
    wait "$off" || lw_fail "off failed"
}

setup_timeout() {
    setup_race awk
    start_writer setup
    LW_PRESENCE_CLASS_WAIT=1 timeout 3 lw-presence off ||
        lw_fail "a class writer in the UCI setup check blocked off"
    kill -0 "$writer" || lw_fail "the class writer did not outlast off"
    resume_writer
    expect_revoked
}

request_during_off() {
    setup_race tr
    hold_ram
    start_off
    start_writer request
    finish_off
    lw-presence on
    resume_writer
    [ ! -e /etc/lw-presence/classes ] ||
        lw_fail "a request made during deletion wrote into the next generation"
    expect_revoked
}

luci_queue() {
    setup_race flock
    BARRIER=queue PATH="$T/pr/bin:$PATH" /usr/libexec/lw-presence-action \
        class 00:11:22:00:00:01 guest >"$T/pr/reply" &
    writer=$!
    wait_for_file "$T/pr/writer-paused"
    lw-presence off
    lw-presence on
    resume_writer
    lw_expect_eq "$writer_rc" 0 "LuCI reports write failures as JSON"
    lw_expect_eq "$(cat "$T/pr/reply")" '{"ok":false,"error":"class"}' "LuCI binds before the queue"
    [ ! -e /etc/lw-presence/classes ] || lw_fail "a queued LuCI write crossed the off/on boundary"
}

late_rename() {
    setup_race mv
    start_writer rename
    hold_ram
    start_off
    resume_writer
    if grep -q "^$TV guest$" /etc/lw-presence/classes 2>/dev/null; then
        lw_fail "a late rename published its setting while off waited for the RAM wipe"
    fi
    expect_revoked
    finish_off
}

failed_off() {
    mkdir -p "$T/pr/fail"
    cat >"$T/pr/fail/uci" <<'HOOK'
#!/bin/sh
case "$*" in *'set lw_state.settings.presence=0') exit 1 ;; esac
exec /sbin/uci "$@"
HOOK
    cat >"$T/pr/fail/rm" <<'HOOK'
#!/bin/sh
case "$*" in *lw-presence.deleting*) exit 1 ;; esac
exec /bin/busybox rm "$@"
HOOK
    chmod +x "$T/pr/fail/"*
    if LW_PRESENCE_CLASS_WAIT=1 PATH="$T/pr/fail:$PATH" lw-presence off; then
        lw_fail "off reported success after a state write failure"
    fi
}

failed_rename() {
    setup_race mv
    start_writer rename
    failed_off
    resume_writer
    expect_revoked
    lw_expect_eq "$(cat /etc/lw-presence/classes)" "$HUB home" "a revoked write stays discarded"
    lw-presence start
    lw_expect_eq "$(cat /etc/lw-presence/classes)" "$HUB home" "startup keeps committed-on data"
    lw_expect_eq "$(uci -q get lw_state.settings.presence)" 1 "startup keeps the committed switch"
}

failed_off_recovery() {
    setup_race mv
    failed_off
    lw-presence start
    lw_expect_eq "$(uci -q get lw_state.settings.presence)" 1 "failed off leaves no pending wipe"
    lw_expect_eq "$(cat /etc/lw-presence/classes)" "$HUB home" "startup retains published data"
}

failed_retirement() {
    setup_race mv
    cat >"$T/pr/bin/mv" <<'HOOK'
#!/bin/sh
case "$*" in *'.class-'*'.retired-'*) exit 1 ;; esac
exec /bin/busybox mv "$@"
HOOK
    if PATH="$T/pr/bin:$PATH" lw-presence off; then
        lw_fail "off reported success after a failed retirement"
    fi
    lw_expect_eq "$(uci -q get lw_state.settings.presence)" 1 "failed retirement keeps presence on"
    lw_expect_eq "$(cat /etc/lw-presence/classes)" "$HUB home" "failed retirement preserves classes"
    lw-presence class "$TV" guest || lw_fail "failed retirement left class admission closed"
    grep -qx "$TV guest" /etc/lw-presence/classes || lw_fail "subsequent class write was lost"
    lw-presence off
    [ ! -e /etc/lw-presence ] || lw_fail "retry left staging or published settings"
}

failed_state_lock() {
    setup_race mv
    (
        flock -x 4
        : >"$T/pr/state-locked"
        for _ in $(seq 1 10); do
            [ ! -e "$T/pr/release-state" ] || break
            sleep 1
        done
    ) 4>/tmp/lw-state.lock &
    state_holder=$!
    wait_for_file "$T/pr/state-locked"
    if LW_STATE_WAIT=1 lw-presence off; then lw_fail "off bypassed the state lock"; fi
    lw-presence class "$TV" guest || lw_fail "the busy state lock left class admission closed"
    : >"$T/pr/release-state"
    wait "$state_holder"
}

enable_durability() {
    pr_setup 0
    mkdir "$T/pr/bin"
    cat >"$T/pr/bin/fsync" <<'HOOK'
#!/bin/sh
if [ "$1" = /etc/config ] && [ "$(uci -q get /etc/config/lw_state.settings.presence)" = 1 ]; then
    if flock -n /tmp/lw-state.lock true; then
        : >/lwtest/pr/fsync-unlocked
    fi
    : >/lwtest/pr/syncing-on
    [ "${FAIL_SYNC_ON:-0}" = 0 ] || exit 1
fi
exec /bin/busybox fsync "$@"
HOOK
    chmod +x "$T/pr/bin/fsync"
    for attempt in first retry; do
        if FAIL_SYNC_ON=1 PATH="$T/pr/bin:$PATH" lw-presence on; then
            lw_fail "$attempt enable succeeded without syncing the UCI rename"
        fi
        [ -e "$T/pr/syncing-on" ] || lw_fail "$attempt enable did not try to sync UCI"
        if lw-presence _class-admit; then lw_fail "$attempt enable published admission"; fi
        lw_expect_eq "$(uci -q get /etc/config/lw_state.settings.presence)" 1 "UCI rename succeeded"
        rm "$T/pr/syncing-on"
    done
    PATH="$T/pr/bin:$PATH" lw-presence on
    [ -e "$T/pr/syncing-on" ] || lw_fail "successful retry did not sync UCI"
    [ ! -e "$T/pr/fsync-unlocked" ] || lw_fail "enabled state was synced outside D328"
    lw-presence class "$TV" guest || lw_fail "successful retry did not publish admission"
}

last_auto() {
    setup_race mv
    cp "$T/pr/bin/mv" "$T/pr/bin/rm"
    start_writer auto "$HUB" auto
    LW_PRESENCE_CLASS_WAIT=1 lw-presence off
    lw-presence on
    # The barrier released the test writer's lock so a real class command can publish first.
    lw-presence class "$TV" guest
    resume_writer
    expect_revoked
    lw_expect_eq "$(cat /etc/lw-presence/classes)" "$TV guest" \
        "a late final Auto keeps the new setting"
}

visible_rename() {
    setup_race mv
    start_writer visible
    failed_off
    resume_writer
    lw_expect_eq "$writer_rc" 0 "an already published write returns success"
    lw_expect_eq "$(cat /etc/lw-presence/classes)" "$(printf '%s home\n%s guest' "$HUB" "$TV")" \
        "the failed off keeps both published settings"
}

live_candidate() {
    setup_race mv
    start_writer rename
    lw-presence on
    lw-presence start
    resume_writer
    lw_expect_eq "$writer_rc" 0 "idempotent on/start preserve the candidate"
    grep -qx "$TV guest" /etc/lw-presence/classes || lw_fail "the live candidate vanished"
}

buffered_write() {
    setup_race awk
    BARRIER=buffer PATH="$T/pr/bin:$PATH" lw-presence class "$TV" guest
    lw_expect_eq "$(cat /etc/lw-presence/classes)" "$(printf '%s home\n%s guest' "$HUB" "$TV")" \
        "a buffered awk write cannot turn a class update into final Auto"
}

cache_key() {
    setup_race cat
    cat >"$T/pr/bin/cat" <<'HOOK'
#!/bin/sh
case "$*" in
    /tmp/lw-presence/cache/key) /bin/busybox rm -f "$1" ;;
esac
exec /bin/busybox cat "$@"
HOOK
    PATH="$T/pr/bin:$PATH" lw-presence ready 2>"$T/pr/cache.err" || :
    [ ! -s "$T/pr/cache.err" ] ||
        lw_fail "cache miss on a disappearing key: $(cat "$T/pr/cache.err")"
}

case ${1:-all} in
    all)
        setup_timeout; request_during_off; luci_queue; late_rename; failed_rename
        failed_off_recovery; failed_retirement; failed_state_lock; enable_durability
        last_auto; visible_rename; live_candidate; buffered_write; cache_key ;;
    *) "$1" ;;
esac
echo ok

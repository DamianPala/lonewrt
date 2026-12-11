# R136b, D476: before its start a walk waits up to 2 min (scaled to 4 s here) for each running action of
# the rule to end: the ladder's cycle (its restart and its LTE probe), a restart of wwan by watchcat, the
# watcher or Auto-APN (the negotiation mark and the reconnect reservation), a band change of LTE
# quality (the bands lock), a backup Wi-Fi switch (the lifecycle lock), the start routine of R11 (its run
# lock) and an Auto-APN worker (its run lock). For each there are two cases: the action holds past the
# wait (no step, nothing touched, no hold left, the stored path kept, `router busy`) and the action ends
# inside the wait (the walk goes on). Nothing here starts a job: the actions are the marks and locks
# their scripts leave.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/ussd.inc
. /fw/tests/notify/ussd.inc

export LW_USSD_WAIT=4
BUSY="$N: router busy, send the ussd again in a few minutes."
FAMILY=/var/run/lw-family/negotiating
RESERVE=/var/run/lw-linkwatch/v4reserve
up_now() { cut -d. -f1 "$T/uptime"; }

# start_X SECONDS: action X begins and ends by itself after SECONDS (the held cases use one far past the wait)
start_ladder() {
    sh -c "sleep $1; : wwan-recover" &
    ln -sf "$!:$!:1000" /tmp/wwan-recover.lock
}
start_mark() { # SECONDS FILE: a mark whose writer removes it after SECONDS
    mkdir -p "${2%/*}"
    chmod 755 "${2%/*}"
    echo $(($(up_now) + 50)) >"$2"
    (sleep "$1"; rm -f "$2") &
}
start_negotiating() { start_mark "$1" "$FAMILY"; }
start_reserve() { start_mark "$1" "$RESERVE"; }
start_lock() { # SECONDS FILE: a process holds the flock of FILE for SECONDS
    mkdir -p "${2%/*}"
    ( flock 9; sleep "$1" ) 9>"$2" &
    sleep 1
}
start_bands() { start_lock "$1" /tmp/lw-bands.lock; }
start_wifi() { start_lock "$1" /var/run/lw-wifi-backup/lifecycle.lock; }
start_modemmode() { start_lock "$1" /tmp/lw-modem-mode.lock; }
start_apn() { start_lock "$1" /tmp/lw-apn.lock; }
stop_all() {
    # shellcheck disable=SC2046  # the pids are numbers
    kill $(pgrep -f 'sleep 77') 2>/dev/null || :
    wait 2>/dev/null || :
    rm -f "$FAMILY" "$RESERVE" /tmp/wwan-recover.lock
    sleep 1
}

for part in ladder negotiating reserve bands wifi modemmode apn; do
    # --- held past the wait: busy, nothing touched, the path stays
    fresh
    stop_all
    ussd "$A1" 'ussd *100# 1'
    : >"$T/events"
    rm -f "$T/modem/zsnt-sets" "$FWD" "$U/log" "$U/steps"
    rm -rf /var/run/lw-ussd
    "start_$part" 77
    mark
    ussd "$A1" 'ussd 2'
    lw_expect_eq "$(text_n 1)" "$BUSY" "$part runs past the wait"
    lw_expect_eq "$(steps_sent)" "" "$part: no step"
    lw_expect_eq "$(zsets)" "" "$part: the mode was not touched"
    lw_expect_eq "$(cat "$T/events")" "" "$part: wwan was not touched"
    lw_expect_eq "$(hold_is)" none "$part: the hold is gone, no tail"
    ! grep -q '^wnum=' "$FWD" 2>/dev/null || lw_fail "$part: a window stays for a walk that did not run"
    [ ! -e /etc/lw-notify/ussd-walk ] || lw_fail "$part: the walk's record stays on flash"
    stop_all
    # the action is over: the same ussd walks the stored path
    mark
    ussd "$A1" 'ussd 2'
    lw_expect_eq "$(text_n 1)" "$N: Your bonus is 5 units. [end]
Next time in one SMS: ussd *100# 1 2" "$part: the path stayed for the ussd sent again"

    # --- ends inside the wait: the walk goes on
    fresh
    stop_all
    "start_$part" 2
    mark
    ussd "$A1" 'ussd *100#'
    lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Main menu" "$part ends inside the wait"
    lw_expect_eq "$(steps_sent)" '*100#' "$part: the step went after the wait"
    lw_expect_eq "$(cat "$T/modem/zsnt")" 6,0,0 "$part: the mode is back"
    stop_all
done

# an action that is over leaves nothing behind that holds: a lock file nobody holds, a mark past its
# deadline, a ladder lock naming a process that is gone, a damaged mark
fresh
stop_all
: >/tmp/lw-bands.lock
: >/tmp/lw-apn.lock
: >/tmp/lw-modem-mode.lock
mkdir -p /var/run/lw-wifi-backup /var/run/lw-family /var/run/lw-linkwatch
: >/var/run/lw-wifi-backup/lifecycle.lock
echo $(($(up_now) - 5)) >"$FAMILY"
echo 'not a number' >"$RESERVE"
ln -sf 99999999:99999999:1000 /tmp/wwan-recover.lock
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1 | head -n 1)" "$N: Main menu" "marks and locks of actions that are over hold nothing"
rm -f "$FAMILY" "$RESERVE" /tmp/wwan-recover.lock

# a mark far in the future holds only as the readers read it (capped at 60 s from the read), so it holds
fresh
stop_all
echo $(($(up_now) + 5000)) >"$FAMILY"
mark
ussd "$A1" 'ussd *100#'
lw_expect_eq "$(text_n 1)" "$BUSY" "a far-future mark is read as the watcher reads it, capped, and holds"
rm -f "$FAMILY"
echo ok

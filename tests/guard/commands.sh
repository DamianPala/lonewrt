# R140, R140a, R140b, R140c, R141b, R142, R143: the four commands, the lines they print and their exit codes;
# usage errors arm nothing; one guard at a time.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup

USAGE='usage: lw-guard start [minutes] [path...] | ok | undo | status'
no_guard() { [ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] || lw_fail "$1: something is armed or saved"; }

mkdir -p /root /overlay /rom /var/x /usr/lib/lw/gdir
echo x >/root/f
echo x >/overlay/f
echo x >/rom/f
echo x >/tmp/f
echo x >/var/x/f
# --- usage errors: exit 2, the usage line, nothing armed (R140, R140a, R141b)
for args in 'start 0' 'start 61' 'start abc' 'start 5.5' 'start 100' 'start -1' 'start 5 usr/sbin/lw-notify' \
    'start 5 /' 'start 5 /usr' 'start 5 /usr/' 'start 5 /root' 'start 5 /tmp/x' 'start 5 /etc' 'start 5 /etc/hosts' \
    'start 5 /overlay' 'start 5 /overlay/f' 'start 5 /rom/f' 'start 5 /root/f' 'start 5 /tmp/f' 'start 5 /var/x/f' 'start 5 /etc/config/network' 'start 5 /usr/lib/lw/gdir/' 'start 5 /usr/nonexistent' 'start 5 /usr/sbin/../../etc/passwd' 'start 5 /usr//sbin' \
    'start 5 /usr/sbin/lw-notify extra' 'bogus' 'ok x' 'undo x' 'status x'; do
    # shellcheck disable=SC2086  # the words of the case are the arguments
    run_g $args
    lw_expect_eq "$RC" 2 "exit code of 'lw-guard $args'"
    lw_expect_eq "$OUT" "$USAGE" "usage line of 'lw-guard $args'"
    no_guard "lw-guard $args"
done
run_g
lw_expect_eq "$RC:$OUT" "2:$USAGE" "no argument"
run_g start ''
lw_expect_eq "$RC:$OUT" "2:$USAGE" "an empty argument"
run_g start 5 '/usr/sbin/with
newline'
lw_expect_eq "$RC:$OUT" "2:$USAGE" "a path with a line break"

# --- nothing armed: status 0, ok and undo refuse with 1
expect_g 0 'lw-guard: not armed.' status
expect_g 1 'lw-guard: nothing to confirm.' ok
expect_g 1 'lw-guard: nothing to undo.' undo
lw_expect_eq "$(reboots)" 0 "undo with nothing armed restarts"

# --- start: the line, the minutes (10 by default), status with the minutes rounded up (R140c)
expect_g 0 'lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start 5
expect_g 0 'lw-guard: armed, 5 min left' status
tick 1
expect_g 0 'lw-guard: armed, 5 min left' status
tick 60
expect_g 0 'lw-guard: armed, 4 min left' status
lw_expect_eq "$(state_get deadline)" 1300 "deadline is the uptime plus the minutes"
# R140b: a start while armed changes nothing
sig=$(cat "$GD/state")
expect_g 1 'lw-guard: already armed, 4 min left. Send lw-guard ok or lw-guard undo first.' start 3
expect_g 1 'lw-guard: already armed, 4 min left. Send lw-guard ok or lw-guard undo first.' start
lw_expect_eq "$(cat "$GD/state")" "$sig" "the state after a refused start"
# R142: ok from a new connection keeps the change; the snapshot and the record are gone, the countdown too
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok
no_guard "after ok"
expect_g 0 'lw-guard: not armed.' status
expect_g 1 'lw-guard: nothing to confirm.' ok
sleep 2
lw_expect_eq "$(reboots)" 0 "a restart after ok"
[ ! -e /tmp/lw-guard.run ] || lw_fail "the countdown record stays after ok"

# --- the default is 10 min; paths are listed by status (R140c); the time of the start only with a synced clock
expect_g 0 'lw-guard: armed for 10 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start
expect_g 0 'lw-guard: armed, 10 min left' status
lw_expect_eq "$(state_get deadline)" $(($(cut -d. -f1 "$T/uptime") + 600)) "default minutes"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok
mkdir -p "/usr/lib/lw/dir with space"
expect_g 0 'lw-guard: armed for 60 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start 60 /usr/sbin/lw-notify /usr/lib/lw/common.sh "/usr/lib/lw/dir with space"
expect_g 0 'lw-guard: armed, 60 min left, also /usr/sbin/lw-notify /usr/lib/lw/common.sh /usr/lib/lw/dir with space' status
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok
mkdir -p /var/state
echo ntp >/var/state/dnsmasqsec
want=$(date -d @1700000000 +%H:%M)
expect_g 0 'lw-guard: armed for 1 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start 1
expect_g 0 "lw-guard: armed, 1 min left, since $want" status
expect_g 1 'lw-guard: already armed, 1 min left. Send lw-guard ok or lw-guard undo first.' start 1
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok

# --- minutes with leading zeros are minutes; the highest is 60 (R140a)
expect_g 0 'lw-guard: armed for 7 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start 007
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok

# --- one line, starting with the tag, for every answer (R140)
for a in status ok undo; do
    run_g $a
    lw_expect_eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 1 "lines of lw-guard $a"
    case $OUT in 'lw-guard: '*) ;; *) lw_fail "lw-guard $a: $OUT" ;; esac
done
echo ok

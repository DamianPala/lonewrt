# R140, R141b, R142, R144, R144a, R144c, R144d, R146: edges of the guard that the other scripts do not reach.
# `undo` that cannot record the state leaves the countdown running; putting back sets the saved mode of a
# setuid file after it has set the owner; a dangling link may be a named path; a path in two named directories
# fails once; a mark of an earlier guard is not erased by a putting back that wrote none; the countdown record
# matches the whole id.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc

STARTED='lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'
# fail_records FROM: the Nth and every later record of the guard's state (a rename onto .../state) fails; the
# start that came before counts too, so FROM 1 is the first record after this call
fail_records() {
    echo 0 >"$T/mv-calls"
    echo "$1" >"$T/mv-fail-from"
}
records_ok() { rm -f "$T/mv-fail-from"; }

# --- undo that cannot record `putting-back` leaves the guard armed with its countdown (R144a, R144d)
guard_setup
guard_stubs
expect_g 0 "$STARTED" start 5
countdown_alive || lw_fail "no countdown after start"
fail_records 1
SSH_CONNECTION=$CONN_B expect_g 1 'lw-guard: cannot record the state on flash, no restart' undo
countdown_alive || lw_fail "undo that could not record the state stopped the countdown"
lw_expect_eq "$(state_get phase)" armed "phase after an undo that could not record"
records_ok
expect_g 0 'lw-guard: armed, 5 min left' status
echo late >/etc/config/guard-late
tick 400
wait_for 10 reboot_seen || lw_fail "the countdown did not put back after the failed undo"
[ ! -e /etc/config/guard-late ] || lw_fail "the countdown did not remove what the change added"
# and an undo that can record stops it (R144a: no process stays)
guard_setup
guard_stubs
expect_g 0 "$STARTED" start 5
countdown_alive || lw_fail "no countdown after start"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
countdown_gone || lw_fail "the countdown runs after undo"

# --- a changed owner never costs the saved mode of an unchanged file: chown takes the setuid and setgid bits off
guard_setup
guard_stubs
echo suid >/etc/suid-owner
chmod 4755 /etc/suid-owner
echo sgid >/etc/sgid-owner
chmod 2755 /etc/sgid-owner
expect_g 0 "$STARTED" start 5
# the sandbox has no second user to give a file to: the stand-in ls shows the file with another owner, and the
# guard puts the saved one back with the real chown
echo /etc/suid-owner >"$T/ls-owner"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
rm -f "$T/ls-owner"
[ ! -e "$GD/state" ] || lw_fail "putting back did not finish: $(state_get error)"
lw_expect_eq "$(ls -ldn /etc/suid-owner | awk '{print $1}')" -rwsr-xr-x "the mode of a setuid file after its owner was put back"
lw_expect_eq "$(ls -ldn /etc/sgid-owner | awk '{print $1}')" -rwxr-sr-x "the mode of a setgid file next to it"
guard_setup
guard_stubs
expect_g 0 "$STARTED" start 5
echo /etc/sgid-owner >"$T/ls-owner"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
rm -f "$T/ls-owner"
lw_expect_eq "$(ls -ldn /etc/sgid-owner | awk '{print $1}')" -rwxr-sr-x "the mode of a setgid file after its owner was put back"

# --- R141b: a dangling link may be a named path, saved as a link
guard_setup
ln -s /nonexistent/guard-target /usr/lib/lw/dangling
expect_g 0 "$STARTED" start 5 /usr/lib/lw/dangling
rm /usr/lib/lw/dangling
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
[ -L /usr/lib/lw/dangling ] && [ "$(readlink /usr/lib/lw/dangling)" = /nonexistent/guard-target ] ||
    lw_fail "a dangling link named at start is not back"
rm /usr/lib/lw/dangling
# a name that does not exist at all is still refused
run_g start 5 /usr/lib/lw/does-not-exist
lw_expect_eq "$RC" 2 "start with a path that is not there"

# --- a path in two named directories is listed, removed and counted once (R144c)
guard_setup
guard_stubs
mkdir -p /usr/lib/lw/ov/a/b
echo saved >/usr/lib/lw/ov/a/b/saved
expect_g 0 "$STARTED" start 5 /usr/lib/lw/ov/a /usr/lib/lw/ov/a/b
echo added >/usr/lib/lw/ov/a/b/added
echo /usr/lib/lw/ov/a/b/added >"$T/rm-fail"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
rm -f "$T/rm-fail"
lw_expect_eq "$(state_get phase)" failed "phase when one removal fails"
lw_expect_eq "$(state_get error)" 'cannot remove /usr/lib/lw/ov/a/b/added' "error for a path in two named directories"
rm -r /usr/lib/lw/ov

# --- R146: a mark of an earlier guard that the bot has not sent stays when this putting back wrote none
guard_setup
guard_stubs
guard_bot_on
mkdir -p "$GD"
printf 'kind=deadline\nmin=3\nboot=boot-earlier\n' >"$GD/mark"
cp "$GD/mark" "$T/mark.earlier"
expect_g 0 "$STARTED" start 5
fail_records 2
SSH_CONNECTION=$CONN_B expect_g 1 'lw-guard: cannot record the state on flash, no restart' undo
cmp -s "$GD/mark" "$T/mark.earlier" || lw_fail "the mark of an earlier guard was erased by an undo (no mark of its own)"
lw_expect_eq "$(state_get phase)" putting-back "phase when the record of the end cannot be written"
lw_expect_eq "$(reboots)" 0 "a restart that cannot be recorded"
records_ok
# a putting back at the deadline that wrote a mark takes it back when it cannot go on
guard_setup
guard_stubs
guard_bot_on
expect_g 0 "$STARTED" start 5
fail_records 2
tick 400
wait_for 10 sh -c "grep -q 'cannot record the state on flash' '$T/syslog'" || lw_fail "the countdown did not try to put back"
sleep 1
[ ! -e "$GD/mark" ] || lw_fail "a mark stays for a restart that does not come"
lw_expect_eq "$(reboots)" 0 "a restart that cannot be recorded (deadline)"
records_ok
guard_bot_off

# --- the record of the countdown matches the whole id: a process of a longer id is no countdown of this guard
guard_setup
expect_g 0 "$STARTED" start 5
id=$(state_get id)
read -r _rid _rpid </tmp/lw-guard.run
kill "$_rpid"
wait_for 5 countdown_gone || lw_fail "the countdown stays after kill"
# (the shell runs the sleep as a child, so its command line stays `... _count <id>9`)
setsid sh -c 'sleep 60; :' _count "${id}9" >/dev/null 2>&1 </dev/null &
other=$!
echo "$id $other" >/tmp/lw-guard.run
sleep 1
tr '\0' ' ' <"/proc/$other/cmdline" | grep -q "_count ${id}9 " || lw_fail "the stand-in of the longer id has no such command line"
expect_g 0 'lw-guard: armed, but the countdown is not running. Send lw-guard ok or lw-guard undo.' status
kill "$other" 2>/dev/null || :
echo ok

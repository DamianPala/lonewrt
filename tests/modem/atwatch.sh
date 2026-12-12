# R149a, R149b: the check of the AT port. What is silence (the tool's exit on its limit, a hang past the limit,
# a port that does not open, a lock held for ever) and what is an answer (OK, ERROR, +CME ERROR); 55 min of
# silence restart nothing, 60 min restart once and put the time on flash; one answer, at minute 50 or at
# any time, starts the count again; lw-siglog runs the check.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/modem/helpers.inc
. /fw/tests/modem/helpers.inc
# shellcheck source=tests/modem/atwatch.inc
. /fw/tests/modem/atwatch.inc
aw_setup
S=/tmp/lw-atwatch.state

# is_silent: one run, and whether it took the modem for silent (the state file holds the start)
is_silent() {
    lw-atwatch
    [ -f "$S" ]
}

# answers: what is silence and what is not
aw_answer
is_silent && lw_fail "an OK is silence"
echo ERROR >"$T/at/ALL"
is_silent && lw_fail "an ERROR line is silence"
echo '+CME ERROR: SIM not inserted' >"$T/at/ALL"
is_silent && lw_fail "a +CME ERROR line is silence"
aw_silent
is_silent || lw_fail "exit 2 of the tool is an answer"
lw_expect_eq "$(cat "$S")" 1000 "the start of the silence is the uptime"
aw_answer
is_silent && lw_fail "an answer did not end the silence"
[ ! -e "$S" ] || lw_fail "the state stays after an answer"
# a port that does not open
LW_AT_PORT=/dev/no-such-port is_silent || lw_fail "a port that does not open is an answer"
rm -f "$S"
# a hang past the limit
echo HANG >"$T/at/ALL"
t0=$(date +%s)
is_silent || lw_fail "a hang is an answer"
[ $(($(date +%s) - t0)) -le 6 ] || lw_fail "a hang took $(($(date +%s) - t0)) s"
aw_answer
rm -f "$S"
# a lock held for ever by a stuck process
flock /tmp/lw-at.lock sleep 600 &
holder=$!
sleep 1
t0=$(date +%s)
is_silent || lw_fail "a held lock is an answer"
[ $(($(date +%s) - t0)) -le 6 ] || lw_fail "a held lock took $(($(date +%s) - t0)) s"
# busybox flock runs the command as a child, so the child goes too
kill $(pgrep -f 'sleep 600') 2>/dev/null || :
wait "$holder" 2>/dev/null || :
no_orphans
rm -f "$S"
lw_expect_eq "$(aw_reboots)" 0 "restarts of the tests so far"

# (a) 55 min of silence: 12 samples, no restart
aw_setup
aw_silent
aw_samples 12
lw_expect_eq "$(cat "$S")" 1000 "start after 55 min"
lw_expect_eq "$(aw_reboots)" 0 "restarts after 55 min of silence"
[ ! -e /etc/lw-atwatch.stamp ] || lw_fail "stamp written without a restart"

# (b) 60 min: exactly one restart, the stamp on flash, the line before it
aw_tick 5
lw_expect_eq "$(aw_reboots)" 1 "restarts after 60 min of silence"
lw_expect_eq "$(cat /etc/lw-atwatch.stamp)" "$(cat "$T/wall")" "stamp"
lw_expect_grep "$T/syslog" ' lw-atwatch: the modem has not answered for 60 min, the router restarts$'
lw_expect_eq "$(count "$T/syslog" 'lw-atwatch:')" 1 "lines in syslog"
lw_expect_grep /etc/lw-link.restart '^cause=selfrepair$'
# the router has not gone down in the test: a later run, within 24 h, asks for nothing more
aw_tick 5
lw_expect_eq "$(aw_reboots)" 1 "restarts a run later"

# (c) an answer at minute 50 starts the count again
aw_setup
aw_silent
aw_samples 10
aw_answer
aw_tick 5
[ ! -e "$S" ] || lw_fail "the answer at minute 50 did not end the silence"
aw_silent
aw_tick 5
lw_expect_eq "$(cat "$S")" "$(cut -d. -f1 "$T/uptime")" "the silence starts again"
aw_samples 11
aw_tick 5
lw_expect_eq "$(aw_reboots)" 0 "restarts 55 min after the answer"
aw_tick 5
lw_expect_eq "$(aw_reboots)" 1 "restarts 60 min after the answer"

# the silence is counted by the uptime, so none within the first 60 min after a start
aw_setup
aw_boot 30
aw_silent
aw_samples 12
lw_expect_eq "$(aw_reboots)" 0 "restarts within 60 min after a start"
aw_tick 5
lw_expect_eq "$(aw_reboots)" 1 "restarts 60 min after a start"

# a damaged or too new state starts the silence at this run
aw_setup
aw_silent
echo abc >"$S"
lw-atwatch
lw_expect_eq "$(cat "$S")" "$(cut -d. -f1 "$T/uptime")" "damaged state"
echo 999999 >"$S"
lw-atwatch
lw_expect_eq "$(cat "$S")" "$(cut -d. -f1 "$T/uptime")" "state ahead of the uptime"

# lw-siglog runs the check, after its line, and ends within its limits with a silent modem
aw_setup
aw_silent
lw_uptime_set 5000
echo 1400 >"$S"
lw_net down down
t0=$(date +%s)
LW_SIGLOG_LIMIT=2 LW_SIGLOG_AT_LIMIT=2 lw-siglog
[ $(($(date +%s) - t0)) -le 12 ] || lw_fail "siglog with a silent modem took $(($(date +%s) - t0)) s"
lw_expect_eq "$(aw_reboots)" 1 "restarts by lw-siglog"
lw_expect_grep /tmp/lw-signal.log ' zsnt=? '
echo ok

# R104: lw-siglog ends every run with the guard, after its own line; a guard that fails or hangs does not
# change the line, the exit code or the 240 s of R28b (the guard has its own limit of 30 s).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/modem/helpers.inc
. /fw/tests/modem/helpers.inc
modem_setup ''
L=/tmp/lw-signal.log
lw_net up down
echo up >"$T/wg"
lw_df_free 2000

# the real guard runs: one question for the free space, nothing else happens above 768 KiB
lw-siglog
lw_expect_eq "$(lw_df_calls)" 1 "the guard ran once"
lw_expect_eq "$(grep -c ' lw-space: ' "$T/syslog" || :)" 0 "no guard line with space"

# a stand-in guard records that the line of the run was there before it started
cat >/usr/sbin/lw-space <<'EOS'
#!/bin/sh
echo "guard lines=$(wc -l </tmp/lw-signal.log)" >>/lwtest/guard-calls
exit 3
EOS
chmod 755 /usr/sbin/lw-space
rc=0
lw-siglog || rc=$?
lw_expect_eq "$rc" 0 "exit code with a guard that fails"
lw_expect_eq "$(cat "$T/guard-calls")" "guard lines=2" "the guard came after the line"
lw_expect_eq "$(wc -l <"$L")" 2 "the signal log with a failing guard"
tail -n 1 "$L" | grep -q ' zsnt=' || lw_fail "no line with a failing guard"

# a guard that hangs is stopped by the limit; the run ends in time and the line is there
cat >/usr/sbin/lw-space <<'EOS'
#!/bin/sh
sleep 300
EOS
t0=$(date +%s)
LW_SPACE_LIMIT=2 lw-siglog
[ $(($(date +%s) - t0)) -le 8 ] || lw_fail "the run took $(($(date +%s) - t0)) s with a hanging guard"
lw_expect_eq "$(wc -l <"$L")" 3 "the signal log with a hanging guard"
echo ok

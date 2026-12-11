# R142, R142a, R142c: `ok` refuses over the connection that started the guard (also every session multiplexed
# over it, which shares SSH_CONNECTION) and keeps the change over a new one; a shell without a connection, such
# as the serial console, confirms; once putting back has begun it is too late.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup

SAME='lw-guard: confirm from a new SSH connection; this one was open before the change.'
STARTED='lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'

# the R142a scenario: started over one connection, `ok` over the same one is refused and the guard stays armed
expect_g 0 "$STARTED" start 5
sig=$(cat "$GD/state")
expect_g 1 "$SAME" ok
expect_g 1 "$SAME" ok
lw_expect_eq "$(cat "$GD/state")" "$sig" "the record after a refused ok"
[ -f "$GD/snapshot.tar.gz" ] || lw_fail "a refused ok deleted the snapshot"
expect_g 0 'lw-guard: armed, 5 min left' status
# over another connection (ssh -o ControlPath=none) the changes are kept
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok
expect_g 0 'lw-guard: not armed.' status

# a shell without SSH_CONNECTION confirms, also one that unsets it over the old connection (D467)
expect_g 0 "$STARTED" start 5
run_env_u() { RC=0; OUT=$(env -u SSH_CONNECTION lw-guard "$@" 2>&1) || RC=$?; }
run_env_u ok
lw_expect_eq "$RC:$OUT" '0:lw-guard: changes kept.' "ok without SSH_CONNECTION"

# started from the console (no connection): ok from a connection, and from the console, confirm
env -u SSH_CONNECTION lw-guard start 5 >/dev/null
lw_expect_eq "$(state_get ssh)" "" "no connection recorded at a start on the console"
expect_g 0 'lw-guard: changes kept.' ok
env -u SSH_CONNECTION lw-guard start 5 >/dev/null
run_env_u ok
lw_expect_eq "$RC:$OUT" '0:lw-guard: changes kept.' "ok on the console after a start there"

# the same connection address but another port is another connection
expect_g 0 "$STARTED" start 5
SSH_CONNECTION='192.0.2.10 50001 192.0.2.1 2222' expect_g 0 'lw-guard: changes kept.' ok

# once putting back has begun, ok is too late and changes nothing (R142)
expect_g 0 "$STARTED" start 5
sed -i 's/^phase=.*/phase=putting-back/' "$GD/state"
SSH_CONNECTION=$CONN_B expect_g 1 'lw-guard: too late, the settings are being put back.' ok
[ -f "$GD/snapshot.tar.gz" ] || lw_fail "a late ok deleted the snapshot"
expect_g 0 'lw-guard: the settings are being put back.' status
expect_g 1 'lw-guard: the settings are being put back, the router restarts.' start 5
echo ok

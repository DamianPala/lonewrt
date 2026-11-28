# R85, R86h, D328: `/presence alerts on|off` answers with what is stored. When a write fails the reply is the
# failure text alone (no alert state: a staged value must not pass for a stored one); the two writes share
# one wait for the state lock whose two portions sum to it, so the bot does not stall twice. English and Polish.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/presence.inc
. /fw/tests/notify/presence.inc
stored() { uci -q get "lw_state.settings.$1" || echo '<unset>'; }
both() { echo "$(stored alert_arrived)$(stored alert_empty)"; }

pb_setup
pb_fixture

# --- every write works: the ordinary answers
tg_push "$TG_CHAT" '/presence alerts on'
pass
lw_expect_eq "$(last_text)" '🏠 Presence alerts on: Someone arrived, Flat empty again.' "both on"
lw_expect_eq "$(uci -q get lw_state.settings.alert_arrived)$(uci -q get lw_state.settings.alert_empty)" 11 "both stored on"
tg_push "$TG_CHAT" '/presence alerts off'
pass
lw_expect_eq "$(last_text)" '🏠 Presence alerts off.' "both off"
lw_expect_eq "$(uci -q get lw_state.settings.alert_arrived)$(uci -q get lw_state.settings.alert_empty)" 00 "both stored off"

# --- both writes fail: another writer holds the state lock longer than the shared wait and has an alert
# staged that differs from flash (arrived on). The two `timeout` arguments of the lock waits are read off a
# wrapper in front of `timeout`, so they are asserted, not timed: they sum to the budget, odd or even.
# The reply is the failure text alone, with no alert state line: the staged value is not flash's.
mkdir -p /tmp/tobin
REAL_TIMEOUT=$(command -v timeout)
cat >/tmp/tobin/timeout <<EOF2
#!/bin/sh
[ "\$2 \$3 \$4" != "flock -x 4" ] || echo "\$1" >>/tmp/timeout-args
exec $REAL_TIMEOUT "\$@"
EOF2
chmod +x /tmp/tobin/timeout
LW_STATE_LOCK=/tmp/lw-state.lock
export LW_STATE_LOCK
rm -f /tmp/b-has-lock /tmp/timeout-args
(
    flock -x 4
    : >/tmp/b-has-lock
    /sbin/uci set lw_state.settings.alert_arrived=1
    sleep 9
    /sbin/uci revert lw_state
) 4>"$LW_STATE_LOCK" &
holder=$!
for _w in 1 2 3 4 5; do
    [ -e /tmp/b-has-lock ] && break
    sleep 1
done
[ -e /tmp/b-has-lock ] || lw_fail "the other writer did not get the lock"
OLDPATH=$PATH
PATH=/tmp/tobin:$PATH
export PATH
FAILTEXT='⚠️ Could not save the presence alerts, try again.'
for budget in 2 3; do
    LW_STATE_WAIT=$budget
    export LW_STATE_WAIT
    : >/tmp/timeout-args
    tg_push "$TG_CHAT" '/presence alerts on'
    pass
    lw_expect_eq "$(last_text)" "$FAILTEXT" "budget $budget, both writes failed: the failure text alone, no alert state"
    lw_expect_eq "$(tr '\n' ' ' </tmp/timeout-args)" "$((budget / 2)) $((budget - budget / 2)) " \
        "budget $budget: the two lock waits sum to the budget"
done
PATH=$OLDPATH
export PATH
unset LW_STATE_WAIT
wait "$holder"
lw_expect_eq "$(both)" 00 "both writes failed: nothing changed"
lw_expect_eq "$(uci -q changes lw_state)" "" "both writes failed: nothing is left staged"

# --- one write fails: the second alert (a wrapper in front of uci refuses its `set`)
mkdir -p /tmp/ucibin
cat >/tmp/ucibin/uci <<'EOF'
#!/bin/sh
case " $* " in *" lw_state.settings.alert_empty="*) [ ! -e /tmp/uci-fail ] || exit 1 ;; esac
exec /sbin/uci "$@"
EOF
chmod +x /tmp/ucibin/uci
PATH=/tmp/ucibin:$PATH
export PATH
: >/tmp/uci-fail
tg_push "$TG_CHAT" '/presence alerts on'
pass
lw_expect_eq "$(last_text)" "$FAILTEXT" "one write failed: the failure text alone, no alert state"
lw_expect_eq "$(uci -q get lw_state.settings.alert_arrived)$(uci -q get lw_state.settings.alert_empty)" 10 "one write failed: the stored state"
lw_expect_eq "$(uci -q changes lw_state)" "" "one write failed: nothing staged"

# Polish
uci set lw_state.settings.lang=pl
uci commit lw_state
tg_push "$TG_CHAT" '/presence alerts on'
pass
case $(last_text) in
    *'Nie udało się zapisać alertów obecności, spróbuj ponownie.'*) ;;
    *) lw_fail "Polish: the answer to a failed write is $(last_text)" ;;
esac
rm -f /tmp/uci-fail
echo ok

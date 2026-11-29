QUALITY_REAL=1
. /fw/tests/quality/helpers.inc
uci set lonewrt.modem.quality=auto
umask 077
assert_auto_actions() {
    [ ! -s "$T/events" ] || lw_fail 'unexpected service action'
    if grep -qvE '^AT\+(ZCELLINFO|CEREG|ZNLOCKBAND)\?$|^AT\+ZNLOCKBAND=1,0,[0-9A-F]+,0$' \
        "$T/at-calls"; then
        lw_fail 'unexpected AT command'
    fi
}
trap assert_auto_actions EXIT
echo 80004 >"$T/mask"
echo ok >"$T/candidate-answer"
slow
cat >"$T/at-hook" <<'HOOK'
[ "$command" != 'AT+ZNLOCKBAND=1,0,80000,0' ] || {
    test -s /var/run/lw-quality/record || exit 98
    if [ ! -e "$LW_TEST/keep-cell" ]; then
        printf '42 61001 20\n' >"$LW_TEST/cell"
        : >"$LW_TEST/pings"
    fi
}
HOOK

auto_run() {
    : >"$T/echo-starts"
    : >"$T/procd"
    start_service
    [ -s "$T/procd" ] || return 0
    LW_TEST_UNTIL=$1 LW_TEST_STOP=${2:-0} LW_QUALITY_TEST_EXIT=${3:-} \
        run_configured &
    wait "$!" || [ "$?" = 137 ]
}
candidate() { awk '$2=="AT+ZNLOCKBAND=1,0,80000,0" {print $1}' "$T/sets"; }
baseline() { awk '$2=="AT+ZNLOCKBAND=1,0,80004,0" {print $1}' "$T/sets"; }
mask_is() { lw_expect_eq "$(cat "$T/mask")" "$1" 'modem mask'; }
has_record() { [ -s "$Q/record" ] || lw_fail 'record required'; }
no_record() { [ ! -e "$Q/record" ] || lw_fail 'record should have ended'; }
check_log() { lw_expect_eq "$(logs "$1")" "${2:-1}" "log: $1"; }
wait_state() {
    read -r outcome_id outcome_wait outcome_failures <"$Q/outcomes"
    lw_expect_eq "$outcome_failures" "$1" 'failed-check count'
    [ "$outcome_wait" -ge "$2" ] || lw_fail "wait ended at $outcome_wait, expected at least $2"
}
: >"$T/sets"

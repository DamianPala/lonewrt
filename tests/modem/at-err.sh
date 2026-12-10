# lw_at_err (R18): the error line of a modem answer. sms_tool prints `+CME ERROR`, `ERROR` and
# `COMMAND NOT SUPPORT` lines, and the final OK, only with -D; lw_at, which runs without it, sees
# neither. The stub honours -D the same way.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup
# shellcheck source=src/files/usr/lib/lw/common.sh
. /usr/lib/lw/common.sh

rc=0
out=$(lw_at 5 'AT+CPIN?') || rc=$?
lw_expect_eq "$out" "+CPIN: READY" "lw_at, an answer"
lw_expect_eq "$rc" 0 "lw_at, an answer, rc"
rc=0
out=$(lw_at_err 5 'AT+CPIN?') || rc=$?
lw_expect_eq "$out" "+CPIN: READY" "lw_at_err drops the final OK"
lw_expect_eq "$rc" 0 "lw_at_err, an answer, rc"

lw_at_override 'AT+CPIN?' '+CME ERROR: SIM not inserted'
rc=0
out=$(lw_at 5 'AT+CPIN?') || rc=$?
lw_expect_eq "$out" "" "lw_at does not see the CME line"
lw_expect_eq "$rc" 1 "lw_at, CME error, rc"
rc=0
out=$(lw_at_err 5 'AT+CPIN?') || rc=$?
lw_expect_eq "$out" "+CME ERROR: SIM not inserted" "lw_at_err gives the CME line"
lw_expect_eq "$rc" 1 "lw_at_err, CME error, rc"

lw_at_override 'AT+CPIN?' ERROR
rc=0
out=$(lw_at_err 5 'AT+CPIN?') || rc=$?
lw_expect_eq "$out" "ERROR" "lw_at_err gives a bare ERROR"
lw_expect_eq "$rc" 1 "lw_at_err, ERROR, rc"

lw_at_override 'AT+CPIN?' SILENT
rc=0
out=$(lw_at_err 5 'AT+CPIN?') || rc=$?
lw_expect_eq "$out" "" "lw_at_err, silence"
lw_expect_eq "$rc" 0 "lw_at_err, silence, rc"

lw_at_override 'AT+CPIN?' HANG
rc=0
lw_at_err 2 'AT+CPIN?' >/dev/null || rc=$?
lw_expect_eq "$rc" 124 "lw_at_err, a hung port, rc"

# a command the stub does not know: ERROR line with -D, exit 1
rc=0
out=$(lw_at_err 5 'AT+NOSUCH') || rc=$?
lw_expect_eq "$out" "ERROR" "lw_at_err, unknown command"
lw_expect_eq "$rc" 1 "lw_at_err, unknown command, rc"
echo ok

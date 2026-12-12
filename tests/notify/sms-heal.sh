# R34h, R34j, R34k, D486: a list that cannot be read for 30 minutes, for whatever reason (the tool
# crashes, it hangs, it prints a list nobody can read), gets the SMS store saved raw and cleared, once
# per 6 hours at most. A busy lock, a modem that does not answer and a good read in between do not count.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc

ADMIN=+48000000001
RAW=/root/sms-archive
WARN='⚠️ One SMS in the modem cannot be read.
New SMS are not posted here and SMS commands do not work until it is deleted.
Delete it in LuCI: Modem, SMS.
If you do not, the router clears the SMS store by itself after 30 minutes.'
CLEARED='⚠️ The router cleared the SMS store of the modem because one SMS could not be read.
An SMS command sent in the last half hour did not run: send it again.'

# fresh: a new world (state of RAM and flash, the store, the chat) with two old messages read once,
# so the first scan is behind us
fresh() {
    rm -rf /tmp/lw-notify /etc/lw-notify "$RAW" "$G" "$T/sms-sent" "$T/sms-sent.d" "$T/sms_idx" /opt/mvfail
    rm -f "$T/modem/sms"/* "$T/at"/* "$T/at-calls"
    notify_setup ''
    admins_set "$ADMIN"
    lw_net up down
    # indices above 49 too: the modem chooses them, and "delete all" does not reach them
    sms_in 60 +38200000001 '11/07/26 11:05:00' 'old one'
    sms_in 77 +38200000002 '11/07/26 11:06:00' 'old two'
    passes 2
    : >"$T/syslog"
}
# jump SECONDS: the clocks move, no pass runs
jump() { lw_uptime_add "$1"; wall_add "$1"; }
stored() { find "$T/modem/sms" -name '*.json' | wc -l | tr -d ' '; }
# delete calls of the tool (one per message, or "all" and the indices 50 to 99); a clearing is counted by its syslog entry
deletes() { grep -c -- '-s ME delete ' "$T/at-calls" || :; }
no_heal() { lw_expect_eq "$(heals)" 0 "clearing entries: $1"; lw_expect_eq "$(deletes)" 0 "delete calls: $1"; }
reports() { grep -c 'lw-notify: the SMS list of the modem cannot be read' "$T/syslog" || :; }
heals() { grep -c 'lw-notify: the SMS list could not be read for' "$T/syslog" || :; }
dumps() { find "$RAW" -name '*-raw.txt' 2>/dev/null | wc -l | tr -d ' '; }
dump_file() { find "$RAW" -name '*-raw.txt' | head -n 1; }

# outage CAUSE: the cause starts, and a message arrives that makes the service read the list
outage() {
    case $1 in
        crash) echo 'EXIT 139' >"$T/at/RECV" ;;
        hang) echo HANG >"$T/at/RECV" ;;
        bad) printf '{"index":160,"sender":"x"' >"$T/modem/sms/160.json" ;;
    esac
    sms_in 99 "$ADMIN" '11/07/26 11:21:00' status
    echo 99 >"$T/sms_idx"
    [ "$1" != bad ] || echo 160 >"$T/sms_idx"
}
# healed_ok: what a clearing leaves behind, checked in the scenarios (a), (b) and (c)
healed_ok() {
    lw_expect_eq "$(deletes)" "${2:-3}" "delete calls ($1)"
    lw_expect_eq "$(stored)" 0 "messages left in the store ($1)"
    lw_expect_eq "$(dumps)" 1 "raw dumps ($1)"
    _f=$(dump_file)
    lw_expect_eq "$(ls -ld "$_f" | cut -c1-10)" -rw------- "mode of the dump ($1)"
    lw_expect_eq "$(ls -ld "$RAW" | cut -c1-10)" drwx------ "mode of the archive directory ($1)"
    lw_expect_grep "$_f" '^MSG: 60$'
    lw_expect_grep "$_f" '^MSG: 77$'
    lw_expect_grep "$_f" '^07911234567890F0040B9100000060$'
    lw_expect_eq "$(heals)" 1 "syslog entries of the clearing ($1)"
    lw_expect_grep "$T/syslog" "the SMS store was saved to $_f and cleared"
    lw_expect_eq "$(last_text)" "$CLEARED" "text of the message ($1)"
    [ -z "$(LC_ALL=C tr -d '\n\040-\176' <"$T/syslog")" ] || lw_fail "syslog line is not ASCII"
}

# --- (a) the tool crashes (139) on every read: the report after 3 reads, no clearing before 30 min,
# then the dump, one delete per message, an empty store, one message, and the next command is answered
fresh
outage crash
m=$(sent)
passes 12
lw_expect_eq "$(reports)" 1 "reports of an unreadable list (crash)"
lw_expect_eq "$(sent)" $((m + 1)) "messages for a crash (the warning only)"
lw_expect_eq "$(last_text)" "$WARN" "text of the warning"
jump 1500
passes 4
no_heal "clearing before the 30 minutes"
lw_expect_eq "$(dumps)" 0 "dumps before the 30 minutes"
lw_expect_eq "$(stored)" 3 "messages before the 30 minutes"
jump 400
passes 4
healed_ok crash
lw_expect_eq "$(sent)" $((m + 2)) "messages after the clearing"
rm -f "$T/at/RECV"
passes 3
lw_expect_eq "$(deletes)" 3 "delete calls after the following passes"
n=$(sms_out)
sms_cmd "$ADMIN" status
lw_expect_eq "$(sms_out)" $((n + 1)) "reply to the SMS command after the clearing"

# --- (b) exit 0 with a list that stays unreadable after the repair: the same way
fresh
outage bad
m=$(sent)
passes 12
lw_expect_eq "$(reports)" 1 "reports of an unreadable list (bad entry)"
jump 1900
passes 4
healed_ok bad 4
lw_expect_eq "$(sent)" $((m + 2)) "messages after the clearing (bad entry)"
n=$(sms_out)
sms_cmd "$ADMIN" status
lw_expect_eq "$(sms_out)" $((n + 1)) "reply to the SMS command after the clearing (bad entry)"

# --- (c) every read runs into the time limit (124) while AT+CPMS? answers: the same way
fresh
outage hang
passes 8
lw_expect_eq "$(reports)" 1 "reports of an unreadable list (timeout)"
jump 1900
passes 4
healed_ok timeout

# --- (d) AT+CPMS? is silent as well: the modem itself is not alive, nothing is cleared; it is cleared in
# the pass where the modem answers again. A store that is empty by the count is not cleared either
fresh
outage crash
echo SILENT >"$T/at/AT_CPMS_"
passes 12
lw_expect_eq "$(reports)" 1 "reports with a silent modem"
jump 2000
passes 6
no_heal "clearing with a silent modem"
lw_expect_eq "$(dumps)" 0 "dumps with a silent modem"
lw_expect_eq "$(heals)" 0 "clearing entries with a silent modem"
rm -f "$T/at/AT_CPMS_"
passes 4
lw_expect_eq "$(heals)" 1 "clearing once the modem answers"
fresh
echo 'EXIT 139' >"$T/at/RECV"
sms_put "$ADMIN" status
passes 8
rm -f "$T/modem/sms"/*
jump 2000
passes 6
no_heal "clearing with a store that counts 0"

# --- (e) a busy lock is no failed read: no count, no report, no clearing however long it lasts
fresh
export LW_NOTIFY_FULL_EVERY=2
# the holder is one process (exec), so killing it frees the lock
(
    exec 9>/tmp/lw-at.lock
    flock 9
    exec sleep 300
) &
holder=$!
sleep 1
sms_put "$ADMIN" status
passes 2
[ -f /tmp/lw-notify/need_recv ] || lw_fail "the read of the list was not asked for while the lock was busy"
passes 10
jump 2000
passes 10
[ ! -e /tmp/lw-notify/list_bad ] || lw_fail "a busy lock was counted as a failed read"
lw_expect_eq "$(reports)" 0 "reports with a busy lock"
no_heal "clearing with a busy lock"
lw_expect_eq "$(stored)" 3 "messages with a busy lock"
kill "$holder"
wait "$holder" 2>/dev/null || :
unset LW_NOTIFY_FULL_EVERY

# --- (f) a good read at minute 20 starts the 30 minutes again
fresh
outage crash
passes 8
jump 1200
passes 4
rm -f "$T/at/RECV"
passes 4
[ ! -e /tmp/lw-notify/list_bad ] && [ ! -e /tmp/lw-notify/list_since ] || lw_fail "a good read did not clear the failure state"
echo 'EXIT 139' >"$T/at/RECV"
sms_put +38200000003 'second outage'
passes 8
jump 1200
passes 4
no_heal "clearing 20 minutes after the new failure"
lw_expect_eq "$(stored)" 4 "messages 20 minutes after the new failure"
jump 700
passes 4
lw_expect_eq "$(heals)" 1 "clearing 30 minutes after the new failure"

# --- (m) a restart starts the 30 minutes again (the state is in RAM)
fresh
outage crash
passes 8
jump 1500
reboot_sim 100
sms_put +38200000003 'after the restart'
passes 8
jump 1500
passes 4
no_heal "clearing 25 minutes after the restart"
jump 400
passes 4
lw_expect_eq "$(heals)" 1 "clearing 30 minutes after the restart"

# --- (g) a second outage within 6 hours is reported and not cleared; after 6 hours it is
fresh
outage crash
passes 8
jump 1900
passes 4
lw_expect_eq "$(heals)" 1 "first clearing"
sms_put "$ADMIN" 'second outage'
passes 8
lw_expect_eq "$(reports)" 2 "reports with the second outage"
jump 1900
passes 4
lw_expect_eq "$(heals)" 1 "second clearing within 6 hours"
lw_expect_eq "$(stored)" 1 "messages kept within 6 hours"
jump 10000
passes 4
lw_expect_eq "$(heals)" 1 "second clearing after 3 hours"
jump 12000
passes 4
lw_expect_eq "$(heals)" 2 "second clearing after 6 hours"
lw_expect_eq "$(stored)" 0 "messages after the second clearing"
lw_expect_eq "$(dumps)" 2 "dumps after two clearings"

# --- (h) the dump cannot be written: the store is cleared all the same, and the syslog says so
fresh
mv_fail -raw.txt
outage crash
passes 8
jump 1900
passes 4
lw_expect_eq "$(heals)" 1 "clearings when the dump fails"
lw_expect_eq "$(deletes)" 3 "delete calls when the dump fails"
lw_expect_eq "$(stored)" 0 "messages left when the dump fails"
lw_expect_eq "$(dumps)" 0 "dumps when the dump fails"
lw_expect_eq "$(find "$RAW" -name '*.tmp.*' 2>/dev/null | wc -l | tr -d ' ')" 0 "temp files of the failed dump"
lw_expect_grep "$T/syslog" 'the SMS store could not be saved and was cleared'
lw_expect_eq "$(last_text)" "$CLEARED" "text of the message when the dump fails"
mv_ok

# --- the raw read fails: the same
fresh
echo 'EXIT 139' >"$T/at/RAWRECV"
outage crash
passes 8
jump 1900
passes 4
lw_expect_eq "$(heals)" 1 "clearings when the raw read fails"
# no indices: "delete all" (0 to 49), then 50 to 99 one by one; the store held 60, 77 and 99
lw_expect_eq "$(deletes)" 51 "delete calls when the raw read fails"
lw_expect_eq "$(stored)" 0 "messages left when the raw read fails"
lw_expect_eq "$(dumps)" 0 "dumps when the raw read fails"
lw_expect_grep "$T/syslog" 'the SMS store could not be saved and was cleared'

# --- the deletion fails: logged, no message, the failure state stays, and the dump is not made again
# every pass (the 6 hours hold)
fresh
echo 'EXIT 1' >"$T/at/DELETE"
outage crash
passes 8
jump 1900
m=$(sent)
passes 8
lw_expect_eq "$(deletes)" 3 "delete calls when the deletion fails"
lw_expect_eq "$(dumps)" 1 "dumps when the deletion fails"
lw_expect_eq "$(stored)" 3 "messages when the deletion fails"
lw_expect_grep "$T/syslog" 'the SMS store could not be cleared (exit 1, 3 messages left), saved to'
lw_expect_eq "$(heals)" 1 "entries when the deletion fails"
lw_expect_eq "$(sent)" "$m" "messages when the deletion fails"

# --- not during a USSD walk (R135e): the gate of the function itself, with the walk's test faked
fresh
outage crash
passes 8
echo 0 >/tmp/lw-notify/list_since
jump 4000
# shellcheck disable=SC2016  # the program of the sub-shell
heal_now() {
    sh -c '. /usr/lib/lw/common.sh; . /usr/lib/lw/lang.sh; . /usr/lib/lw/notify.sh
        nt_config || :
        nt_lang_load
        NT_REMOTE=1
        rs_walking() { '"$1"'; }
        exec 8>"$LW_AT_LOCK"
        flock -n 8
        nt_sms_heal'
}
heal_now true
no_heal "during a walk"
heal_now false
lw_expect_eq "$(heals)" 1 "clearing without a walk"
echo ok

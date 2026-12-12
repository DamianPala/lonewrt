# R26g, D484: lw-notify starts lw-sms-clean in the background when AT+CPMS? reports 40 or more
# messages in ME, at most once per 10 minutes by uptime, never overlapping a cleaner it started,
# and never during a USSD walk of remote SIM control. All numbers and texts are made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc

notify_setup ''
# helpers.inc disables background cleaning for tests that accumulate 40+ fake commands; test the real default
unset LW_NOTIFY_CLEAN_AT
lw_net up down
A=/root/sms-archive
CLEAN_LOCK=/tmp/lw-notify/clean.lock

njson() { find "$1" -maxdepth 1 -name '*.json' 2>/dev/null | wc -l | tr -d ' '; }
# fill_store COUNT: replace the ME store with COUNT fake messages with distinct timestamps
fill_store() {
    rm -f "$T/modem/sms"/*.json
    _fi=0
    while [ "$_fi" -lt "$1" ]; do
        _fd=$((_fi % 28 + 1))
        _fm=$((9 + _fi / 28))
        sms_in "$_fi" +38200000000 \
            "$(printf '%02d/%02d/26 10:00:%02d' "$_fm" "$_fd" "$((_fi % 60))")" "msg $_fi"
        _fi=$((_fi + 1))
    done
}
wait_clean() {
    [ ! -e "$CLEAN_LOCK" ] || timeout 30 flock "$CLEAN_LOCK" true ||
        lw_fail "background cleaner did not finish within 30 s"
}
starts_n() { grep -c 'lw-notify: SMS store holds .* starting cleaning' "$T/syslog" || :; }

# initial empty scan so the seen file exists
passes 2

# --- at 39 messages: no start, count check still works as before
fill_store 39
: >"$T/syslog"
passes 2
wait_clean
lw_expect_eq "$(starts_n)" 0 "clean starts at 39 messages"
lw_expect_eq "$(njson "$T/modem/sms")" 39 "messages kept at 39"
[ ! -e "$A" ] || lw_fail "archive written at 39 messages"
lw_expect_eq "$(cat /tmp/lw-notify/count)" 39 "recorded count at 39"

# --- at 41 messages: real lw-sms-clean runs once in the background, store back to 20 with 1 archive
fill_store 41
: >"$T/syslog"
passes 2
# the count pass and the list read come first, so no unread message is cleaned
lw_expect_eq "$(starts_n)" 0 "clean starts before the list was read"
pass
wait_clean
lw_expect_eq "$(starts_n)" 1 "clean starts at 41 messages"
lw_expect_grep "$T/syslog" 'lw-notify: SMS store holds 41 messages, starting cleaning'
lw_expect_grep "$T/syslog" 'lw-sms-clean: deleted 21 of 41 messages (0 failed)'
lw_expect_eq "$(njson "$T/modem/sms")" 20 "messages after background cleaning"
lw_expect_eq "$(njson "$A")" 1 "archive dumps after first cleaning"
dump1=$(find "$A" -maxdepth 1 -name '*.json')
lw_expect_eq "$(jsonfilter -i "$dump1" -e '@.msg[*].index' | wc -l | tr -d ' ')" 41 \
    "messages in the first archive"
no_orphans

# --- second high count inside 10 minutes: no second start
fill_store 41
lw_uptime_add 300
: >"$T/syslog"
passes 3
wait_clean
lw_expect_eq "$(starts_n)" 0 "clean starts at +300 s"
lw_expect_eq "$(njson "$T/modem/sms")" 41 "messages untouched inside 10 min"
lw_expect_eq "$(njson "$A")" 1 "archive dumps inside 10 min"
lw_uptime_add 280
: >"$T/syslog"
passes 2
wait_clean
lw_expect_eq "$(starts_n)" 0 "clean starts at +580 s"
lw_expect_eq "$(njson "$T/modem/sms")" 41 "messages still untouched before 10 min"

# --- after 10 minutes: second start, even while the count did not change (and need_recv stays off)
lw_uptime_add 30
# distinct second for lw-sms-clean's YYYYMMDD-hhmmss archive name
sleep 1
: >"$T/syslog"
pass
[ ! -f /tmp/lw-notify/need_recv ] || lw_fail "need_recv set when count did not change"
wait_clean
lw_expect_eq "$(starts_n)" 1 "clean starts after 10 min"
lw_expect_grep "$T/syslog" 'lw-notify: SMS store holds 41 messages, starting cleaning'
lw_expect_grep "$T/syslog" 'lw-sms-clean: deleted 21 of 41 messages (0 failed)'
lw_expect_eq "$(njson "$T/modem/sms")" 20 "messages after second cleaning"
lw_expect_eq "$(njson "$A")" 2 "archive dumps after second cleaning"
no_orphans

# --- non-blocking start without AT lock, and no second start while a cleaner is still running
cat >"$T/slow-clean" <<'EOF'
#!/bin/sh
T=${LW_TEST:-/lwtest}
if flock -n "${LW_AT_LOCK:-/tmp/lw-at.lock}" true; then
    echo free >>"$T/clean-lock-state"
else
    echo held >>"$T/clean-lock-state"
fi
echo run >>"$T/clean-calls"
_i=0
while [ ! -e "$T/clean-go" ] && [ "$_i" -lt 30 ]; do
    sleep 1
    _i=$((_i + 1))
done
EOF
chmod +x "$T/slow-clean"

fill_store 41
lw_uptime_add 610
: >"$T/syslog"
rm -f "$T/clean-go" "$T/clean-calls" "$T/clean-lock-state"
t0=$(date +%s)
LW_NOTIFY_CLEAN_BIN="$T/slow-clean" pass
[ "$(elapsed_since "$t0")" -lt 5 ] || lw_fail "nt_inbox waited for the background cleaner"
# wait briefly for the background stand-in to record its start
_w=0
while [ ! -s "$T/clean-calls" ] && [ "$_w" -lt 10 ]; do
    sleep 1
    _w=$((_w + 1))
done
lw_expect_eq "$(wc -l <"$T/clean-calls" | tr -d ' ')" 1 "stand-in started once"
lw_expect_eq "$(cat "$T/clean-lock-state")" free "AT lock while cleaner runs"
lw_expect_eq "$(starts_n)" 1 "syslog start count for stand-in"

# even past 10 minutes, a still-running cleaner stops a second start
lw_uptime_add 700
LW_NOTIFY_CLEAN_BIN="$T/slow-clean" passes 3
lw_expect_eq "$(wc -l <"$T/clean-calls" | tr -d ' ')" 1 "no second start while cleaner runs"
lw_expect_eq "$(starts_n)" 1 "no second syslog entry while cleaner runs"
: >"$T/clean-go"
wait_clean

# NT_CLEAN_AT override via LW_NOTIFY_CLEAN_AT
lw_uptime_add 700
: >"$T/syslog"
LW_NOTIFY_CLEAN_AT=50 LW_NOTIFY_CLEAN_BIN="$T/slow-clean" passes 2
wait_clean
lw_expect_eq "$(wc -l <"$T/clean-calls" | tr -d ' ')" 1 "no start below LW_NOTIFY_CLEAN_AT"
lw_expect_eq "$(starts_n)" 0 "no syslog entry below LW_NOTIFY_CLEAN_AT"

# --- during a USSD walk of remote SIM control: no start
admins_set +48000000001
remote_on
cat >/usr/sbin/lw-ussd <<'EOF'
#!/bin/sh
T=${LW_TEST:-/lwtest}
W=/tmp/lw-notify/ussd/w
_i=0
while [ ! -e "$T/walk-go" ] && [ "$_i" -lt 30 ]; do
    sleep 1
    _i=$((_i + 1))
done
printf 'kind=ok\nmenu=0\n' >"$W/out"
echo ok >"$W/done"
EOF
chmod +x /usr/sbin/lw-ussd
rm -f "$T/walk-go"
# clear store first so the walk command starts cleanly without triggering cleaning yet
fill_store 0
passes 2
sms_cmd +48000000001 'ussd *100#' "$(smsc_ts -5)"
[ -e /tmp/lw-notify/ussd/walk ] || lw_fail "USSD walk did not start"

fill_store 41
lw_uptime_add 700
: >"$T/syslog"
rm -f "$T/clean-calls"
LW_NOTIFY_CLEAN_BIN="$T/slow-clean" passes 2
[ -e /tmp/lw-notify/ussd/walk ] || lw_fail "USSD walk ended before the check"
lw_expect_eq "$(starts_n)" 0 "clean starts during a USSD walk"
[ ! -e "$T/clean-calls" ] || lw_fail "cleaner started during a USSD walk"

# end the walk; once it is over, the next pass starts the cleaner
: >"$T/walk-go"
_w=0
while [ -e /tmp/lw-notify/ussd/walk ] && [ "$_w" -lt 20 ]; do
    pass
    [ ! -e /tmp/lw-notify/ussd/walk ] || sleep 1
    _w=$((_w + 1))
done
[ ! -e /tmp/lw-notify/ussd/walk ] || lw_fail "USSD walk did not finish"

: >"$T/syslog"
: >"$T/clean-go"
LW_NOTIFY_CLEAN_BIN="$T/slow-clean" passes 2
wait_clean
lw_expect_eq "$(starts_n)" 1 "clean starts after the USSD walk ended"
lw_expect_eq "$(wc -l <"$T/clean-calls" | tr -d ' ')" 1 "stand-in ran after the USSD walk ended"

# --- a hung cleaner is stopped after NT_CLEAN_EVERY s, so it cannot keep the trigger off
rm -f "$T/clean-go"
lw_uptime_add 700
: >"$T/syslog"
LW_NOTIFY_CLEAN_EVERY=2 LW_NOTIFY_CLEAN_BIN="$T/slow-clean" pass
lw_expect_eq "$(starts_n)" 1 "start of the cleaner that hangs"
timeout 15 flock "$CLEAN_LOCK" true || lw_fail "a hung cleaner still holds the trigger lock"
no_orphans
echo ok

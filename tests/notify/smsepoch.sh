# R46b, R132c, D483: the age of an SMS command has up to two readings of its time, the "epoch" of
# sms_tool (UTC seconds, U) and the digits of the stamp read in the router's zone (L, here UTC), and
# either one within the limit is enough; when neither is, the verdict is L's. An "epoch" that is not
# 9 to 11 digits is no reading, and without one only L counts, as before. The same for `reboot`, `data on`
# and `sms`. All numbers here are fake.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
export LW_SMSCTL_MAX=1000
notify_setup ''
ADMIN=+48000000001
RS=/etc/lw-notify/sms-remote
N='Home router'
admins_set "$ADMIN"
remote_on
lw_net up down
uci -q set lonewrt.notify.sms_reboot_max_day=500
uci -q commit lonewrt
passes 3
AGE10="$N: reboot not done, the SMS is older than 10 min or has no time. Send it again."

# ep SECONDS: the epoch of now, SECONDS later or earlier
ep() { echo $(($(cat "$T/wall") + $1)); }
# reboot_ok TS [EPOCH]: a REBOOT with that time (and epoch value) restarts the router once
reboot_ok() {
    _r=$(reboots_n)
    sms_cmd "$ADMIN" REBOOT "$1" "${2-}"
    lw_expect_eq "$(reboots_n)" $((_r + 1)) "restarts for a REBOOT stamped '$1' epoch '${2-}'"
}
# reboot_refused TS [EPOCH]: it restarts nothing and the reply is the age text
reboot_refused() {
    _r=$(reboots_n)
    _n=$(sms_out)
    sms_cmd "$ADMIN" REBOOT "$1" "${2-}"
    lw_expect_eq "$(reboots_n)" "$_r" "restarts for a REBOOT stamped '$1' epoch '${2-}'"
    lw_expect_eq "$(sms_body $((_n + 1)))" "$AGE10" "reason for a REBOOT stamped '$1' epoch '${2-}'"
}

# --- the epoch is right, the digits are an hour behind (a centre with no daylight-saving time, the
# router's zone with it): fresh
reboot_ok "$(smsc_ts -3600)" "$(ep -5)"
reboot_ok "$(smsc_ts -3600)" "$(ep -590)"
reboot_ok "$(smsc_ts -3600)" "$(ep 300)"
# --- the digits are right, the epoch is an hour off (a zero zone octet), either way: fresh
reboot_ok "$(smsc_ts -5)" "$(ep -3605)"
reboot_ok "$(smsc_ts -5)" "$(ep 3595)"
# --- both older than the limit, or one old and one in the future: the verdict is L's
reboot_refused "$(smsc_ts -3600)" "$(ep -3600)"
reboot_refused "$(smsc_ts -660)" "$(ep -660)"
reboot_refused "$(smsc_ts -3600)" "$(ep 3600)"
# no epoch: today's results
reboot_ok "$(smsc_ts -5)"
reboot_refused "$(smsc_ts -3600)"
reboot_refused ''
reboot_refused 'soon'
# an unreadable stamp with a fresh epoch is fresh by the epoch
reboot_ok '' "$(ep -5)"
reboot_ok 'soon' "$(ep -5)"
reboot_refused '' "$(ep -3600)"

# --- an epoch that is no number of 9 to 11 digits is absent: a stale stamp stays stale, nothing runs
E=$(ep -5)
rm -f /tmp/lw-epoch-ran
for bad in "\"abc\"" "\"$E$E$E\"" "$((E * 10))00" "\"${E}00\"" "\"12345678\"" "\"-$E\"" "-$E" 1e9 \
    "\"$E x\"" "\" $E\"" "\"+$E\"" "\"0$E\"" "\"$E\\\\\"" "\"1\\\"; touch /tmp/lw-epoch-ran; \\\"\"" \
    '""' null true '[]' '{}' "\"$E.5\""; do
    reboot_refused "$(smsc_ts -3600)" "$bad"
done
[ ! -e /tmp/lw-epoch-ran ] || lw_fail 'a command in the epoch field ran'
# the same value as a good string of digits is a reading (the field's JSON type does not matter)
reboot_ok "$(smsc_ts -3600)" "\"$E\""
# a bad epoch does not hurt a fresh stamp
reboot_ok "$(smsc_ts -5)" '"abc"'
reboot_ok "$(smsc_ts -5)" "\"$E$E$E\""

# --- without NTP: today's rules for each reading (age only, the future is not judged, an unreadable
# stamp is not judged)
ntp_off
reboot_refused "$(smsc_ts -3600)" "$(ep -3600)"
reboot_ok "$(smsc_ts -3600)" "$(ep -5)"
reboot_ok "$(smsc_ts -5)" "$(ep -3600)"
reboot_ok "$(smsc_ts -3600)" "$(ep 3600)"
reboot_ok "$(smsc_ts 3600)" "$(ep -3600)"
reboot_ok '' "$(ep -3600)"
reboot_refused "$(smsc_ts -3600)" '"abc"'
ntp_on

# --- the limit comes from the profile for both readings
uci -q set lonewrt.notify.sms_reboot_max_age=3
uci -q commit lonewrt
reboot_ok "$(smsc_ts -3600)" "$(ep -120)"
_n=$(sms_out)
sms_cmd "$ADMIN" REBOOT "$(smsc_ts -3600)" "$(ep -300)"
lw_expect_eq "$(sms_body $((_n + 1)))" "${AGE10/10 min/3 min}" 'reason with a limit of 3 min'
uci -q delete lonewrt.notify.sms_reboot_max_age
uci -q commit lonewrt

# --- data on follows the same rule (R148d, R132c)
sms_cmd "$ADMIN" 'data off' "$(smsc_ts -5)"
[ -f /etc/lw-data/off ] || lw_fail 'data off did not run'
: >"$T/syslog"
rm -f "$RS"
sms_cmd "$ADMIN" 'data on' "$(smsc_ts -3600)" "$(ep -3600)"
[ -f /etc/lw-data/off ] || lw_fail 'data on with both readings stale ran'
lw_expect_grep "$T/syslog" 'lw-sms: remote: data from \.\.\.001: off, not done, age$'
rm -f "$RS"
sms_cmd "$ADMIN" 'data on' "$(smsc_ts -3600)" '"abc"'
[ -f /etc/lw-data/off ] || lw_fail 'data on with a bad epoch and a stale stamp ran'
rm -f "$RS"
sms_cmd "$ADMIN" 'data on' "$(smsc_ts -3600)" "$(ep -5)"
[ ! -e /etc/lw-data/off ] || lw_fail 'data on with a fresh epoch did not run'
sms_cmd "$ADMIN" 'data off' "$(smsc_ts -5)"
[ -f /etc/lw-data/off ] || lw_fail 'data off did not run (2)'
rm -f "$RS"
sms_cmd "$ADMIN" 'data on' "$(smsc_ts -5)" "$(ep -3605)"
[ ! -e /etc/lw-data/off ] || lw_fail 'data on with fresh digits and a stale epoch did not run'

# --- sms: the refusal says age or wrong time by the digits (L), as before
rm -f "$RS"
_n=$(sms_out)
sms_cmd "$ADMIN" 'sms 4040 hi' "$(smsc_ts 3600)" "$(ep -3600)"
lw_expect_eq "$(sms_body $((_n + 1)))" "$N: sms not done, the SMS has a wrong time. Send it again." 'L in the future, U old'
sms_cmd "$ADMIN" 'sms 4040 hi' "$(smsc_ts -3600)" "$(ep 3600)"
lw_expect_eq "$(sms_body $((_n + 2)))" "$N: sms not done, the SMS is older than 10 min or has no time. Send it again." 'L old, U in the future'
_n=$(sms_out)
sms_cmd "$ADMIN" 'sms 4040 hi' "$(smsc_ts -3600)" "$(ep -5)"
lw_expect_eq "$(sms_out)" $((_n + 2)) 'SMS and reply of an sms with a fresh epoch'
lw_expect_eq "$(sms_to $((_n + 1)))" 4040 'number of that sms'
echo ok

# R131h, R131i, R127b: a backup network the owner chose with 4G working (manual use). The chat gets one
# message per start of manual use and one when the network stopped working while 4G worked, nothing on `Back
# to 4G` or a removal, and the first automatic join of a failure that manual use ended still sends R127's
# message once; `/status` and the SMS `status` carry `Chosen in LuCI.` with `4G works too.` or `4G down since
# <time>.`, the SMS in 160 characters of ASCII at its worst; `Internet back` of a failure that began and
# ended during manual use is sent and carries the total up to the failure's end; network names are literal.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
export LW_SMSCTL_MAX=1000
notify_setup 7.50
ADMIN=+48000000001
admins_set "$ADMIN"
lw_uptime_set 1140
lw_net up down
sig_line -86dBm 4.6dB
wifi_set 2 1
passes 2

hex_of() { printf '%s' "$1" | hexdump -v -e '/1 "%02x"'; }
STOPPED=/tmp/lw-link.stopped
# man_on NAME [DOWN]: the repair's status with the network in manual use; with DOWN the cellular is offline
man_on() {
    if [ -n "${2:-}" ]; then
        printf 'time=%s\nresult=offline\nnetwork=LTE\nradio=unknown\nfirst_offline=%s\n' "$(cat "$T/wall")" "$2"
    else
        printf 'time=%s\nresult=online\nnetwork=LTE\nradio=unknown\n' "$(cat "$T/wall")"
    fi >/tmp/lw-link.status
    printf 'backup=%s\nbackup_since=%s\nbackup_manual=1\ndown_since=%s\ndown_ntp=1\n' "$(hex_of "$1")" \
        "${MAN_SINCE:-$(cat "$T/wall")}" "${2:-}" >>/tmp/lw-link.status
}
man_off() { printf 'time=%s\nresult=online\nnetwork=LTE\nradio=unknown\n' "$(cat "$T/wall")" >/tmp/lw-link.status; }
rec_state() {
    printf 'cycles=%s\nreboots=%s\nclass=hang\npassive=0\nuptime=900\n' "$1" "$2" >/etc/wwan-recover.state
}
count() { grep -l "$1" "$G"/sent/*.text 2>/dev/null | wc -l | tr -d ' '; }
stopped_mark() { printf 'ssid=%s\nat=%s\nup=%s\n' "$(hex_of "$1")" "$(cat "$T/wall")" "$2" >"$STOPPED"; }
status() {
    tg_push "$TG_CHAT" /status
    pass
    last_text
}
sms_status() {
    sms_cmd "$ADMIN" STATUS
    _t=$(sms_body "$(sms_out)")
    [ "${#_t}" -le 160 ] || lw_fail "longer than 160 (${#_t}): $_t"
    [ -z "$(printf '%s' "$_t" | tr -d '\040-\176')" ] || lw_fail "not ASCII: $_t"
    printf '%s' "$_t"
}

# --- one message per start of manual use
wall_set '2026-11-07 10:00'
man_on 'Cafe Wi-Fi'
pass
lw_expect_eq "$(sent)" 1 "one message at the start"
lw_expect_eq "$(last_text)" "🟠 Internet via backup Wi-Fi
Network: Cafe Wi-Fi
Chosen in LuCI. The router stays on it until Back to 4G is clicked, the router restarts or this network stops working." "the start message"
passes 5
lw_expect_eq "$(sent)" 1 "none while it stays"
# the same network, joined again by a later click: a new start, a new message
man_off
passes 2
wall_set '2026-11-07 10:20'
man_on 'Cafe Wi-Fi'
passes 2
lw_expect_eq "$(sent)" 2 "a second start of manual use"
# a restart: RAM goes, the mark goes, a start at the same second would still be a start
lw_reboot_sim 90
ntp_on
wall_set '2026-11-07 11:00'
passes 2
n=$(sent)
man_on 'Cafe Wi-Fi'
passes 2
lw_expect_eq "$(sent)" $((n + 1)) "a start after a restart"
# nothing about the automatic message while manual
lw_expect_eq "$(count 'The router returns to 4G by itself')" 0 "no automatic message in manual use"

# --- back to 4G and a removal say nothing: no marker, the status just has no backup network
n=$(sent)
man_off
passes 3
lw_expect_eq "$(sent)" "$n" "Back to 4G: no message"
rm -f "$STOPPED"

# --- the network stopped working while 4G worked: one message
wall_set '2026-11-07 12:00'
man_on 'Cafe Wi-Fi'
passes 2
n=$(sent)
man_off
stopped_mark 'Cafe Wi-Fi' 7000
passes 2
lw_expect_eq "$(sent)" $((n + 1)) "the stopped-working message"
lw_expect_eq "$(last_text)" "🟠 Backup Wi-Fi Cafe Wi-Fi stopped working. The router is back on 4G." "its text"
passes 4
lw_expect_eq "$(sent)" $((n + 1)) "once"
# the next stop, another time, is another message; the name is literal text
stopped_mark '<b>Home & "Away"</b>' 7300
passes 2
lw_expect_eq "$(sent)" $((n + 2)) "a second stop"
lw_expect_eq "$(plain_of "$(last_text)")" '🟠 Backup Wi-Fi <b>Home & "Away"</b> stopped working. The router is back on 4G.' "hostile name"
expect_all_html
# a hostile marker is no message
printf 'ssid=zz\nat=1\nup=7400\n' >"$STOPPED"
passes 2
lw_expect_eq "$(sent)" $((n + 2)) "a marker with a bad name"
rm -f "$STOPPED"
# the start message with a hostile name
wall_set '2026-11-07 12:30'
man_on '<b>Home & "Away"</b>'
passes 2
lw_expect_eq "$(plain_of "$(last_text)")" '🟠 Internet via backup Wi-Fi
Network: <b>Home & "Away"</b>
Chosen in LuCI. The router stays on it until Back to 4G is clicked, the router restarts or this network stops working.' "hostile name in the start"
expect_all_html
man_off
passes 2

# --- /status and the SMS (R131i)
wall_set '2026-11-07 14:20'
start=$(cat "$T/wall")
rec_state 1 0
man_on 'Cafe Wi-Fi'
s=$(status)
lw_expect_eq "$(printf '%s\n' "$s" | sed -n 1,2p)" "🟠 <b>Internet works (backup Wi-Fi Cafe Wi-Fi)</b>
Chosen in LuCI. 4G works too." "/status with 4G working"
lw_expect_eq "$(printf '%s\n' "$s" | grep -c '<b>')" 1 "one bold line"
case $s in *'returns to 4G by itself'*) lw_fail "the automatic line in manual use: $s" ;; esac
case $(sms_status) in
    'Home router: internet OK (backup Wi-Fi). Chosen in LuCI. 4G works too, signal '*) ;;
    *) lw_fail "SMS, 4G works: $(sms_status)" ;;
esac
# 4G down: the time since
wall_set '2026-11-07 14:52'
man_on 'Cafe Wi-Fi' "$start"
rec_state 7 2
s=$(status)
lw_expect_eq "$(printf '%s\n' "$s" | sed -n 1,2p)" "🟠 <b>Internet works (backup Wi-Fi Cafe Wi-Fi)</b>
Chosen in LuCI. 4G down since today 14:20." "/status with 4G down"
case $(sms_status) in
    'Home router: internet OK (backup Wi-Fi). Chosen in LuCI. 4G down since 14:20. '*) ;;
    *) lw_fail "SMS with 4G down: $(sms_status)" ;;
esac
# the worst case of the SMS: the longest router name (20 characters, R46a), a month of failure, class account
unset LW_SMSCTL_MAX
uci -q set lonewrt.notify.router_name='Abcdefghij-Klmnopqr1'
uci -q commit lonewrt
printf 'cycles=9000\nreboots=2\nclass=account\npassive=1\nuptime=900\n' >/etc/wwan-recover.state
man_on 'Cafe Wi-Fi'
r=$(sms_status)
case $r in 'Abcdefghij-Klmnopqr1: internet OK (backup Wi-Fi). Chosen in LuCI. 4G works too, signal '*) ;; *) lw_fail "worst case, 4G works: $r" ;; esac
man_on 'Cafe Wi-Fi' "$start"
r=$(sms_status)
case $r in 'Abcdefghij-Klmnopqr1: internet OK (backup Wi-Fi). Chosen in LuCI. 4G down since '*) ;; *) lw_fail "worst case, 4G down: $r" ;; esac
uci -q delete lonewrt.notify.router_name
uci -q commit lonewrt

# --- a failure that begins and ends during manual use: Internet back is sent, with the total to its end
wall_set '2026-11-08 09:00'
rm -f /etc/lw-link.outage
start=$(cat "$T/wall")
rec_state 2 0
MAN_SINCE=$start
man_on 'Cafe Wi-Fi'
passes 2
wall_set '2026-11-08 09:10'
man_on 'Cafe Wi-Fi' "$start"
rec_open "$start"
passes 2
n=$(sent)
wall_set '2026-11-08 09:30'
man_on 'Cafe Wi-Fi'
{
    printf 'state=closed\nstart=%s\nntp=1\nid=%s\nrestarts=0\ndur=1800\nstart_approx=0\ndur_approx=0\n' "$start" "$start"
    printf 'backup_carry=1800\nbackup_approx=0\n'
} >/etc/lw-link.outage
rm -f /etc/wwan-recover.state
passes 2
lw_expect_eq "$(sent)" $((n + 1)) "one message when the failure ends"
lw_expect_eq "$(last_text)" "🟢 Internet back after 30 min
Down since today 09:00, fixed without a restart.
Backup Wi-Fi carried the internet for 30 min." "Internet back while staying on backup"
lw_expect_eq "$(count 'Internet via backup Wi-Fi.*4G down since')" 0 "no R127 message for a manual network"

MAN_SINCE=
# --- manual use that ended in a failure: the first automatic join sends R127's message once
wall_set '2026-11-09 08:00'
start=$(cat "$T/wall")
rm -f /etc/lw-link.outage /etc/lw-notify/outage-sent
rec_state 2 0
rec_open "$start"
man_on 'Cafe Wi-Fi' "$start"
passes 2
[ ! -e /etc/lw-notify/outage-sent ] || ! grep -q '^backup=' /etc/lw-notify/outage-sent ||
    lw_fail "manual use wrote the backup mark of the failure"
n=$(count 'Internet via backup Wi-Fi')
# the manual text is several lines, so a marker of its own line is what a grep can count
manual_texts=$(count 'Chosen in LuCI. The router stays')
# the network stopped working in the failure, the repair joined another one automatically
printf 'time=%s\nresult=offline\nnetwork=LTE\nradio=unknown\n' "$(cat "$T/wall")" >/tmp/lw-link.status
printf 'backup=%s\nbackup_since=%s\ndown_since=%s\ndown_ntp=1\n' "$(hex_of 'Other net')" "$(cat "$T/wall")" "$start" \
    >>/tmp/lw-link.status
passes 4
lw_expect_eq "$(count 'Network: Other net')" 1 "R127's message, once"
passes 4
lw_expect_eq "$(count 'Network: Other net')" 1 "and not again"
lw_expect_eq "$(($(count 'Chosen in LuCI. The router stays') - manual_texts))" 0 "(the automatic text is not the manual one)"
echo ok

# R127c, R127d, R129: while a backup network is in use `/status` opens with `Internet works (backup
# Wi-Fi <network>)` and the line `4G down since <time>. The router returns to 4G by itself.` and then goes
# on as R39c says; the SMS `status` reply opens `<router>: internet OK (backup Wi-Fi). 4G down since
# <time>.` with no name and no line about the backup state and goes on as R46a says; the bot's
# /speedtest refuses with `The speed test measures 4G, and 4G is down now.`. The network's name is
# literal text in the chat. Cellular answers nothing here: the pings through it fail.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
export LW_SMSCTL_MAX=1000
notify_setup 7.50
ADMIN=+48000000001
admins_set "$ADMIN"
lw_uptime_set 1140
lw_net down down
sig_line -86dBm 4.6dB
wifi_set 2 1
passes 2

hex_of() { printf '%s' "$1" | hexdump -v -e '/1 "%02x"'; }
# bk_on NAME DOWN NTP [NETWORK RADIO]: the repair's status with a backup network in use
bk_on() {
    printf 'time=%s\nresult=offline\nnetwork=%s\nradio=%s\n' "$(cat "$T/wall")" "${4:-LTE}" "${5:-unknown}" \
        >/tmp/lw-link.status
    printf 'backup=%s\nbackup_since=%s\ndown_since=%s\ndown_ntp=%s\n' "$(hex_of "$1")" \
        "$(cat "$T/wall")" "$2" "$3" >>/tmp/lw-link.status
}
bk_off() { printf 'time=%s\nresult=offline\nnetwork=LTE\nradio=unknown\n' "$(cat "$T/wall")" >/tmp/lw-link.status; }
rec_state() {
    printf 'cycles=%s\nreboots=%s\nclass=%s\npassive=%s\nuptime=900\n' "$1" "$2" "${3:-hang}" "${4:-0}" \
        >/etc/wwan-recover.state
}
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

wall_set '2026-11-07 14:20'
start=$(cat "$T/wall")
rec_state 1 0
pass
wall_set '2026-11-07 14:25'
rec_state 2 0
rec_open "$start"
pass
wall_set '2026-11-07 14:52'
rec_state 7 2
bk_on 'Cafe Wi-Fi' "$start" 1

# --- /status
s=$(status)
lw_expect_eq "$(printf '%s\n' "$s" | sed -n 1,2p)" "🟠 <b>Internet works (backup Wi-Fi Cafe Wi-Fi)</b>
4G down since today 14:20. The router returns to 4G by itself." "the backup verdict"
lw_expect_eq "$(printf '%s\n' "$s" | sed -n 3p)" "✅ Nothing to do" "the action line follows"
case $s in *'📶 Signal: '*'📱 Wi-Fi: 3 devices connected'*'⏱ Up '*'🔧 Last outage: since '*'Tech: '*) ;; *) lw_fail "the rest of /status: $s" ;; esac
lw_expect_eq "$(printf '%s\n' "$s" | grep -c '<b>')" 1 "one bold line"
# without a clock at the start of the failure the time carries ~ (R40b)
bk_on 'Cafe Wi-Fi' "$start" 0
case $(status | sed -n 2p) in '4G down since ~'*'. The router returns to 4G by itself.') ;; *) lw_fail "~ in /status: $(status | sed -n 2p)" ;; esac
# the name is literal text
bk_on '<b>Home & "Away"</b>' "$start" 1
s=$(status)
lw_expect_eq "$(plain_of "$(printf '%s\n' "$s" | sed -n 1p)")" '🟠 Internet works (backup Wi-Fi <b>Home & "Away"</b>)' "hostile name in the verdict"
case $s in *'<b>Home'*) lw_fail "the name was taken as markup: $s" ;; esac
expect_all_html
# not in use: the plain verdicts again
bk_off
lw_net up down
lw_expect_eq "$(status | sed -n 1p)" "🟢 <b>Internet works</b>" "the verdict after the backup network is left"
lw_net down down
lw_expect_eq "$(status | sed -n 1p)" "🔴 <b>Internet does not work</b>" "no backup network, no internet"

# --- the SMS reply
bk_on 'Café Wi-Fi' "$start" 1
lw_expect_eq "$(sms_status)" "Home router: internet OK (backup Wi-Fi). 4G down since 14:20. Self-repair step 3 of 6, cause: modem not responding. Signal fair." \
    "the SMS reply"
case $(sms_status) in *Caf* | *'2G backup'*) lw_fail "the name or a backup line in the SMS: $(sms_status)" ;; esac
# no clock: the length of the failure instead of a start
ntp_off
case $(sms_status) in 'Home router: internet OK (backup Wi-Fi). 4G down for '*) ;; *) lw_fail "SMS without a clock: $(sms_status)" ;; esac
ntp_on
# the repair gave up: the same opening, then the step text as R46a says
rec_state 7 6 hang 1
case $(sms_status) in
    'Home router: internet OK (backup Wi-Fi). 4G down since 14:20. Self-repair used up 6 restarts, cause: modem not responding.'*) ;;
    *) lw_fail "SMS at the limit: $(sms_status)" ;;
esac
# the repair has not counted a failure yet (a click's join): the router says it is checking
rm -f /etc/wwan-recover.state
bk_on 'Cafe Wi-Fi' "$(cat "$T/wall")" 1
case $(sms_status) in 'Home router: internet OK (backup Wi-Fi). 4G down since '*) ;; *) lw_fail "SMS with no failure state: $(sms_status)" ;; esac
# not in use: R46a as before
bk_off
rec_state 7 2 hang
case $(sms_status) in 'Home router: internet DOWN since '*) ;; *) lw_fail "SMS without a backup network: $(sms_status)" ;; esac

# --- the bot's /speedtest over the backup network (R129, D425): no refusal, the network in the result,
# no byte count of the cellular device, whatever the failure and the radio say
bk_on 'Cafe Wi-Fi' "$start" 1
rec_state 7 2 hang
: >/tmp/lw-edge
st_json 31.4 12.2 28 5
echo 1000 >"$T/wwan0/rx"
echo 500 >"$T/wwan0/tx"
calls=$(st_calls)
st_run
lw_expect_eq "$(st_calls)" $((calls + 1)) "the tool ran while a backup network is in use"
case $(last_text) in *'The speed test measures'*) lw_fail "a refusal: $(last_text)" ;; esac
r=$(last_text)
lw_expect_eq "$(printf '%s\n' "$r" | sed -n 1p)" "🚀 <b>Speed test: OK</b>" "the verdict"
lw_expect_eq "$(printf '%s\n' "$r" | grep -c '^Through backup Wi-Fi Cafe Wi-Fi$')" 1 "the network in the result"
case $r in *'used'*) lw_fail "a byte count of wwan0 over the backup network: $r" ;; esac
lw_expect_eq "$(printf '%s\n' "$r" | grep -A1 '^Through' | tail -n 1 | cut -c1-7)" Server: "the server line follows"
# the name is literal text
bk_on '<b>Home & "Away"</b>' "$start" 1
st_run
r=$(last_text)
lw_expect_eq "$(plain_of "$(printf '%s\n' "$r" | grep '^Through')")" 'Through backup Wi-Fi <b>Home & "Away"</b>' "hostile name"
expect_all_html
# the network is left in the middle of a test: the result is the plain one, with its bytes
bk_off
lw_net up down
rm -f /etc/wwan-recover.state /tmp/lw-edge
echo 1000 >"$T/wwan0/rx"
st_run
case $(last_text) in *'Through backup'*) lw_fail "through a network that was left: $(last_text)" ;; esac
# R148f: backup status carries the deliberate off state instead of outage age.
mkdir -p /etc/lw-data
echo off >/etc/lw-data/off
bk_on 'Saved Wi-Fi' "$start" 1
case $(status) in *'4G off by SMS.'*) ;; *) lw_fail 'R148f Telegram status' ;; esac
case $(sms_status) in *'4G off by SMS.'*) ;; *) lw_fail 'R148f SMS status' ;; esac
rm -f /etc/lw-data/off
echo ok

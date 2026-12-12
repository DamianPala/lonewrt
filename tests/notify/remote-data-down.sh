# R148g, D485: data off checks wwan with netifd, retries ifdown while up or unreadable, and
# neither data off nor status claims data is off while wwan stays up. All numbers and texts are fake.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
export LW_SMSCTL_MAX=1000 LW_DATA_DOWN=2
notify_setup 7.50
admins_set +48000000001
remote_on
lw_net up down
passes 3

mkdir -p "$T/ussd"
: >"$T/ussd/ifmodel"
wwan_up() { echo '{"up": true, "pending": false, "autostart": true}' >"$T/ifstatus/wwan.json"; }
wwan_pending() { echo '{"up": false, "pending": true, "autostart": true}' >"$T/ifstatus/wwan.json"; }
wwan_down() { echo '{"up": false, "pending": false, "autostart": false}' >"$T/ifstatus/wwan.json"; }
ifdowns() { grep -c '^ifdown wwan$' "$T/events" || :; }
ifups() { grep -c '^ifup wwan$' "$T/events" || :; }

STILL_UP='Home router: data off is set, but the link is still up. Send data off again, or reboot to stop it.'
NORMAL_OFF='Home router: data off. SMS, forward, sms and ussd still work. Send data on to turn internet back on.'

# (a) ifdown ineffective on the first data off, then working on the second
wwan_up
: >"$T/ussd/ifdown-stuck"
t0=$(date +%s)
sms_cmd +48000000001 'data off'
[ "$(elapsed_since "$t0")" -ge 2 ] || lw_fail "R148g: first data off did not wait while stuck"
[ -f /etc/lw-data/off ] || lw_fail 'R148g: hold did not persist while stuck'
[ -f /var/run/lw-data-off ] || lw_fail 'R148g: RAM hold missing while stuck'
lw_expect_eq "$(sms_body "$(sms_out)")" "$STILL_UP" 'stuck data off reply'
[ "$(ifdowns)" -ge 2 ] || lw_fail "R148g: expected repeated ifdown while stuck, got $(ifdowns)"

# (c) status in the stuck state (up and pending, and with backup Wi-Fi active)
sms_cmd +48000000001 'status'
case $(sms_body "$(sms_out)") in
    'Home router: data off is set, but the link is still up.'*) ;;
    *) lw_fail "R148g: status while stuck: $(sms_body "$(sms_out)")" ;;
esac
# a setup pending under the hold stops at the QMI gate (R148b): status keeps today's text
wwan_pending
sms_cmd +48000000001 'status'
case $(sms_body "$(sms_out)") in
    'Home router: data off by SMS, send data on to turn internet back on.'*) ;;
    *) lw_fail "R148g: status while pending: $(sms_body "$(sms_out)")" ;;
esac
wwan_up
printf 'time=%s\nresult=offline\nnetwork=LTE\nradio=unknown\nbackup=5361766564\nbackup_since=%s\ndown_since=%s\ndown_ntp=1\n' \
    "$(cat "$T/wall")" "$(cat "$T/wall")" "$(cat "$T/wall")" >/tmp/lw-link.status
sms_cmd +48000000001 'status'
case $(sms_body "$(sms_out)") in
    'Home router: internet OK (backup Wi-Fi). data off is set, but the link is still up.'*) ;;
    *) lw_fail "R148g: backup status while stuck: $(sms_body "$(sms_out)")" ;;
esac
rm -f /tmp/lw-link.status

# Second data off while hold is already set: ifdown now works and brings wwan down
wwan_up
rm -f "$T/ussd/ifdown-stuck"
n0=$(ifdowns)
sms_cmd +48000000001 'data off'
lw_expect_eq "$(($(ifdowns) - n0))" 1 'second data off ran ifdown once'
lw_expect_eq "$(sms_body "$(sms_out)")" "$NORMAL_OFF" 'second data off normal reply'
[ -f /etc/lw-data/off ] || lw_fail 'R148g: hold lost after second data off'

# (c) status in the normal state (hold set, wwan down)
sms_cmd +48000000001 'status'
case $(sms_body "$(sms_out)") in
    'Home router: data off by SMS, send data on to turn internet back on.'*) ;;
    *) lw_fail "R148g: status while down: $(sms_body "$(sms_out)")" ;;
esac

# (b) link already down: no extra ifdown beyond today's
n0=$(ifdowns)
sms_cmd +48000000001 'data off'
lw_expect_eq "$(ifdowns)" "$n0" 'repeat data off with link already down ran extra ifdown'
lw_expect_eq "$(sms_body "$(sms_out)")" "$NORMAL_OFF" 'repeat data off while down reply'

rm -f /etc/lw-data/off /var/run/lw-data-off
wwan_down
n0=$(ifdowns)
sms_cmd +48000000001 'data off'
lw_expect_eq "$(($(ifdowns) - n0))" 1 'first data off with link already down ran more than one ifdown'
lw_expect_eq "$(sms_body "$(sms_out)")" "$NORMAL_OFF" 'first data off while down reply'

# (d) ifstatus failing (unknown): data off replies still up, status keeps today's text
: >"$T/ifstatus/wwan.unreadable"
sms_cmd +48000000001 'data off'
lw_expect_eq "$(sms_body "$(sms_out)")" "$STILL_UP" 'data off with unreadable ifstatus'
[ -f /etc/lw-data/off ] || lw_fail 'R148g: hold lost with unreadable ifstatus'
sms_cmd +48000000001 'status'
case $(sms_body "$(sms_out)") in
    'Home router: data off by SMS, send data on to turn internet back on.'*) ;;
    *) lw_fail "R148g: status with unreadable ifstatus: $(sms_body "$(sms_out)")" ;;
esac
rm -f "$T/ifstatus/wwan.unreadable"

# R148g + R148: flash write failure with stuck link keeps the restart note
rm -f /etc/lw-data/off /var/run/lw-data-off
mkdir -p /etc/lw-data/off
wwan_up
: >"$T/ussd/ifdown-stuck"
sms_cmd +48000000001 'data off'
[ -f /var/run/lw-data-off ] || lw_fail 'R148g: no RAM hold on failed write while stuck'
lw_expect_eq "$(sms_body "$(sms_out)")" \
    "$STILL_UP Data comes back at the next restart." 'stuck + flash write failure reply'
rmdir /etc/lw-data/off
rm -f "$T/ussd/ifdown-stuck"

# (e) no ifup is ever called in this path
lw_expect_eq "$(ifups)" 0 'no ifup is ever called'
echo ok

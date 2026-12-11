# R148 to R148e: all numbers and messages are fake.
. /fw/tests/lib.sh
. /fw/tests/notify/helpers.inc
export LW_SMSCTL_MAX=1000
notify_setup 7.50
admins_set +48000000001
remote_on
lw_net up down
passes 3
sms_cmd +48000000001 'DaTa OFF' "$(smsc_ts -3600)"
[ -f /etc/lw-data/off ] || lw_fail 'R148: data off did not persist'
lw_expect_grep "$T/events" '^ifdown wwan$'
lw_expect_eq "$(sms_body "$(sms_out)")" 'Home router: data off. SMS, forward, sms and ussd still work. Send data on to turn internet back on.' 'off reply'
lw_expect_grep "$T/syslog" 'lw-sms: remote: data from \.\.\.001: off$'
# A fresh process with RAM gone still sees the flash flag.
rm -f /var/run/lw-data-off
sh -c '. /usr/lib/lw/common.sh; lw_data_off' || lw_fail 'R148 restart lost hold'
sms_cmd +48000000001 'status'
case $(sms_body "$(sms_out)") in 'Home router: data off by SMS, send data on to turn internet back on.'*) ;; *) lw_fail 'R148c status' ;; esac
sms_cmd +48000000001 'data on' "$(smsc_ts -3600)"
[ -f /etc/lw-data/off ] || lw_fail 'R148d stale on ran'
lw_expect_grep "$T/syslog" 'lw-sms: remote: data from \.\.\.001: off, not done, age$'
printf 'cycles=17\nreboots=2\n' >/etc/wwan-recover.state
sms_cmd +48000000001 'data on'
[ ! -e /etc/lw-data/off ] || lw_fail 'on kept flag'
[ ! -e /etc/wwan-recover.state ] || lw_fail 'on kept old failure'
lw_expect_grep "$T/events" '^ifup wwan$'
[ -f /var/run/lw-ussd/hold ] || lw_fail 'no 2 minute tail'
# R148a: on while on changes nothing and gets the same reply
n_ifup=$(grep -c '^ifup wwan$' "$T/events")
sms_cmd +48000000001 'data on'
lw_expect_eq "$(sms_body "$(sms_out)")" 'Home router: data on, internet in about 2 min.' 'on reply'
lw_expect_eq "$(grep -c '^ifup wwan$' "$T/events")" "$n_ifup" 'on while on ran ifup'
# R132: malformed commands are usage; key at 0 leaves data commands inert.
sms_cmd +48000000001 'data'
lw_expect_eq "$(sms_body "$(sms_out)")" 'Home router: use data off or data on.' usage
remote_off
sms_cmd +48000000001 'data off'
[ ! -e /etc/lw-data/off ] || lw_fail 'R132a data ran with key off'
remote_on
# R148: a failed flash write still takes wwan down, held for this boot only.
mkdir -p /etc/lw-data/off
sms_cmd +48000000001 'data off'
[ -f /var/run/lw-data-off ] || lw_fail 'no RAM hold on failed write'
case $(sms_body "$(sms_out)") in *'Data comes back at the next restart.') ;; *) lw_fail 'no write-failure ending' ;; esac
rmdir /etc/lw-data/off
sms_cmd +48000000001 'data on'
# R132c/R148d: a future on and one waiting at service start leave data off.
sms_cmd +48000000001 'data off'
sms_cmd +48000000001 'data on' "$(smsc_ts 3600)"
[ -f /etc/lw-data/off ] || lw_fail 'future on ran'
sms_put +48000000001 'data on' "$(smsc_ts -5)"
reboot_sim 90
ntp_on
passes 3
[ -f /etc/lw-data/off ] || lw_fail 'waiting on ran after restart'
case $(sms_body "$(sms_out)") in *'already waiting when the router started. Send it again.') ;; *) lw_fail 'start refusal missing' ;; esac
sms_cmd +48000000001 'data on' "$(smsc_ts -5)"
: >/etc/lw-notify/sms-remote
i=0
while [ "$i" -lt 30 ]; do echo "$(cat "$T/wall") o" >>/etc/lw-notify/sms-remote; i=$((i + 1)); done
n=$(sms_out)
sms_cmd +48000000001 'data off'
[ -f /etc/lw-data/off ] || lw_fail 'off past daily limit did not run'
lw_expect_eq "$(sms_out)" "$n" 'no reply past limit'
sms_cmd +48000000001 'data on'
[ ! -e /etc/lw-data/off ] || lw_fail 'on past limit did not run'
lw_expect_eq "$(sms_out)" "$n" 'no reply past limit on'
echo ok

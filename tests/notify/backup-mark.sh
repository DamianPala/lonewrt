# R127, R112: the sent mark of the backup Wi-Fi message (key `backup`) lives in the bot's sent-mark file
# with the 2G and Internet back marks, and a write of one of those marks keeps it.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup 7.50
passes 2

wall_set '2026-11-07 14:20'
start=$(cat "$T/wall")
printf 'state=open\nstart=%s\nntp=1\nrestarts=0\n' "$start" >/etc/lw-link.outage
printf 'cycles=2\nreboots=0\nclass=hang\npassive=0\nuptime=900\n' >/etc/wwan-recover.state
pass
printf 'edge=%s\nbackup=%s\n' "$start" "$start" >/etc/lw-notify/outage-sent
wall_set '2026-11-07 15:20'
rec_close "$start" 0 3600
rm -f /etc/wwan-recover.state
n=$(sent)
pass
lw_expect_eq "$(sent)" $((n + 1)) "Internet back is sent once"
lw_expect_grep /etc/lw-notify/outage-sent "^back=$start$"
lw_expect_grep /etc/lw-notify/outage-sent "^edge=$start$"
lw_expect_grep /etc/lw-notify/outage-sent "^backup=$start$"
echo ok

# D402, R112: a bot that starts with no sent marks and finds a closed record it never watched takes it as
# announced; an outage it sees open is announced when it closes.
. /fw/tests/lib.sh
. /fw/tests/notify/helpers.inc
notify_setup ''
wall_set '2026-11-07 10:00'
old=$(cat "$T/wall")
rec_close "$old" 0 600
[ ! -e /etc/lw-notify/outage-sent ] || lw_fail 'a sent mark before the bot started'

passes 3
expect_sent 0
lw_expect_grep /etc/lw-notify/outage-sent "^back=$old$"
lw_expect_eq "$(sed -n 's/^start=//p' /etc/lw-link.outage)" "$old" 'the record stays as the repair left it'

# the same closed record after a restart of the router: still silent
lw_reboot_sim
ntp_on
passes 3
expect_sent 0

# a new outage seen open and then closed gets its message, once
wall_set '2026-11-07 14:20'
new=$(cat "$T/wall")
rec_open "$new"
passes 2
expect_sent 0
wall_set '2026-11-07 14:32'
rec_close "$new" 0 720
passes 4
expect_sent 1
expect_last 'Internet back after 12 min'
lw_expect_grep /etc/lw-notify/outage-sent "^back=$new$"

# the first outage of a bot without any sent mark, seen open at its first look: announced, not adopted
rm -f /etc/lw-notify/outage-sent
lw_reboot_sim
ntp_on
wall_set '2026-11-08 09:00'
first=$(cat "$T/wall")
rec_open "$first"
passes 2
wall_set '2026-11-08 09:10'
rec_close "$first" 0 600
passes 3
expect_sent 2
expect_last 'Internet back after 10 min'
lw_expect_grep /etc/lw-notify/outage-sent "^back=$first$"

# a bot whose first look finds no record leaves an empty mark file; an outage that the repair opens
# and closes in a later boot before the bot's first pass there is still announced, once
rm -f /etc/lw-notify/outage-sent /etc/lw-link.outage
lw_reboot_sim
ntp_on
pass
[ -e /etc/lw-notify/outage-sent ] && [ ! -s /etc/lw-notify/outage-sent ] ||
    lw_fail 'no empty sent-mark file after a first look without a record'
lw_reboot_sim
ntp_on
wall_set '2026-11-09 07:00'
late=$(cat "$T/wall")
rec_open "$late"
rec_close "$late" 1 900
passes 3
expect_sent 3
expect_last 'Internet back after 15 min'
lw_expect_grep /etc/lw-notify/outage-sent "^back=$late$"
lw_reboot_sim
ntp_on
passes 2
expect_sent 3
echo ok

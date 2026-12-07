# R127b: `Internet back` adds the total time backup Wi-Fi carried the internet in that failure, from the
# outage record (backup_carry), with `~` when the record says it is approximate (R40b); a failure that
# backup Wi-Fi did not carry says nothing about it.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''
passes 2

# closed START RESTARTS DUR [CARRY APPROX]: the closed record as the repair writes it
closed() {
    {
        printf 'state=closed\nstart=%s\nntp=1\nid=%s\nrestarts=%s\ndur=%s\n' "$1" "$1" "$2" "$3"
        printf 'start_approx=0\ndur_approx=0\n'
        [ -z "${4:-}" ] || printf 'backup_carry=%s\nbackup_approx=%s\n' "$4" "$5"
    } >/etc/lw-link.outage
}
rec_state() {
    printf 'cycles=%s\nreboots=%s\nclass=hang\npassive=0\nuptime=900\n' "$1" "$2" >/etc/wwan-recover.state
}

# the carry is exact
wall_set '2026-11-07 14:20'
start=$(cat "$T/wall")
rec_state 2 1
rec_open "$start"
pass
wall_set '2026-11-07 15:00'
closed "$start" 1 2400 1500 0
rm -f /etc/wwan-recover.state
pass
lw_expect_eq "$(last_text)" "🟢 Internet back after 40 min
Down since today 14:20, fixed by 1 restart.
Backup Wi-Fi carried the internet for 25 min." "Internet back with the carry"
expect_sent 1

# the carry is approximate (the clock was not set at a start or a stop)
wall_set '2026-11-08 10:00'
start=$(cat "$T/wall")
rec_state 2 0
rec_open "$start"
pass
wall_set '2026-11-08 10:30'
closed "$start" 0 1800 1200 1
rm -f /etc/wwan-recover.state
pass
lw_expect_eq "$(last_text)" "🟢 Internet back after 30 min
Down since today 10:00, fixed without a restart.
Backup Wi-Fi carried the internet for ~20 min." "approximate carry"

# no carry in the record: the message is as before
wall_set '2026-11-09 10:00'
start=$(cat "$T/wall")
rec_state 2 0
rec_open "$start"
pass
wall_set '2026-11-09 10:30'
closed "$start" 0 1800
rm -f /etc/wwan-recover.state
pass
lw_expect_eq "$(last_text)" "🟢 Internet back after 30 min
Down since today 10:00, fixed without a restart." "no carry"
# a carry of 0 is no carry
wall_set '2026-11-10 10:00'
start=$(cat "$T/wall")
rec_state 2 0
rec_open "$start"
pass
wall_set '2026-11-10 10:30'
closed "$start" 0 1800 0 0
rm -f /etc/wwan-recover.state
pass
lw_expect_eq "$(last_text)" "🟢 Internet back after 30 min
Down since today 10:00, fixed without a restart." "carry of 0"
expect_all_html
echo ok

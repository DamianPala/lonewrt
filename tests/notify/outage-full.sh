# R104t: after queuing, RAM prevents repeated messages even when the sent mark cannot be written.
. /fw/tests/lib.sh
. /fw/tests/notify/helpers.inc
notify_setup ''
passes 2
wall_set '2026-11-07 14:20'
start=$(cat "$T/wall")
rec_open "$start"
: >/tmp/lw-edge
mkdir -p "$T/bin"
cat >"$T/bin/mv" <<'STUB'
#!/bin/sh
[ "${3:-}" != /etc/lw-notify/outage-sent ] || exit 1
exec busybox mv "$@"
STUB
chmod +x "$T/bin/mv"

before=$(cat /etc/lw-link.outage)
PATH="$T/bin:$PATH" passes 20
expect_sent 1
expect_last 'Internet slow'
lw_expect_grep /tmp/lw-notify/edge_sent "^edge$start$"
lw_expect_eq "$(cat /etc/lw-link.outage)" "$before" 'bot left the open record intact'
# the first look left the empty mark file (D402); the failed write added no mark to it
[ ! -s /etc/lw-notify/outage-sent ] || lw_fail 'flash marker despite failed write'

cp /etc/lw-link.outage "$T/open"
rec_close "$start" 1 720
mv /etc/lw-link.outage /tmp/lw-link.close
mv "$T/open" /etc/lw-link.outage
rm -f /tmp/lw-edge
closing=$(cat /tmp/lw-link.close)
PATH="$T/bin:$PATH" passes 20
expect_sent 2
expect_last 'Internet back after 12 min'
lw_expect_grep /tmp/lw-notify/out_closed "^out$start$"
lw_expect_eq "$(cat /etc/lw-link.outage)" "$before" 'bot left the open record intact during retry'
lw_expect_eq "$(cat /tmp/lw-link.close)" "$closing" 'bot left the pending close intact'
mv /tmp/lw-link.close /etc/lw-link.outage
PATH="$T/bin:$PATH" passes 2
expect_sent 2

wall_set '2026-11-07 16:00'
start=$(cat "$T/wall")
rec_close "$start" 0 1200
passes 3
expect_sent 3
expect_last 'Down since today 16:00'
lw_expect_grep /etc/lw-notify/outage-sent "^back=$start$"
echo ok

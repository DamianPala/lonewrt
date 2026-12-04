# R104n, R104r: the queue of messages that wait for Telegram holds at most 50 files (here 3, through
# LW_NOTIFY_QUEUE_MAX); a message beyond that drops the oldest first, one lw-notify syslog line
# says how many, and what goes out when Telegram answers again is the note of how many were dropped
# (one file that takes a place of the queue, counted up by the next drops) and the newest. The limit
# and the order with the real 50 is tests/space/enospc-queue.sh; what goes first is
# tests/notify/queue-priority.sh.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
export LW_NOTIFY_QUEUE_MAX=3
notify_setup ''
passes 2

echo down >"$G/net"
i=0
while [ "$i" -lt 5 ]; do
    sms_in "$i" +38200000001 "11/07/26 12:00:0$i" "text $i"
    i=$((i + 1))
done
passes 8
expect_sent 0
q=/etc/lw-notify/queue
lw_expect_eq "$(find $q -type f | wc -l | tr -d ' ')" 3 "files in the queue"
lw_expect_eq "$(ls $q | sed 's/-.*//' | tr '\n' ' ')" "000004 000005 000006 " "the note and the newest two"
lw_expect_eq "$(ls $q | head -n 1)" "000004-dropped" "the note comes first"
lw_expect_eq "$(cat $q/000004-dropped)" "@@DROP:3@@" "the note counts all three"
lw_expect_eq "$(grep -c 'lw-notify: the queue is at its limit of 3 messages, dropped the oldest (2)' "$T/syslog")" 1 "syslog line for the 4th message"
lw_expect_eq "$(grep -c 'lw-notify: the queue is at its limit of 3 messages, dropped the oldest (1)' "$T/syslog")" 1 "syslog line for the 5th message"

echo up >"$G/net"
pass
expect_sent 3
case $(sent_text 1) in *'3 older messages were dropped.') ;; *) lw_fail "first message after the outage: $(sent_text 1)" ;; esac
case $(sent_text 2) in *'text 3</blockquote>') ;; *) lw_fail "second message after the outage: $(sent_text 2)" ;; esac
case $(sent_text 3) in *'text 4</blockquote>') ;; *) lw_fail "last message after the outage: $(sent_text 3)" ;; esac
lw_expect_eq "$(find $q -type f | wc -l | tr -d ' ')" 0 "the queue after the outage"
echo ok

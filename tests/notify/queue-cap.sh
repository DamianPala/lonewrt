# R104n: the queue of messages that wait for Telegram holds at most 50 files (here 3, through
# LW_NOTIFY_QUEUE_MAX); a message beyond that drops the oldest first, one lw-notify syslog line
# says how many, and what goes out when Telegram answers again is the newest. The limit and the
# order with the real 50 is tests/space/enospc-queue.sh.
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
lw_expect_eq "$(ls $q | sed 's/-.*//' | tr '\n' ' ')" "000003 000004 000005 " "the queue keeps the newest three"
lw_expect_eq "$(grep -c 'lw-notify: the queue is at its limit of 3 messages, dropped the oldest (1)' "$T/syslog")" 2 "syslog lines for the 4th and the 5th message"

echo up >"$G/net"
pass
expect_sent 3
case $(sent_text 1) in *'text 2</blockquote>') ;; *) lw_fail "first message after the outage: $(sent_text 1)" ;; esac
case $(sent_text 3) in *'text 4</blockquote>') ;; *) lw_fail "last message after the outage: $(sent_text 3)" ;; esac
echo ok

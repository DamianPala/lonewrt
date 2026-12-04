# smallfs: 256
# R104n, R104k, R104r: the Telegram queue on flash keeps at most 50 messages, also on a file system that
# has room for exactly that many: the oldest go before the new one is written, one lw-notify syslog line
# says how many, no temp file is left, and the newest messages are the ones kept. The note of the
# dropped ones is one of the 50 and is counted up in place, which needs a temp file, on a full file system.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup
export LW_NOTIFY_DIR=/smallfs/notify
# shellcheck source=src/files/usr/lib/lw/common.sh
. /usr/lib/lw/common.sh
# shellcheck source=src/files/usr/lib/lw/notify.sh
. /usr/lib/lw/notify.sh

mkdir -p /smallfs/notify/queue
# room for 50 queue files and not for one more: a small file takes one 4 KiB page
free=$(df -k /smallfs | awk 'NR > 1 { print $(NF - 2) }')
dd if=/dev/zero of=/smallfs/ballast bs=1k count=$((free - 50 * 4)) 2>/dev/null

# a forwarded SMS has the 16 hex digits of its hash as the key (R104r)
k() { printf '%016x' "$1"; }
i=1
while [ "$i" -le 60 ]; do
    nt_enqueue "$(k $i)" "message number $i" 2>/dev/null || lw_fail "message $i could not be queued"
    i=$((i + 1))
done
q=/smallfs/notify/queue
lw_expect_eq "$(find $q -type f | wc -l | tr -d ' ')" 50 "files in the queue"
lw_expect_eq "$(ls $q | head -n 1)" "000012-$(k 12)" "the oldest kept"
lw_expect_eq "$(ls $q | tail -n 1)" "000061-$(k 60)" "the newest kept"
lw_expect_eq "$(cat $q/000061-"$(k 60)")" "message number 60" "the newest text"
lw_expect_eq "$(cat $q/*-dropped)" "@@DROP:11@@" "the note counts the 11 dropped"
lw_expect_eq "$(find $q -name '*.tmp.*' | wc -l | tr -d ' ')" 0 "temp files"
lw_expect_eq "$(grep -c ' lw-notify: ' "$T/syslog")" 10 "syslog lines, one per message beyond 50, the first for two"
lw_expect_eq "$(sed -n '1p' "$T/syslog" | sed 's/^[0-9]* //')" "lw-notify: the queue is at its limit of 50 messages, dropped the oldest (2)" "the first line"
lw_expect_eq "$(sed -n '2p' "$T/syslog" | sed 's/^[0-9]* //')" "lw-notify: the queue is at its limit of 50 messages, dropped the oldest (1)" "the second line"
echo ok

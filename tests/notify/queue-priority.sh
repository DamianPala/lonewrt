# smallfs: 256
# R104r: while Telegram cannot be reached the queue of 50 drops forwarded SMS first, the oldest
# first, and other messages only when no SMS is left, and never the note that says how many went.
# The note is one file, counted up by every later drop. The real limit of 50 on a file system that
# has room for exactly 50 files; the order of sending is tests/notify/queue-cap.sh, the texts are in
# tests/notify/lang-files.sh.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup
export LW_NOTIFY_DIR=/smallfs/notify
# shellcheck source=src/files/usr/lib/lw/common.sh
. /usr/lib/lw/common.sh
# shellcheck source=src/files/usr/lib/lw/notify.sh
. /usr/lib/lw/notify.sh

q=/smallfs/notify/queue
mkdir -p $q
free=$(df -k /smallfs | awk 'NR > 1 { print $(NF - 2) }')
dd if=/dev/zero of=/smallfs/ballast bs=1k count=$((free - 50 * 4)) 2>/dev/null

files() { find $q -type f ! -name '*.tmp.*' | wc -l | tr -d ' '; }
keys() { ls $q | sed 's/^[0-9]*-//'; }
dropped_in_log() { sed -n 's/.*dropped the oldest (\([0-9]*\))$/\1/p' "$T/syslog" | awk '{ n += $1 } END { print n + 0 }'; }

# three messages of the system first, then 60 forwarded SMS, half of them the parts of long ones
nt_enqueue out1700000000 "internet back" 2>/dev/null || lw_fail "out"
nt_enqueue edge1700000000 "internet slow" 2>/dev/null || lw_fail "edge"
nt_enqueue ts-added "@@TS:added@@" 2>/dev/null || lw_fail "ts"
i=1
while [ "$i" -le 60 ]; do
    if [ $((i % 2)) = 0 ]; then k=$(printf '%016x' "$i"); else k=mp$(printf '%014x' "$i"); fi
    nt_enqueue "$k" "sms $i" 2>/dev/null || lw_fail "SMS $i could not be queued"
    i=$((i + 1))
done
lw_expect_eq "$(files)" 50 "files in the queue"
lw_expect_eq "$(keys | grep -c '^out1700000000$\|^edge1700000000$\|^ts-added$')" 3 "the three system messages are still there"
lw_expect_eq "$(keys | grep -c '^dropped$')" 1 "one note"
lw_expect_eq "$(keys | grep -Ec '^(mp)?[0-9a-f]+$')" 46 "forwarded SMS kept"
lw_expect_eq "$(cat "$q"/*-dropped)" "@@DROP:14@@" "the note counts 60 - 46"
lw_expect_eq "$(dropped_in_log)" 14 "the syslog lines add up to the same"
lw_expect_eq "$(cat "$q"/*-"$(printf '%016x' 60)")" "sms 60" "the newest SMS is kept"
[ ! -e "$q"/*-mp00000000000001 ] || lw_fail "the oldest SMS is kept"
lw_expect_eq "$(find "$q" -name '*.tmp.*' | wc -l | tr -d ' ')" 0 "temp files"
note=$(ls $q | grep -- '-dropped$')

# a balance answer and the message about an unreadable SMS are system messages as well
nt_enqueue "bal$(printf '%016x' 99)" "balance" 2>/dev/null || lw_fail "balance"
nt_enqueue unreadable "unreadable" 2>/dev/null || lw_fail "unreadable"
lw_expect_eq "$(files)" 50 "files after two more messages"
lw_expect_eq "$(keys | grep -c '^bal\|^unreadable$')" 2 "balance answer and unreadable note are kept"
lw_expect_eq "$(ls $q | grep -- '-dropped$')" "$note" "the note is the same file, in the same place"

# only system messages left: the oldest of them go, never the note, and the count goes on
i=1
while [ "$i" -le 60 ]; do
    nt_enqueue "out$((1700000100 + i))" "back $i" 2>/dev/null || lw_fail "system message $i could not be queued"
    i=$((i + 1))
done
lw_expect_eq "$(files)" 50 "files after the flood of system messages"
lw_expect_eq "$(keys | grep -c '^dropped$')" 1 "still one note"
lw_expect_eq "$(keys | grep -c '^out17')" 49 "the 49 newest system messages"
lw_expect_eq "$(keys | grep -c '^out1700000000$\|^edge\|^ts-\|^bal\|^unreadable$')" 0 "the older system messages went"
lw_expect_eq "$(cat "$q"/*-out1700000160)" "back 60" "the newest message"
# every message ever queued is either kept or counted: 3 + 60 + 2 + 60 = 125, 49 kept
lw_expect_eq "$(cat "$q"/*-dropped)" "@@DROP:76@@" "the note counts everything that went"
lw_expect_eq "$(dropped_in_log)" 76 "the syslog lines add up to the same"
lw_expect_eq "$(find "$q" -name '*.tmp.*' | wc -l | tr -d ' ')" 0 "temp files at the end"

# the key tells an SMS from the rest
nt_q_sms 000001-0123456789abcdef || lw_fail "a hash key is an SMS"
nt_q_sms 000001-mp0123456789abcd || lw_fail "a long message key is an SMS"
for k in out1700000000 edge1700000000 ts-link unreadable dropped bal0123456789abcdef add fade \
    0123456789abcdef0 mp0123456789abcdef; do
    ! nt_q_sms "000001-$k" || lw_fail "$k is no SMS"
done
echo ok

# R104f, R83f, R83g: `lw-presence trim` deletes the oldest month file and prints its month, never the current
# month and never the newest file (which is the current month while the clock is not synced), and nothing
# else; it works under the data lock that the writes and the reads hold, and a busy lock is not waited
# for (exit 3). Exit 1 when there is no month it may delete. The overlay guard calls it (tests/space/).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

months() { ls /etc/lw-presence | sed -n 's/^\([0-9]\{6\}\)\.gz$/\1/p' | tr '\n' ' ' | sed 's/ $//'; }
plant() {
    pr_setup 1
    for m in "$@"; do echo "m $m" | gzip >"/etc/lw-presence/$m.gz"; done
    for f in devices first classes events 202603.gz.tmp abc.gz 20260.gz; do echo "$f" >"/etc/lw-presence/$f"; done
}
trim() { rc=0; out=$(lw-presence trim) || rc=$?; }

# the clock is 2026-03-02: the current month is 202603
plant 202511 202512 202601 202602 202603
for want in 202511 202512 202601 202602; do
    trim
    lw_expect_eq "$rc $out" "0 $want" "trim"
done
trim
lw_expect_eq "$rc $out" "1 " "trim with the current month alone"
lw_expect_eq "$(months)" 202603 "the current month stays"
for f in devices first classes events 202603.gz.tmp abc.gz 20260.gz; do
    [ -e "/etc/lw-presence/$f" ] || lw_fail "trim deleted $f"
done
lw-presence status >/dev/null || lw_fail "the recorder does not answer after a trim"

# a file of a later month than the clock (a clock set back): the current month stays though not the newest
plant 202602 202603 202604
pr_now "$PR_E0"
trim
lw_expect_eq "$rc $out" "0 202602" "trim with a file ahead of the clock"
trim
lw_expect_eq "$rc $out" "1 " "the current month stays beside a newer file"
lw_expect_eq "$(months)" "202603 202604" "months with a file ahead of the clock"

# the current month is the only file
plant 202603
trim
lw_expect_eq "$rc $out" "1 " "trim with one file"
lw_expect_eq "$(months)" 202603 "the only month stays"

# no files at all
plant
trim
lw_expect_eq "$rc $out" "1 " "trim with no month"

# the newest file is not the current month: the clock is in April, there is no file of April yet
plant 202602 202603
pr_now $((PR_E0 + 40 * 86400))
trim
lw_expect_eq "$rc $out" "0 202602" "trim in April"
trim
lw_expect_eq "$rc $out" "1 " "the newest file stays though it is not the current month"
lw_expect_eq "$(months)" 202603 "months in April"

# the clock is not synced (1970): every file is "old" by it, the newest still stays
plant 202601 202602
pr_now 100
trim
lw_expect_eq "$rc $out" "0 202601" "trim with no clock"
trim
lw_expect_eq "$rc $out" "1 " "the newest stays with no clock"

# the data lock is held by a write or a read: not waited for, nothing deleted
plant 202511 202512 202603
flock -x /tmp/lw-presence/data.lock sleep 20 &
sleep 1
t0=$(date +%s)
trim
[ $(($(date +%s) - t0)) -le 2 ] || lw_fail "trim waited for the lock"
lw_expect_eq "$rc $out" "3 " "trim with the lock held by a writer"
lw_expect_eq "$(months)" "202511 202512 202603" "months with the lock held"
kill $(pgrep -f "sleep 20")
sleep 1
flock -s /tmp/lw-presence/data.lock sleep 20 &
sleep 1
trim
lw_expect_eq "$rc $out" "3 " "trim with the lock held by a reader"
kill $(pgrep -f "sleep 20")
sleep 1
trim
lw_expect_eq "$rc $out" "0 202511" "trim after the lock is free"

# the RAM directory of the recorder is not there (it never started): nothing to lock, nothing deleted
plant 202511 202603
rm -r /tmp/lw-presence
trim
lw_expect_eq "$rc $out" "1 " "trim without the recorder's RAM directory"
lw_expect_eq "$(months)" "202511 202603" "months without the RAM directory"
echo ok

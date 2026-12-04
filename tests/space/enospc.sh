# smallfs: 256
# R104k: a write that fails because the file system is full (ENOSPC, on a real small file system at
# /smallfs, see tests/rootfs/run.sh) keeps the old file whole and leaves no temp file behind; so does a
# rename that fails.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup
# shellcheck source=src/files/usr/lib/lw/common.sh
. /usr/lib/lw/common.sh

# fill: ballast until the next write fails
fill() {
    dd if=/dev/zero of=/smallfs/ballast bs=1k 2>/dev/null || :
    [ "$(df -k /smallfs | awk 'NR > 1 { print $(NF - 2) }')" -le 4 ] || lw_fail "the file system is not full"
}
temps() { ls -A /smallfs | grep -c '\.tmp\.' || :; }

echo old >/smallfs/state
echo 'a few lines' | lw_write_atomic /smallfs/other || lw_fail "a write with room failed"
lw_expect_eq "$(cat /smallfs/other)" "a few lines" "a write with room"
lw_expect_eq "$(temps)" 0 "temp files after a good write"
fill

# the content does not fit: the old file is whole, no temp file, exit 1
rc=0
head -c 200000 /dev/zero | lw_write_atomic /smallfs/state 2>/dev/null || rc=$?
lw_expect_eq "$rc" 1 "exit code of a write on a full file system"
lw_expect_eq "$(cat /smallfs/state)" old "the old content"
lw_expect_eq "$(temps)" 0 "temp files after a failed write"
# the same for a file that is not there yet, and for many runs of a cron job (a new pid each time)
for i in 1 2 3 4 5; do
    sh -c '. /usr/lib/lw/common.sh; head -c 50000 /dev/zero | lw_write_atomic /smallfs/new' 2>/dev/null || :
done
[ ! -e /smallfs/new ] || lw_fail "a file that failed to be written exists"
lw_expect_eq "$(temps)" 0 "temp files after five failed runs"

# the rename fails after the content was written
rm -f /smallfs/ballast
mv() { return 1; }
rc=0
echo fresh | lw_write_atomic /smallfs/state || rc=$?
unset -f mv
lw_expect_eq "$rc" 1 "exit code of a failed rename"
lw_expect_eq "$(cat /smallfs/state)" old "the old content after a failed rename"
lw_expect_eq "$(temps)" 0 "temp files after a failed rename"
echo fresh | lw_write_atomic /smallfs/state
lw_expect_eq "$(cat /smallfs/state)" fresh "a write after the space came back"
echo ok

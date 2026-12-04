# smallfs: 512
# R104m, R104k, R83b: on a history file system that is really full (/smallfs, tests/rootfs/run.sh), the
# 6-hour write prunes before it writes, so the oldest month makes room for the new samples; a write that
# still fails leaves the files whole and no temp file behind (pr_put's copy of `devices` included).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc
export LW_PRESENCE_FLASH=/smallfs/pres
H=/smallfs/pres

fill() { dd if=/dev/zero of=/smallfs/ballast bs=1k 2>/dev/null || :; }
free() { df -k /smallfs | awk 'NR > 1 { print $(NF - 2) }'; }
temps() { ls -A $H | grep -c 'tmp' || :; }
last_line() { zcat $H/202603.gz | tail -n 1; }

pr_setup 1
lw-presence on
lw-presence class "$TV" home
pr_load <<EOP
up 0 00:00 0 01:00
on $TV 0 00:00 0 01:00
EOP
pr_at 0 1 0
[ -f $H/202603.gz ] || lw_fail "the first write made no month file"
trailer=$(last_line)

# --- R104m: a full file system, one old month over the size limit, new samples to write
head -c 200000 /dev/urandom >$H/202511.gz
export LW_PRESENCE_HIST_CAP=100000
pr_load_ram <<EOP
up 0 01:00 0 02:00
on $TV 0 01:00 0 02:00
EOP
pr_at 0 2 0
fill
[ "$(free)" -le 4 ] || lw_fail "not full: $(free) KiB free"
lw-presence flush || lw_fail "the write failed on a full file system"
[ ! -e $H/202511.gz ] || lw_fail "the old month was not pruned before the write"
[ "$(last_line)" != "$trailer" ] || lw_fail "the new samples were not written after the prune"
lw_expect_eq "$(temps)" 0 "temp files after the write"

# --- R104k: the history is full of the current month, nothing can go, the write fails: all whole
rm -f /smallfs/ballast
pr_load_ram <<EOP
up 0 02:00 0 03:00
on $TV 0 02:00 0 03:00
EOP
pr_at 0 3 0
# the copy of `devices` is the one that does not fit: 6 000 made-up devices (270 KB) against 60 KB free
awk 'BEGIN { for (i = 0; i < 6000; i++) printf "0011220%05x\twifi\t5908020\t5908031\tdevice-%d\n", i, i }' >>/tmp/lw-presence/dev
rm -f /smallfs/ballast
free_now=$(free)
dd if=/dev/zero of=/smallfs/ballast bs=1k count=$((free_now - 60)) 2>/dev/null
lw-presence flush 2>/dev/null || :
lw_expect_eq "$(temps)" 0 "temp files after a write that did not fit"
[ -f $H/devices ] || lw_fail "devices is gone"
lw_expect_eq "$(zcat $H/202603.gz | head -n 1)" "V 1" "the month file is whole"
echo ok

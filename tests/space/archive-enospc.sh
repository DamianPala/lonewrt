# smallfs: 512
# R104q: archiving on a file system that really is full (ENOSPC, the small tmpfs at /smallfs) keeps the
# rotated log whole and leaves no temp file and no piece; the stand-in df says the space is high, so only
# the archive runs. When room comes back, the next run archives it.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/space/helpers.inc
. /fw/tests/space/helpers.inc
S=/smallfs
sp_setup
export LW_SPACE_ROOT=$S/root
mkdir -p "$S/root"
uci -q set "system.@system[0].log_file=$S/root/openwrt.log"
uci -q commit system
lw_df_free 2000

# a rotated log that does not compress, so that its piece needs real room
head -c 60000 /dev/urandom >"$S/root/openwrt.log.old"
cp "$S/root/openwrt.log.old" "$T/old.copy"
echo live >"$S/root/openwrt.log"
# fill the rest of the file system
dd if=/dev/zero of=$S/ballast bs=1k 2>/dev/null || :
[ "$(df -k $S | awk 'NR > 1 { print $(NF - 2) }')" -le 4 ] || lw_fail "the file system is not full"

lw-space
cmp -s "$S/root/openwrt.log.old.arch" "$T/old.copy" || lw_fail "the rotated log changed or went on a full file system"
[ ! -e "$S/root/openwrt.log.old" ] || lw_fail "the .old name is not free for the next rotation"
lw_expect_eq "$(ls -A "$S/root/log" | wc -l | tr -d ' ')" 0 "no piece and no temp file on a full file system"
lw_expect_eq "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "cannot archive the rotated log, it stays until it can" "the line"
lw-space
lw_expect_eq "$(sp_nlines)" 1 "one line per boot"
lw_expect_eq "$(ls -A "$S/root/log" | wc -l | tr -d ' ')" 0 "no temp file after the second run"

# room comes back: the same file is archived whole
rm -f $S/ballast
lw-space
[ ! -e "$S/root/openwrt.log.old" ] && [ ! -e "$S/root/openwrt.log.old.arch" ] || lw_fail "the rotated log stays when there is room"
lw_expect_eq "$(ls "$S/root/log")" log-000001.gz "the piece"
zcat "$S/root/log/log-000001.gz" | cmp -s - "$T/old.copy" || lw_fail "the piece does not hold the rotated log"
echo ok

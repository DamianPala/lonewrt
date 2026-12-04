# smallfs: 2048
# R104, R104c, R104g: the guard against a file system that really is full, with the real df and no stand-in:
# a 2 MiB file system at /smallfs holds the log, the SMS archive, the presence months, the counters and the
# snapshot and is filled to ENOSPC. The first run takes what level 1 takes and stops at 1 024 KiB free; a
# second fill goes on to level 2, after which writes work again. Free space is the real df's.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/space/helpers.inc
. /fw/tests/space/helpers.inc
sp_setup
S=/smallfs
export LW_SPACE_FS=$S LW_SPACE_ETC=$S/etc LW_SPACE_ROOT=$S/root LW_PRESENCE_FLASH=$S/etc/lw-presence
mkdir -p $S/root/sms-archive $S/etc/lw-presence $S/etc/nlbwmon /tmp/lw-presence
uci -q set "system.@system[0].log_file=$S/root/openwrt.log"
uci -q commit system
: >/etc/config/nlbwmon
uci -q add nlbwmon nlbwmon >/dev/null
uci -q set "nlbwmon.@nlbwmon[0].database_directory=$S/etc/nlbwmon"
uci -q commit nlbwmon

blob() { head -c "$2" /dev/zero | tr '\0' x >"$1"; }
blob $S/root/openwrt.log.old 500000
blob $S/root/openwrt.log 300000
i=1
while [ "$i" -le 20 ]; do
    blob "$S/root/sms-archive/dump-$i.json" 20000
    touch -d "$(printf '2026-11-%02d 12:00:00' "$i")" "$S/root/sms-archive/dump-$i.json"
    i=$((i + 1))
done
for m in 202511 202512 202601 202602; do blob "$S/etc/lw-presence/$m.gz" 100000; done
blob $S/etc/lw-presence/202603.gz 10000
blob $S/etc/nlbwmon/20250101.db.gz 100000
blob $S/etc/nlbwmon/20250201.db.gz 100000
blob "$S/etc/nlbwmon/${SP_CUR}01.db.gz" 10000
blob $S/root/wwan-recover-snapshot.txt.old 20000
free() { df -k $S | awk 'NR > 1 { print $(NF - 2) }'; }
fill() { dd if=/dev/zero of=$S/ballast bs=1k 2>/dev/null || :; }

fill
[ "$(free)" -lt 8 ] || lw_fail "the file system is not full: $(free) KiB free"
if echo x >$S/probe 2>/dev/null; then lw_fail "a full file system took a write"; fi
lw-space
[ "$(free)" -ge 1024 ] || lw_fail "the first run left $(free) KiB free"
[ ! -e $S/root/openwrt.log.old ] || lw_fail "log.old stays"
lw_expect_eq "$(ls $S/root/sms-archive | wc -l | tr -d ' ')" 5 "SMS dumps"
[ -s $S/root/openwrt.log ] || lw_fail "level 1 emptied the log"
[ -e $S/etc/lw-presence/202603.gz ] || lw_fail "the current month went"
# the file system is full, so the rotated log cannot be archived (R104q): the line says so once, the log.old goes as a cleaning step
lw_expect_eq "$(sp_lines | sed -n '1p' | sed 's/^[0-9]* lw-space: //')" "cannot archive the rotated log, it stays until it can" "the first line"
lw_expect_eq "$(ls -A $S/root/log 2>/dev/null | wc -l | tr -d ' ')" 0 "no piece and no temp file on the full file system"
lw_expect_eq "$(sp_lines | sed -n '2p' | sed 's/^[0-9]* lw-space: //; s/ (.* KiB free)/ (N KiB free)/; s/ now .* KiB free/ now N KiB free/; s/presence=[0-9]\{6\}\(,[0-9]\{6\}\)*/presence=M/')" "overlay low (N KiB free), removed log.old sms=15 presence=M, now N KiB free" "the cleaning line"
lw_expect_eq "$(sp_nlines)" 2 "two lines, free again"

# the log fills up again and the file system with it: level 2
rm -f $S/ballast /tmp/lw-space.cooldown
fill
[ "$(free)" -lt 8 ] || lw_fail "not full the second time"
lw-space
lw_expect_eq "$(wc -c <$S/root/openwrt.log | tr -d ' ')" 0 "the log is emptied"
[ ! -e $S/etc/nlbwmon/20250101.db.gz ] || lw_fail "old counters stay"
[ -e "$S/etc/nlbwmon/${SP_CUR}01.db.gz" ] || lw_fail "the current counters went"
[ -e $S/etc/lw-presence/202603.gz ] || lw_fail "the current month went at level 2"
[ "$(free)" -ge 384 ] || lw_fail "level 2 left $(free) KiB free"
# the system can write again: the state file of wwan-recover, atomically, as lw_write_atomic does it
echo state | (. /usr/lib/lw/common.sh && lw_write_atomic $S/etc/wwan-recover.state) || lw_fail "no write after the guard"
lw_expect_eq "$(cat $S/etc/wwan-recover.state)" state "the state saved"
lw_expect_eq "$(ls -A $S/etc | grep -c '\.tmp\.' || :)" 0 "temp files"
echo ok

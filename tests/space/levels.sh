# R104, R104b, R104c, R104g, R104h, R104j: the overlay guard. Above 768 KiB free it writes nothing; below
# it removes in the order of level 1 and stops as soon as free space reaches 1 024 KiB; level 2 comes
# only when level 1 left less than 384 KiB, empties the log in place and stops at 768 KiB; nothing
# outside the lists is touched; the syslog line has one fixed shape.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/space/helpers.inc
. /fw/tests/space/helpers.inc

fresh() {
    sp_setup
    sp_plant
}
exp() { lw_expect_eq "$1" "$2" "$3"; }

# --- R104b: above 768 KiB free nothing is written, not a file, not a log line
fresh
rm -f /root/openwrt.log.old    # a rotated log is archived at any level of free space (R104o)
sp_listing >"$T/before.list"
lw_df_free 2000
lw-space
sp_listing >"$T/after.list"
cmp -s "$T/before.list" "$T/after.list" || { grep -vxF -f "$T/before.list" "$T/after.list" | head -n 10 >&2; lw_fail "a run above 768 KiB changed the files"; }
exp "$(sp_nlines)" 0 "log lines above 768 KiB"
exp "$(lw_df_calls)" 1 "df calls of a quiet run"
exp "$(sp_exists /tmp/lw-space.cooldown /tmp/lw-space.df-logged /tmp/lw-space.low-logged)" "" "markers above 768 KiB"
head -c 40000 /dev/zero | tr '\0' 'O' >/root/openwrt.log.old
lw_df_free 768
lw-space
exp "$(sp_exists /root/log/log-000001.gz)" /root/log/log-000001.gz "768 KiB free is not low: the piece stays"
lw_df_free 767 1100
lw-space
exp "$(sp_exists /root/log/log-000001.gz)" "" "767 KiB free is low: the piece goes"

# --- R104c, R104j: each step alone is enough when it reaches the target, and the line has its shape
fresh
lw_df_free 500 1100
lw-space
exp "$(sp_exists /root/openwrt.log.old)" "" "the log piece removed"
exp "$(sp_dumps)" "1 2 3 4 5 6 7 8" "SMS dumps after a first step that was enough"
exp "$(sp_months)" "202511 202512 202601 202602 202603" "months after a first step that was enough"
exp "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed pieces=1, now 1100 KiB free" "the line"
exp "$(lw_df_calls)" 2 "df calls: before and after the step"
exp "$(sp_exists /tmp/lw-space.cooldown)" "" "no cooldown when the target was reached"

fresh
lw_df_free 500 600 1100
lw-space
exp "$(sp_dumps)" "4 5 6 7 8" "the 5 newest dumps stay"
exp "$(sp_months)" "202511 202512 202601 202602 202603" "months untouched when the SMS step was enough"
exp "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed pieces=1 sms=3, now 1100 KiB free" "the line with the SMS step"

fresh
lw_df_free 500 600 600 1100
lw-space
exp "$(sp_months)" "202512 202601 202602 202603" "one month goes, the oldest"
exp "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed pieces=1 sms=3 presence=202511, now 1100 KiB free" "the line with a month"
[ -s /root/openwrt.log ] || lw_fail "level 1 emptied the active log"

# the temp files come first of all
fresh
echo x >/etc/lw-notify/seen.tmp.999999
lw_df_free 500 1100
lw-space
exp "$(sp_exists /etc/lw-notify/seen.tmp.999999 /root/log/log-000001.gz)" /root/log/log-000001.gz "a stale temp file goes before the log pieces"
exp "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed tmp=1, now 1100 KiB free" "the line with temp files"

# --- level 1 exhausted at 600 KiB: more than 384, so no level 2; a cooldown starts, one line per boot
fresh
echo x >/etc/lw-notify/seen.tmp.999999
lw_df_free 500 600
lw-space
exp "$(sp_months)" "202603" "level 1 took every month but the current one"
exp "$(sp_dumps)" "4 5 6 7 8" "dumps after level 1"
[ -s /root/openwrt.log ] || lw_fail "the active log was emptied at 600 KiB"
exp "$(sp_exists /etc/nlbwmon/20250101.db.gz /root/wwan-recover-snapshot.txt.old)" "/etc/nlbwmon/20250101.db.gz /root/wwan-recover-snapshot.txt.old" "level 2 files at 600 KiB"
exp "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed tmp=1 pieces=1 sms=3 presence=202511,202512,202601,202602, now 600 KiB free
overlay still low (600 KiB free) after the cleaning" "the lines at 600 KiB"
exp "$(cut -d' ' -f2 /tmp/lw-space.cooldown)" 600 "the cooldown marker holds the free space"
# 400 KiB: also no level 2 (it is not below 384)
fresh
lw_df_free 400
lw-space
[ -s /root/openwrt.log ] || lw_fail "the active log was emptied at 400 KiB"
exp "$(sp_exists /etc/nlbwmon/20250101.db.gz)" /etc/nlbwmon/20250101.db.gz "nlbwmon at 400 KiB"

# --- R104g: level 2 below 384 KiB after level 1; the log is emptied where it is
fresh
sp_hashes >"$T/keep.before"
exec 7>>/root/openwrt.log
ino=$(ls -i /root/openwrt.log | cut -d' ' -f1)
lw_df_free 300
lw-space
exp "$(ls -i /root/openwrt.log | cut -d' ' -f1)" "$ino" "the log keeps its inode"
exp "$(wc -c </root/openwrt.log | tr -d ' ')" 0 "the log is empty"
echo late >&7
exec 7>&-
exp "$(cat /root/openwrt.log)" late "a writer that appends goes on at the start of the emptied log"
exp "$(sp_exists /etc/nlbwmon/20250101.db.gz /etc/nlbwmon/20250201.db.gz "/etc/nlbwmon/${SP_CUR}01.db.gz")" "/etc/nlbwmon/${SP_CUR}01.db.gz" "only the current month of the counters stays"
exp "$(sp_exists /root/wwan-recover-snapshot.txt.old /root/wwan-recover-snapshot.txt)" /root/wwan-recover-snapshot.txt "the old snapshot goes, the new one stays"
exp "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (300 KiB free), removed pieces=1 sms=3 presence=202511,202512,202601,202602 log nlbwmon=2 snapshot.old, now 300 KiB free
overlay still low (300 KiB free) after the cleaning" "the lines of level 2"
# R104h: nothing outside the lists changed
sp_hashes >"$T/keep.after"
cmp -s "$T/keep.before" "$T/keep.after" || { grep -vxF -f "$T/keep.before" "$T/keep.after" >&2; lw_fail "a file that must not be touched changed"; }
[ -d /etc/config ] && [ -f /etc/config/system ] || lw_fail "settings gone"

# level 2 stops at 768 KiB: 7 readings at 300 (start, the piece, the dumps, four months), then the log is emptied
fresh
lw_df_free 300 300 300 300 300 300 300 800
lw-space
exp "$(wc -c </root/openwrt.log | tr -d ' ')" 0 "the log emptied"
exp "$(sp_exists /etc/nlbwmon/20250101.db.gz /root/wwan-recover-snapshot.txt.old)" "/etc/nlbwmon/20250101.db.gz /root/wwan-recover-snapshot.txt.old" "nothing after the target of level 2"
exp "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (300 KiB free), removed pieces=1 sms=3 presence=202511,202512,202601,202602 log, now 800 KiB free" "the line when level 2 reaches its target"
exp "$(sp_exists /tmp/lw-space.cooldown)" "" "no cooldown at 800 KiB"

# the counters: the oldest first, one at a time, and the target stops them
fresh
lw_df_free 300 300 300 300 300 300 300 300 500 800
lw-space
exp "$(sp_exists /etc/nlbwmon/20250101.db.gz /etc/nlbwmon/20250201.db.gz)" "" "both old months of the counters"
exp "$(sp_exists /root/wwan-recover-snapshot.txt.old)" /root/wwan-recover-snapshot.txt.old "the snapshot after the counters reached the target"
fresh
lw_df_free 300 300 300 300 300 300 300 300 800
lw-space
exp "$(sp_exists /etc/nlbwmon/20250101.db.gz /etc/nlbwmon/20250201.db.gz)" /etc/nlbwmon/20250201.db.gz "the oldest counters went first and the target stopped it"

# the newest counters stay when no file of this month exists yet, and the current month stays beside a
# newer file (a clock set back): each rule holds without the other
fresh
rm -f "/etc/nlbwmon/${SP_CUR}01.db.gz"
lw_df_free 300
lw-space
exp "$(sp_exists /etc/nlbwmon/20250101.db.gz /etc/nlbwmon/20250201.db.gz)" /etc/nlbwmon/20250201.db.gz "the newest counters of a past month stay"
fresh
echo later >/etc/nlbwmon/20991201.db.gz
lw_df_free 300
lw-space
exp "$(sp_exists /etc/nlbwmon/20250201.db.gz "/etc/nlbwmon/${SP_CUR}01.db.gz" /etc/nlbwmon/20991201.db.gz)" "/etc/nlbwmon/${SP_CUR}01.db.gz /etc/nlbwmon/20991201.db.gz" "the current counters stay beside a newer file"
echo ok

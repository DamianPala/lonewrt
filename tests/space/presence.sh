# R104f: the guard takes old presence months through `lw-presence trim`: the oldest first, one at a time,
# never the current month, also when it is the only one. With the data lock held by a write the step is
# skipped and the guard goes on. (The recorder's own command is tested in tests/presence/trim.sh.)
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/space/helpers.inc
. /fw/tests/space/helpers.inc

sp_setup
sp_plant
rm -rf /root/openwrt.log.old /root/sms-archive
sp_plant_sms 3
# three readings: the start, then each month: the first two are not enough, the third is
lw_df_free 500 600 700 1100
lw-space
lw_expect_eq "$(sp_months)" "202602 202603" "the three oldest months went"
lw_expect_eq "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed presence=202511,202512,202601, now 1100 KiB free" "the line"

# the current month is the only one: nothing goes, whatever the pressure
sp_setup
mkdir -p /etc/lw-presence
sp_plant_sms 3
echo cur | gzip >/etc/lw-presence/202603.gz
lw_df_free 500
lw-space
lw_expect_eq "$(sp_months)" "202603" "the current month stays when it is alone"

# the lock of a write is held: the step is skipped and level 2 still runs
sp_setup
sp_plant
flock -x /tmp/lw-presence/data.lock sleep 60 &
holder=$!
sleep 1
lw_df_free 300
t0=$(date +%s)
lw-space
[ $(($(date +%s) - t0)) -le 8 ] || lw_fail "the guard waited for the lock of the recorder"
lw_expect_eq "$(sp_months)" "202511 202512 202601 202602 202603" "no month goes while the data lock is held"
lw_expect_eq "$(wc -c </root/openwrt.log | tr -d ' ')" 0 "the run went on to level 2"
lw_expect_eq "$(sp_exists /root/wwan-recover-snapshot.txt.old)" "" "and to the last step"
kill "$holder" 2>/dev/null || :
echo ok

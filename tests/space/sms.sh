# R104e: under pressure the SMS archive keeps its 5 newest dumps (by time of the file); with 5 or fewer it
# is left as it is. lw-sms-clean's own limit of 20 (R26b) is another rule and does not change.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/space/helpers.inc
. /fw/tests/space/helpers.inc

sp_setup
rm -f /root/openwrt.log.old
sp_plant_sms 20
# the names do not decide: the newest by time has the lowest number
touch -d '2026-12-01 12:00:00' /root/sms-archive/dump-1.json
lw_df_free 500 1100
lw-space
lw_expect_eq "$(sp_dumps)" "1 17 18 19 20" "the 5 newest dumps by time stay"
lw_expect_eq "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed sms=15, now 1100 KiB free" "the line"
echo extra >/root/sms-archive/note.txt
echo tmp >/root/sms-archive/dump-2.json.tmp."$(sh -c 'echo $$')"

sp_setup
rm -f /root/openwrt.log.old
sp_plant_sms 5
lw_df_free 500
lw-space
lw_expect_eq "$(sp_dumps)" "1 2 3 4 5" "5 dumps stay"
lw_expect_eq "$(sp_nlines)" 1 "only the still-low line, nothing was removed"
sp_setup
rm -f /root/openwrt.log.old
sp_plant_sms 3
lw_df_free 500
lw-space
lw_expect_eq "$(sp_dumps)" "1 2 3" "fewer than 5 stay"

# R34k: the raw dumps of the router's own clearing are dumps too: the 5 newest of both kinds stay
sp_setup
rm -f /root/openwrt.log.old
sp_plant_sms 4
for i in 1 2 3 4; do
    echo "MSG: $i" >"/root/sms-archive/20261101-00000$i-raw.txt"
    touch -d "2026-11-0$i 18:00:00" "/root/sms-archive/20261101-00000$i-raw.txt"
done
lw_df_free 500 1100
lw-space
lw_expect_eq "$(sp_dumps)" "3 4" "the newest JSON dumps stay"
lw_expect_eq "$(ls /root/sms-archive | sed -n 's/^20261101-00000\([0-9]\)-raw\.txt$/\1/p' | tr '\n' ' ')" "2 3 4 " "the newest raw dumps stay"
lw_expect_eq "$(ls /root/sms-archive | wc -l | tr -d ' ')" 5 "files of both kinds"
echo ok

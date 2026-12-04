# R104i, R104j: when free space is still under 768 KiB after every step (a hand-installed package holds
# it), a marker in RAM stops new attempts for 6 hours of uptime and nothing is logged again; after the
# marker expires the guard tries once more. The "still low" line comes once per boot. A reboot
# (RAM empty) starts it afresh.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/space/helpers.inc
. /fw/tests/space/helpers.inc

sp_setup
sp_plant
lw_df_free 300
lw-space
lw_expect_eq "$(sp_nlines)" 2 "the removal line and the still-low line"
lw_expect_eq "$(cat /tmp/lw-space.cooldown)" "1000 300" "the marker: uptime and free space after the cleaning"
calls=$(lw_df_calls)

# something new to remove, and no new attempt within 6 hours
sp_plant
lw_uptime_add 3600
lw-space
lw_expect_eq "$(lw_df_calls)" "$calls" "a run in the cooldown does not even ask for the free space"
lw_expect_eq "$(sp_nlines)" 2 "no new line in the cooldown"
[ -e /root/sms-archive/dump-1.json ] || lw_fail "the guard acted in the cooldown"
lw_uptime_add 17999
lw-space
[ -e /root/sms-archive/dump-1.json ] || lw_fail "the guard acted 1 s before the end of the cooldown"
lw_expect_eq "$(sp_nlines)" 2 "no line 1 s before the end"

# 6 h after the marker: one more attempt; it removes the new files and says so, but not "still low" again
lw_uptime_add 1
lw-space
[ ! -e /root/sms-archive/dump-1.json ] || lw_fail "the guard did not run after the cooldown"
lw_expect_eq "$(sp_nlines)" 3 "one removal line more, no second still-low line in this boot"
lw_expect_eq "$(cat /tmp/lw-space.cooldown)" "$(cut -d. -f1 "$T/uptime") 300" "a new marker"

# the owner frees space: the marker goes at the next run, and the guard is quiet
lw_uptime_add 21600
lw_df_free 3000
lw-space
[ ! -e /tmp/lw-space.cooldown ] || lw_fail "the marker stays when the space is back"
lw_expect_eq "$(sp_nlines)" 3 "no line when the space is back"

# a reboot: RAM is empty, the guard tries again and says "still low" once more
lw_reboot_sim
sp_plant
lw_df_free 300
lw-space
lw_expect_eq "$(sp_lines | grep -c 'still low')" 2 "still-low once per boot"
echo ok

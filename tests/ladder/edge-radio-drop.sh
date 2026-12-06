# R22b: the due restart resumes on the first cycle without online automatic LTE.
. /fw/tests/ladder/ladder.inc

for answer in '+COPS: 0,0,"Test",0' '+COPS: 0,0,"Test",2' HANG SILENT \
    '+COPS: 0,0,"Test",8' '+COPS: 0,0,"Test"' offline busy; do
    boot_sim 900
    lw_net down up
    /usr/sbin/lw-fallback edge
    state_set cycles=89 reboots=3 class=hang passive=0
    echo '+COPS: 0,0,"Test",7' >"$T/at/AT_COPS_"
    : >"$T/reboot-runs"
    runs 1
    lw_expect_eq "$(reboot_runs)" "" "hold before $answer"
    case $answer in
        offline) lw_net down down ;;
        busy)
            flock /tmp/lw-at.lock sh -c ': >"$1"; sleep 20' sh "$T/at-held" &
            holder=$!
            sleep 1
            [ -e "$T/at-held" ] || lw_fail "AT lock fixture did not start"
            ;;
        *) echo "$answer" >"$T/at/AT_COPS_" ;;
    esac
    runs 1
    lw_expect_eq "$(reboot_runs)" "$run" "due restart when LTE is gone: $answer"
    if [ "$answer" = busy ]; then kill "$holder" 2>/dev/null || :; fi
done
# the 72 cycles of online LTE are consecutive: an offline cycle starts the count again
boot_sim 900
/usr/sbin/lw-fallback edge
state_set cycles=10 reboots=3 class=hang passive=0
printf 'edge_boot=1\nedge_cycles=70\n' >/tmp/wwan-recover.run
echo '+COPS: 0,0,"Test",7' >"$T/at/AT_COPS_"
lw_net down down
runs 1
lw_net down up
runs 2
lw_expect_eq "$(mode_now)" edge "an offline cycle restarts the count of 72"
# a lock held for a moment (lw-notify's SMS count) is waited for, not a restart
boot_sim 900
lw_net down up
/usr/sbin/lw-fallback edge
state_set cycles=89 reboots=3 class=hang passive=0
echo '+COPS: 0,0,"Test",7' >"$T/at/AT_COPS_"
: >"$T/reboot-runs"
flock /tmp/lw-at.lock sh -c ': >"$1"; sleep 5' sh "$T/at-brief" &
holder=$!
while [ ! -e "$T/at-brief" ]; do sleep 1; done
runs 1
wait "$holder" || :
lw_expect_eq "$(reboot_runs)" "" "a brief AT lock holds nothing"
boot_sim 900
lw_net down up
/usr/sbin/lw-fallback edge
state_set cycles=90 reboots=6 class=hang passive=1
for pair in 0:2g 1:2g 2:3g 3:2g 4:3g 5:3g 6:3g 7:lte 8:unknown; do
    printf '+COPS: 0,2,"00101",%s\n' "${pair%%:*}" >"$T/at/AT_COPS_"
    runs 1
    lw_expect_grep /tmp/lw-link.status "^radio=${pair#*:}$"
done
check_format
echo ok

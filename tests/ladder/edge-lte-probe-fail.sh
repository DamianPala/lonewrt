# R22c and R49j: an early probe respects the reservation on both switches and
# neither a SIM error nor operator DNS changes the saved ladder class or cap.
. /fw/tests/ladder/ladder.inc

reserve() {
    mkdir -p /var/run/lw-linkwatch
    echo "$(($(cut -d. -f1 "$T/uptime") + 30))" >/var/run/lw-linkwatch/v4reserve
}

for condition in account sim; do
    boot_sim 900
    : >"$T/syslog"
    : >"$T/reboot-runs"
    lw_net down up
    lw_dns down down
    echo READY >"$T/modem/cpin"
    case $condition in
        account) lw_dns up down; echo 4 >"$T/net/txbump" ;;
        sim) echo 'SIM PIN' >"$T/modem/cpin" ;;
    esac
    /usr/sbin/lw-fallback edge
    state_set cycles=89 reboots=3 class=hang passive=0
    printf 'edge_boot=1\nedge_cycles=71\n' >/tmp/wwan-recover.run
    echo '+COPS: 0,0,"Test Operator",7' >"$T/at/AT_COPS_"
    reserve
    runs 1
    lw_expect_eq "$(wr_at 'LTE probe waits')" 90 "reservation holds early probe"
    runs 1
    lw_expect_eq "$(wr_at 'LTE probe: ')" 91 "early probe after reservation"
    runs 1
    lw_expect_eq "$(state_get class)" hang "$condition: the offline probe cannot change class"
    reserve
    runs 1
    lw_expect_eq "$(wr_at 'EDGE back waits')" 93 "reservation holds return"
    lw_expect_eq "$(state_get class)" hang "$condition: waiting for the return cannot change class"
    runs 1
    lw_expect_eq "$(wr_at 'EDGE back: ')" 94 "returns after reservation"
    runs 1
    lw_expect_eq "$(mode_now)" edge "working automatic mode restored"
    lw_expect_eq "$(state_get reboots)" 3 "no restart cascade"
    lw_expect_eq "$(state_get passive)" 0 "limit remains six"
    lw_expect_eq "$(state_get class)" hang "class unchanged"
    check_format
done
echo ok

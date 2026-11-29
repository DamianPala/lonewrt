. /fw/tests/quality/helpers.inc
slow
for reason in 'band outside skip list' 'no baseline mask' 'modem not registered'; do
    case $reason in
        band*) echo '41 60001 20' >"$T/cell" ;;
        no*) echo '42 60001 3' >"$T/cell"
            uci delete lonewrt.modem.bands
            uci delete lonewrt.modem.quality_skip ;;
        modem*) echo '43 60001 3' >"$T/cell"
            uci set lonewrt.modem.bands=3,20
            uci set lonewrt.modem.quality_skip=3
            echo 2 >"$T/reg" ;;
    esac
    run 8
    run 8
    lw_expect_eq "$(logs "$reason")" 1 "throttled across restart"
    lw_uptime_add 3600
    run 2
    lw_expect_eq "$(logs "$reason")" 2 "new hour"
    lw_uptime_add 7200
done
moves 0
echo ok

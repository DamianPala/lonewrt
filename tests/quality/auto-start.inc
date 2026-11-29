. /fw/tests/quality/auto.inc
auto_run 1140
has_record
case $1 in
    off | bad)
        uci set "lonewrt.modem.quality=$1"
        uci set lonewrt.modem.bands=20,28
        uci set lonewrt.modem.quality_skip=20
        auto_run 1210
        no_record
        lw_expect_eq "$(baseline | wc -l)" 1 'saved baseline takes precedence'
        check_log 'invalid lonewrt.modem.quality' "$([ "$1" = bad ] && echo 1 || echo 0)"
        grep -qx 'service delete lw-quality worker' "$T/procd-delete"
        ;;
    unknown)
        touch "$T/unknown"
        auto_run 1700
        has_record
        [ "$(tail -n 1 "$T/ping-calls" | cut -d' ' -f1)" -lt 1140 ]
        rm "$T/unknown"
        auto_run 1760
        no_record
        lw_expect_eq "$(baseline | wc -l)" 1 'restore after unknown startup reads'
        ;;
    config)
        uci set lonewrt.modem.bands=20,28
        auto_run 1210
        no_record
        lw_expect_eq "$(baseline | wc -l)" 1 'saved baseline takes precedence'
        ;;
esac
echo ok

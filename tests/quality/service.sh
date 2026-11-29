. /fw/tests/quality/helpers.inc
test -s /usr/lib/lw/quality.sh
test -s /usr/sbin/lw-quality
forbidden='lw_bands_(set|write)|AT\+ZNLOCKBAND='
forbidden="$forbidden|(^|[^[:alnum:]_])(ifup|ifdown|reboot|uqmi)([^[:alnum:]_]|$)"
if grep -nE "$forbidden" \
    /usr/lib/lw/quality.sh /usr/sbin/lw-quality /etc/init.d/lw-quality; then
    lw_fail "forbidden calls in service"
fi
. /fw/tests/quality/procd.inc
for mode in observe auto; do
    uci set "lonewrt.modem.quality=$mode"
    : >"$T/procd"
    start_service
    grep -qx "command /usr/sbin/lw-quality run $mode 80004 3" "$T/procd"
    grep -qx 'respawn 3600 5 0' "$T/procd"
done
# Respawns reuse the exact mode, mask and skip list procd received at start.
uci set lonewrt.modem.quality=bad
uci set lonewrt.modem.bands=20,28
uci set lonewrt.modem.quality_skip=20
slow
LW_QUALITY_PASSES=2 run_configured
LW_QUALITY_PASSES=2 run_configured
moves 1
[ "$(logs 'invalid lonewrt.modem.quality')" = 0 ] || lw_fail "respawn revalidated settings"
echo ok

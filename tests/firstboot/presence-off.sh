# First start of the presence recorder with presence off (SPEC R7, R83, R84): no cron line and no data
# directories, the init script still enabled (a switch turned on later has its stop action), and the
# same with no lw_state file at all.
# shellcheck source=tests/firstboot/fb-lib
. /fw/tests/firstboot/fb-lib
fb_prepare generic
: >/etc/config/lw_state
uci set lw_state.settings=settings
uci set lw_state.settings.presence=0
uci commit lw_state
fb_uci_defaults ./zz-lw-presence
lw_expect_eq "$(grep -c 'lw-presence' /etc/crontabs/root || :)" 0 "no cron line with presence 0"
[ ! -e /etc/lw-presence ] || lw_fail "a flash directory with presence 0"
ls /etc/rc.d/ | grep -q 'lw-presence$' || lw_fail "the init script is not enabled with presence 0"

# no lw_state at all (an image without the settings file): nothing happens
rm -f /etc/config/lw_state
fb_uci_defaults ./zz-lw-presence
lw_expect_eq "$(grep -c 'lw-presence' /etc/crontabs/root || :)" 0 "no cron line without settings"
echo ok

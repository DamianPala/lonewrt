# First start of the presence recorder (SPEC R7, R83, R84): zz-lw-presence adds the cron line
# `1-59/5 * * * * /usr/sbin/lw-presence sample` and the data directories only when
# lw_state.settings.presence is 1, enables the init script either way, and a second run changes
# nothing (presence-off.sh has the other half). The switch is stored by zz-lw-config; the fixture sets it.
# shellcheck source=tests/firstboot/fb-lib
. /fw/tests/firstboot/fb-lib
LINE='1-59/5 * * * * /usr/sbin/lw-presence sample'

# the lines of the image's own crontab are kept, whatever the switch says
fb_prepare generic
others=$(grep -vc 'lw-presence' /etc/crontabs/root)
[ "$others" -ge 1 ] || lw_fail "the image's crontab has no other lines: $(cat /etc/crontabs/root)"

# presence 1: the line once, the directories 0700, the stop link
: >/etc/config/lw_state
uci set lw_state.settings=settings
uci set lw_state.settings.presence=1
uci commit lw_state
fb_uci_defaults ./zz-lw-presence
lw_expect_eq "$(grep 'lw-presence' /etc/crontabs/root)" "$LINE" "the cron line with presence 1"
lw_expect_eq "$(grep -vc 'lw-presence' /etc/crontabs/root)" "$others" "the other cron lines"
lw_expect_eq "$(ls -ld /etc/lw-presence | cut -c1-10)" drwx------ "the flash directory"
lw_expect_eq "$(ls -ld /tmp/lw-presence | cut -c1-10)" drwx------ "the RAM directory"
ls /etc/rc.d/ | grep -q 'lw-presence$' || lw_fail "the init script is not enabled: $(ls /etc/rc.d)"
# a second run: the same
fb_uci_defaults ./zz-lw-presence
lw_expect_eq "$(grep -c 'lw-presence' /etc/crontabs/root)" 1 "the cron line after a second run"

echo ok

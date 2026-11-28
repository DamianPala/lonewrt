# First boot, the stored settings of R84d (D261, D262), the profile with PRESENCE='on' and
# BOT_LANG='pl' and BOT_THEME='dark': a fresh router takes them, the alerts start off, and values a flash that keeps
# settings brings stay as the router had them (tests/firstboot/state.sh has the generic profile).
# shellcheck source=tests/firstboot/fb-lib
. /fw/tests/firstboot/fb-lib

state_expect() {
    fb_expect lw_state.settings.presence "$1"
    fb_expect lw_state.settings.lang "$2"
    fb_expect lw_state.settings.alert_arrived "$3"
    fb_expect lw_state.settings.alert_empty "$4"
    fb_expect lw_state.settings.theme "$5"
}

fb_prepare fake-full
fb_uci_defaults
state_expect 1 pl 0 0 dark
lw_expect_eq "$(find /etc/config/lw_state -perm 600)" /etc/config/lw_state "mode of /etc/config/lw_state"

# the router's own values win over the profile's, in both directions
rm -f /etc/config/lw_state
(umask 077 && : >/etc/config/lw_state)
uci set lw_state.settings=settings
uci set lw_state.settings.presence=0
uci set lw_state.settings.lang=en
uci set lw_state.settings.alert_arrived=0
uci set lw_state.settings.alert_empty=1
uci set lw_state.settings.theme=light
uci commit lw_state
fb_uci_defaults
state_expect 0 en 0 1 light
echo ok

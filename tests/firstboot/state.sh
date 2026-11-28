# First boot, the stored settings of R84d (D261, D262), generic profile: /etc/config/lw_state gets the
# presence switch from PRESENCE, the chat's language from BOT_LANG, the theme of the pictures from
# BOT_THEME (D327) and both presence alerts off, each
# only while it is absent, so a flash that keeps settings keeps the router's values and a first start
# without the file (-n, a button reset, an update from 0.7.0) takes the profile's. The file is private
# to root and on the keep list of sysupgrade. tests/firstboot/state-full.sh has the profile with
# presence on and Polish.
# shellcheck source=tests/firstboot/fb-lib
. /fw/tests/firstboot/fb-lib

# state_expect PRESENCE LANG ARRIVED EMPTY [THEME]
state_expect() {
    fb_expect lw_state.settings.presence "$1"
    fb_expect lw_state.settings.lang "$2"
    fb_expect lw_state.settings.alert_arrived "$3"
    fb_expect lw_state.settings.alert_empty "$4"
    fb_expect lw_state.settings.theme "${5:-light}"
}
# kept_file OPTION=VALUE...: the file a flash that keeps settings brings, with these options
kept_file() {
    rm -f /etc/config/lw_state
    (umask 077 && : >/etc/config/lw_state)
    uci set lw_state.settings=settings
    for kv in "$@"; do uci set "lw_state.settings.$kv"; done
    uci commit lw_state
}

# --- a fresh router: presence off, English, both alerts off, the file private to root
fb_prepare generic
[ ! -e /etc/config/lw_state ] || lw_fail "lw_state exists before the first start"
fb_uci_defaults
state_expect 0 en 0 0
fb_expect lw_state.settings settings
lw_expect_eq "$(find /etc/config/lw_state -perm 600)" /etc/config/lw_state "mode of /etc/config/lw_state"
# R8a: a second run changes nothing
first=$(fb_state)
fb_uci_defaults
lw_expect_eq "$(fb_state)" "$first" "state after a second uci-defaults run"

# --- a flash that keeps settings: the router's values stay, whatever the profile says
kept_file presence=1 lang=pl alert_arrived=1 alert_empty=1 theme=dark
fb_uci_defaults
state_expect 1 pl 1 1 dark
lw_expect_eq "$(find /etc/config/lw_state -perm 600)" /etc/config/lw_state "mode of the kept file"

# --- a kept file that lacks some options: the missing ones come from the profile, the others stay
kept_file lang=pl
fb_uci_defaults
state_expect 0 pl 0 0
kept_file alert_empty=1 presence=1
fb_uci_defaults
state_expect 1 en 0 1

# --- a file that was made and holds nothing: the profile's values
rm -f /etc/config/lw_state
(umask 077 && : >/etc/config/lw_state)
fb_uci_defaults
state_expect 0 en 0 0

# --- the file is gone (sysupgrade -n, a button reset, an update from 0.7.0): the profile's values again
rm -f /etc/config/lw_state
fb_uci_defaults
state_expect 0 en 0 0

# --- sysupgrade keeps the file (R84d)
grep -qx '/etc/config/lw_state' /lib/upgrade/keep.d/lw-state || lw_fail "lw_state is not on the keep list"
echo ok

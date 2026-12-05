# The program behind Status > Tailscale, /usr/libexec/lw-tailscale-action (SPEC R115 to R115e, R109d, D392,
# D401, D405): `state` for every state of Tailscale, `link` for the links it accepts and refuses and for a
# timeout, and `signout` for every way a request can come (LAN and wg0 pass, Tailscale, an unplaced
# address, no address and a failing lookup do not) and every way the logout can end. The tailscale CLI,
# and `ip route get` (tests/stubs/ip, routes in $T/net/routes), are stand-ins; the service, lw-tailscale,
# is the image's own. All addresses and names are made up.
# shellcheck source=tests/tailscale/ts.inc
. /fw/tests/tailscale/ts.inc
ts_setup

ACT=/usr/libexec/lw-tailscale-action
LINK=https://login.tailscale.com/a/ABCDEF0123456789
export LW_TS_ACTION_WAIT=1 LW_TS_ACTION_CALL=1 LW_TS_ACTION_SETTLE_CALL=1 LW_TS_ACTION_LOGOUT=1

# act ARGS...: the program's stdout in $OUT, its exit code in $RC, its stderr in $ERR (no CGI environment)
act() {
    RC=0
    OUT=$(env -u REMOTE_ADDR -u SERVER_ADDR "$ACT" "$@" 2>"$T/act.err") || RC=$?
    ERR=$(cat "$T/act.err")
}
# from_addr REMOTE SERVER ARGS...: the same with the CGI environment of a request from REMOTE to SERVER
from_addr() {
    _fa_r=$1 _fa_s=$2
    shift 2
    RC=0
    OUT=$(REMOTE_ADDR=$_fa_r SERVER_ADDR=$_fa_s "$ACT" "$@" 2>"$T/act.err") || RC=$?
    ERR=$(cat "$T/act.err")
}
jv() { printf '%s\n' "$OUT" | jsonfilter -e "$1"; }
# code OK CODE WHAT: the reply is one line of JSON with this flag and code, exit 0
expect_reply() {
    lw_expect_eq "$RC" 0 "$3: exit"
    lw_expect_eq "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')" 1 "$3: one line"
    lw_expect_eq "$(jv '@.ok')$(jv '@.code')" "$1$2" "$3"
}
# routes: what `ip route get` answers (tests/stubs/ip): lines of ADDRESS DEVICE
routes() { printf '%s\n' "$@" >"$T/net/routes"; }
lw_expect_contains() { case $1 in *"$2"*) ;; *) lw_fail "${3:-value}: '$2' not in '$1'" ;; esac; }
expect_not_in() { case $1 in *"$2"*) lw_fail "'$2' is in '$1'" ;; esac; }
ncalls() { if [ -f "$D/calls" ]; then grep -c "^$1\( \|\$\)" "$D/calls" || :; else echo 0; fi; }
lw_expect_calls() { lw_expect_eq "$(ncalls "$1")" "$2" "$3"; }

routes '192.168.5.10 br-lan' '10.77.0.9 wg0' '100.64.0.9 tailscale0' 'fd00:5::10 br-lan' 'fd7a:115c:a1e0::9 tailscale0' \
    '192.0.2.77 wwan0' '10.77.0.10 lo'
uci set network.lan=interface
uci set network.lan.device=br-lan
uci set network.lan.ipaddr=192.168.5.1
uci commit network

# --- calls the page never makes ------------------------------------------------------------------------
for args in '' 'status' 'state now' 'link x' 'signout confirm' 'STATE'; do
    # shellcheck disable=SC2086
    act $args
    lw_expect_eq "$RC" 2 "usage exit of '$args'"
    lw_expect_eq "$OUT" "" "usage: nothing on stdout for '$args'"
    lw_expect_contains "$ERR" "usage: lw-tailscale-action" "usage line for '$args'"
done

# --- state: every state of Tailscale (R115, R115a to R115c) -----------------------------------------------
: >"$T/ref"
ts_down
act state
expect_reply true unavailable "no daemon"
ts_backend Starting
act state
expect_reply true unavailable "starting"
ts_backend Stopped
act state
expect_reply true unavailable "stopped"
ts_backend NeedsMachineAuth
act state
expect_reply true unavailable "waiting for the admin's approval"
: >"$D/hang"
ts_backend Running
act state
expect_reply true unavailable "a daemon that does not answer"
rm -f "$D/hang"
ts_backend NeedsLogin
echo https://login.tailscale.com/a/READSHOULDNOTSHOW >"$D/authurl"
act state
expect_reply true not_added "not added"
lw_expect_eq "$OUT" '{"ok":true,"code":"not_added"}' "not added: no field, no link (R115b, R65f)"
rm -f "$D/authurl"

# an added router with everything Tailscale gives (R115a)
ts_added 1900000000
echo 'fd7a:115c:a1e0::1 100.64.0.5' >"$D/ips"
from_addr 192.168.5.10 192.168.5.1 state
expect_reply true added "added"
lw_expect_eq "$(jv '@.name')" rtr "name: the short name of the MagicDNS name"
lw_expect_eq "$(jv '@.ip')" 100.64.0.5 "the Tailscale IPv4 address, not the IPv6 one"
lw_expect_eq "$(jv '@.account')" owner@example.com "account"
lw_expect_eq "$(jv '@.expiry')" "$(ts_iso 1900000000)" "the date of the end of the sign-in"
lw_expect_eq "$(jv '@.expiry_off')" false "key expiry on"
lw_expect_eq "$(jv '@.now')" "$BASE" "the router's time with an NTP-set clock"
lw_expect_eq "$(jv '@.path')" lan "the way of this request"
lw_expect_eq "$(jv '@.lan_ip')" 192.168.5.1 "the LAN address, for the text of an unknown way"
# no NTP: the router does not know the day (R115a)
rm -f "$T/ntp"
from_addr 192.168.5.10 192.168.5.1 state
lw_expect_eq "$(jv '@.now')" 0 "no NTP: now is 0"
: >"$T/ntp"
# key expiry off: no date, and Go's zero time is no date either
ts_added
from_addr 192.168.5.10 192.168.5.1 state
lw_expect_eq "$(jv '@.expiry_off') $(jv '@.expiry')" "true " "key expiry off"
echo 0001-01-01T00:00:00Z >"$D/keyexpiry"
from_addr 192.168.5.10 192.168.5.1 state
lw_expect_eq "$(jv '@.expiry_off') $(jv '@.expiry')" "true " "the zero time is key expiry off"
echo 'next week' >"$D/keyexpiry"
from_addr 192.168.5.10 192.168.5.1 state
lw_expect_eq "$(jv '@.expiry_off') [$(jv '@.expiry')]" "false []" "a date that is none: unknown, not never"
# values Tailscale does not give are empty strings
ts_added
rm -f "$D/dnsname" "$D/ips" "$D/tailnet"
from_addr 192.168.5.10 192.168.5.1 state
expect_reply true added "an added router without name, address and account"
lw_expect_eq "[$(jv '@.name')][$(jv '@.ip')][$(jv '@.account')]" "[][][]" "empty strings"
# hostile values keep the reply one valid JSON document of plain characters (the page shows them as text)
ts_added
# (the stand-in prints these files into its JSON as they are, so the quote and the backslash are escaped here)
printf '%s\n' '<img src=x onerror=1>\"\\x.tail1.ts.net.' >"$D/dnsname"
printf '%s\n' 'a\"b\\c<d>@example.com' >"$D/tailnet"
from_addr 192.168.5.10 192.168.5.1 state
expect_reply true added "hostile name and account"
lw_expect_eq "$(jv '@.name')" imgsrcxonerror1x "the name keeps letters, digits and hyphens"
lw_expect_eq "$(jv '@.account')" abcd@example.com "the account keeps its plain characters"
# without a CGI environment the way is unknown
act state
lw_expect_eq "$(jv '@.path')" unknown "no client address: the way is unknown"
# a read only reads: nothing on flash changed (R109d), no syslog line, no link
lw_expect_eq "$(find /etc /overlay -newer "$T/ref" -type f 2>/dev/null | grep -v '^/etc/tailscale/\|^/etc/config/\|^/etc/passwd\|^/etc/shadow' | tr '\n' ' ')" "" \
    "state writes nothing"
lw_expect_no_grep "$T/syslog" "lw-tailscale-action"

# --- link: R115b, D405 ------------------------------------------------------------------------------------
ts_backend NeedsLogin
echo url >"$D/up-mode"
echo "$LINK" >"$D/up-url"
: >"$T/syslog"
act link
expect_reply true link "a link of Tailscale"
lw_expect_eq "$(jv '@.url')" "$LINK" "the link"
lw_expect_no_grep "$T/syslog" "ABCDEF0123456789"
lw_expect_no_grep "$T/syslog" "https://"
# every request asks Tailscale again (D140)
rm -f "$D/calls" "$D/authurl"
act link
act link
lw_expect_calls up 2 "two links asked for"
# an ended router (removed in the admin page) is not added: it gets a link
# the bot's own words: a router that is added never gets one (D158, D405), and Tailscale is not asked
ts_added
rm -f "$D/calls"
act link
expect_reply false added "an added router"
lw_expect_calls up 0 "no up for an added router"
expect_not_in "" "http"
for st in Starting Stopped; do
    ts_backend "$st"
    act link
    expect_reply false unavailable "link while $st"
done
ts_down
act link
expect_reply false unavailable "link with no daemon"
lw_expect_calls up 0 "no up while Tailscale is unavailable"
# a router that is not added and gives no link: the bot's own `link` says so (exit 3)
ts_backend NeedsLogin
echo noanswer >"$D/up-mode"
rm -f "$D/authurl"
act link
expect_reply false no_link "no link from Tailscale"

# the links the program accepts and the ones it refuses, with the service's `link` replaced by a script
# that prints what the test says
cat >"$T/fake-link" <<'EOF'
#!/bin/sh
cat "$LW_TEST/fake-url"
exit "$(cat "$LW_TEST/fake-rc" 2>/dev/null || echo 0)"
EOF
chmod +x "$T/fake-link"
export LW_TS_BIN=$T/fake-link
ts_backend NeedsLogin
try_link() {
    printf '%s\n' "$1" >"$T/fake-url"
    act link
}
for url in 'https://login.tailscale.com/a/abc123' 'https://tailscale.com/a/abc' 'https://login.TAILSCALE.com/a/abc?x=1&y=2#z' \
    'https://a.b.tailscale.com/a/abc%20def'; do
    try_link "$url"
    expect_reply true link "accepted: $url"
    lw_expect_eq "$(jv '@.url')" "$url" "the same link back: $url"
done
for url in 'https://login.example.invalid/a/x' 'http://login.tailscale.com/a/x' 'login.tailscale.com/a/x' \
    'https://tailscale.com.example.invalid/a/x' 'https://evil-tailscale.com/a/x' 'https://eviltailscale.com/a/x' \
    'https://login.tailscale.com@example.invalid/a/x' 'https://example.invalid/login.tailscale.com/a/x' \
    'https://login.tailscale.com:8443/a/x' 'https://.tailscale.com/a/x' 'https://a..tailscale.com/a/x' \
    'https://login.tailscale.com./a/x' 'javascript:alert(1)' 'ftp://login.tailscale.com/a/x' \
    'https://login.tailscale.com/a/x"onclick="1' "https://login.tailscale.com/a/x'y" 'https://login.tailscale.com/a/<x>' \
    'https://login.tailscale.com/a/x\y' 'https://' 'https:///a/x' '' \
    'https://example.invalid?.tailscale.com' 'https://example.invalid#.tailscale.com' 'https://x@login.tailscale.com/a/x'; do
    try_link "$url"
    expect_reply false refused_link "refused: $url"
    expect_not_in "" "tailscale.com"
done
# a link of two lines: the first line is the link
printf '%s\nhttps://example.invalid/\n' "$LINK" >"$T/fake-url"
act link
lw_expect_eq "$(jv '@.url')" "$LINK" "only the first line"
# a service that fails: no link
echo 3 >"$T/fake-rc"
try_link "$LINK"
expect_reply false no_link "the service gave no link (exit 3)"
echo 2 >"$T/fake-rc"
act link
expect_reply false added "the service says the router is added (exit 2)"
rm -f "$T/fake-rc"
# a service that does not answer in time: the timeout code (R115b)
cat >"$T/fake-link" <<'EOF'
#!/bin/sh
exec sleep 3600
EOF
LW_TS_ACTION_LINK=1 act link
expect_reply false timeout "a service that hangs"
unset LW_TS_BIN
/bin/sleep 1
lw_expect_eq "$(pgrep -f 'fake-link|sleep 3600' | wc -l | tr -d ' ')" 0 "no process left behind"

# a second request while one runs: busy (the lock), and the first one still finishes
cat >"$T/fake-link" <<'EOF'
#!/bin/sh
/bin/sleep 3
echo "https://login.tailscale.com/a/SLOW"
EOF
export LW_TS_BIN=$T/fake-link
(LW_TS_ACTION_WAIT=10 "$ACT" link >"$T/first.out" 2>&1) &
/bin/sleep 1
act link
expect_reply false busy "a link request while one runs"
wait
lw_expect_eq "$(jsonfilter -i "$T/first.out" -e '@.url')" https://login.tailscale.com/a/SLOW "the first request still got its link"
unset LW_TS_BIN

# --- signout: the way of the request (R115d, D392) ----------------------------------------------------------
# fresh added router before each case
fresh() {
    ts_added "$(($BASE + 90 * 86400))"
    rm -f "$D/calls" "$D/logout-mode"
    : >"$T/syslog"
}
# refused WHY ADDR SERVER: the router stays added, nothing was run, the reply says why
refused() {
    fresh
    from_addr "$2" "$3" signout
    expect_reply false "$1" "refused for $2/$3"
    lw_expect_calls logout 0 "no logout for $2/$3"
    lw_expect_eq "$(cat "$D/backend")" Running "still added after $2/$3"
}
# accepted ADDR SERVER: not added afterwards
accepted() {
    fresh
    from_addr "$1" "$2" signout
    expect_reply true signed_out "signed out from $1/$2"
    lw_expect_calls logout 1 "one logout from $1/$2"
    lw_expect_eq "$(cat "$D/backend")" NeedsLogin "not added after $1/$2"
}
accepted 192.168.5.10 192.168.5.1
accepted 10.77.0.9 192.168.5.1
accepted fd00:5::10 fd00:5::1
accepted ::ffff:192.168.5.10 ::ffff:192.168.5.1
accepted 192.168.5.10 ''
refused path_tailscale 100.64.0.9 192.168.5.1
refused path_tailscale fd7a:115c:a1e0::9 fd7a:115c:a1e0::1
refused path_tailscale 100.64.0.9 ''
refused path_unknown 203.0.113.5 192.168.5.1
refused path_unknown 192.0.2.77 192.168.5.1
refused path_unknown 10.77.0.10 192.168.5.1
refused path_unknown fd00:5::99 fd00:5::1
refused path_unknown '' 192.168.5.1
refused path_unknown '192.168.5.10; reboot' 192.168.5.1
refused path_unknown '-6' 192.168.5.1
refused path_unknown 'br-lan' 192.168.5.1
refused path_unknown 192.168.5.10 'fd00:5::1'
refused path_unknown 192.168.5.10 '$(reboot)'
refused path_unknown ':::' ''
refused path_unknown '1.2.3' ''
# no CGI environment at all
fresh
act signout
expect_reply false path_unknown "no REMOTE_ADDR"
lw_expect_calls logout 0 "no logout without an address"
# the lookup fails: the stand-in prints a route and exits 2
: >"$T/net/route-error"
refused path_unknown 192.168.5.10 192.168.5.1
refused path_unknown 10.77.0.9 192.168.5.1
rm -f "$T/net/route-error"
# a router with no routes file at all answers wwan0 for every address: unknown, never a pass
rm -f "$T/net/routes"
refused path_unknown 192.168.5.10 192.168.5.1
routes '192.168.5.10 br-lan' '10.77.0.9 wg0' '100.64.0.9 tailscale0' 'fd00:5::10 br-lan' 'fd7a:115c:a1e0::9 tailscale0'
# the refusals are logged, without an address
fresh
from_addr 100.64.0.9 192.168.5.1 signout
lw_expect_contains "$(cat "$T/syslog")" "lw-tailscale-action: sign-out refused: the request came over Tailscale" "the refusal in syslog"
lw_expect_no_grep "$T/syslog" "100.64.0.9"
# a LAN bridge under another name
uci set network.lan.device=br-home
uci commit network
routes '192.168.5.10 br-home' '192.168.5.11 br-lan'
accepted 192.168.5.10 192.168.5.1
refused path_unknown 192.168.5.11 192.168.5.1
uci set network.lan.device=br-lan
uci commit network
routes '192.168.5.10 br-lan' '10.77.0.9 wg0' '100.64.0.9 tailscale0'

# --- signout: how the logout ends (R115e) -------------------------------------------------------------------
# a router that is already not added: success with its own code, no logout
ts_backend NeedsLogin
rm -f "$D/calls"
from_addr 192.168.5.10 192.168.5.1 signout
expect_reply true already "already signed out"
lw_expect_calls logout 0 "no logout for a router that is not added"
# Tailscale is starting or stopped: the sign-out could not be confirmed, nothing was run
for st in Starting Stopped; do
    ts_backend "$st"
    from_addr 192.168.5.10 192.168.5.1 signout
    expect_reply false unconfirmed "sign-out while $st"
    lw_expect_calls logout 0 "no logout while $st"
done
ts_down
from_addr 192.168.5.10 192.168.5.1 signout
expect_reply false unconfirmed "sign-out with no daemon"
# the logout leaves Tailscale Stopped: that is no sign-out (R115e); it waits for the state to settle and says so
fresh
echo stopped >"$D/logout-mode"
from_addr 192.168.5.10 192.168.5.1 signout
expect_reply false unconfirmed "Stopped after the logout is not a success"
lw_expect_calls logout 1 "the logout ran once"
# the logout fails and the router is still added
fresh
echo fail >"$D/logout-mode"
from_addr 192.168.5.10 192.168.5.1 signout
expect_reply false still_added "the logout failed, the router is still added"
# the logout does not return in time and the router is not added: the state is read again (R115e)
fresh
echo done-hang >"$D/logout-mode"
from_addr 192.168.5.10 192.168.5.1 signout
expect_reply true signed_out "a timeout of the logout re-reads the state and finds NeedsLogin"
# the logout hangs and nothing changed: still added
fresh
echo hang >"$D/logout-mode"
from_addr 192.168.5.10 192.168.5.1 signout
expect_reply false still_added "a hung logout that changed nothing"
# the daemon goes away after the logout
fresh
echo none-after >"$D/logout-mode"
from_addr 192.168.5.10 192.168.5.1 signout
expect_reply false unconfirmed "no state after the logout"
/bin/sleep 1
lw_expect_eq "$(pgrep -f 'sleep 3600' | wc -l | tr -d ' ')" 0 "no hung process left behind"
# no `Running` on the way: the sign-out is only what Tailscale reports (a wait in the state `Starting` ends in NeedsLogin)
fresh
cat >"$T/on-sleep" <<'EOF'
#!/bin/sh
echo NeedsLogin >"$LW_TEST/ts/backend"
EOF
chmod +x "$T/on-sleep"
echo stopped >"$D/logout-mode"
from_addr 192.168.5.10 192.168.5.1 signout
expect_reply true signed_out "Stopped, then NeedsLogin within the wait"
rm -f "$T/on-sleep"

# --- what a sign-out leaves alone (R115e, R66a, R64) ------------------------------------------------------------
fresh
mkdir -p "$SENT"
echo accepted >"$SENT/key-used"
echo in >"$SENT/signin"
ts_once
uci -q export network >"$T/network.before"
uci -q export firewall >"$T/firewall.before" || :
cp -a /etc/tailscale "$T/ts-files.before"
rm -f "$D/calls"
from_addr 192.168.5.10 192.168.5.1 signout
expect_reply true signed_out "sign-out of a router added with a key"
lw_expect_eq "$(ts_calls)" "logout" "only the logout reached Tailscale: no set, no up"
lw_expect_eq "$(uci -q export network)" "$(cat "$T/network.before")" "uci network as it was"
lw_expect_eq "$(cat "$SENT/key-used")" accepted "the used-key record stays (R66a)"
ts_once
lw_expect_eq "$(ts_count up)" 0 "the service does not sign in again with a key"
lw_expect_eq "$(ts_st state)" ended "the service sees the router as ended (R68a)"
lw_expect_eq "$(ts_due)" expired "and the expired message is due, once (R115f)"
lw_expect_no_grep "$T/syslog" "http"
echo ok

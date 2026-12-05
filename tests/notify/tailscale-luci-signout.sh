# R115f, R68a, D399, R72a: after a sign-out on the LuCI page (Status > Tailscale) the chat gets the expired
# message with a new sign-in link once, as after a removal in the admin page; when the router is added again
# before the message goes, it does not go; when Tailscale gives no link it goes without one and says to send
# /tailscale. The image's own parts all run here: the page's program (lw-tailscale-action) signs the router
# out over a LAN address, the service (lw-tailscale) reads Tailscale's state, the bot sends what is due; only
# the tailscale CLI (tests/tailscale/stubs), the route lookup and Telegram are stand-ins. No dictionary key
# is new: the text is the one of R68a.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/tailscale/ts.inc
. /fw/tests/tailscale/ts.inc
notify_setup ''
ts_world
# the stand-in service of the notify tests is first in PATH; this test runs the image's own
ts_once() { /usr/sbin/lw-tailscale once; }
ts_due() { /usr/sbin/lw-tailscale due | tr '\n' ' ' | sed 's/ $//'; }
# the bot and the service share the test clock; a tailscale image has another keyboard (R37e)
kb_mark

LINK=https://login.tailscale.com/a/RELINK01
NOLINK='Send /tailscale for a link.'
ACT=/usr/libexec/lw-tailscale-action

# luci_signout: the sign-out of the page, from a LAN address; the reply must be a success
luci_signout() {
    printf '%s\n' '192.168.5.10 br-lan' >"$T/net/routes"
    _ls=$(REMOTE_ADDR=192.168.5.10 SERVER_ADDR=192.168.5.1 LW_TS_ACTION_WAIT=1 LW_TS_ACTION_CALL=1 "$ACT" signout)
    rm -f "$T/net/routes"
    lw_expect_eq "$_ls" '{"ok":true,"code":"signed_out"}' "the sign-out of the page"
}
# sign_in: the owner signed the router in (or in again)
sign_in() { ts_added "$(($(cat "$T/wall") + 90 * 86400))"; ts_once; }
expired_sent() { grep -l 'no longer in Tailscale' "$G"/sent/*.text 2>/dev/null | wc -l | tr -d ' '; }

# --- the router is added and the chat knows (the added message is sent once)
echo url >"$D/up-mode"
echo "$LINK" >"$D/up-url"
sign_in
lw_expect_eq "$(ts_due)" added "due after the sign-in"
pass
expect_sent 1
case $(last_text) in '✅ <b>Added to Tailscale as rtr</b>'*) ;; *) lw_fail "added message: $(last_text)" ;; esac
lw_expect_eq "$(ts_due)" "" "nothing due once the added message went"

# --- a sign-out on the page: the expired message with a new link, once (R115f, R68a)
luci_signout
ts_once
lw_expect_eq "$(ts_due)" expired "due after the sign-out of the page"
pass
expect_sent 2
lw_expect_eq "$(last_text)" "🔴 <b>This router is no longer in Tailscale</b> (the sign-in ended, or it was removed)
Sign in again to get access back:
$LINK
Only for the person who manages this router: whoever signs in first gets access." "expired message with a new link"
passes 3
ts_once
passes 2
expect_sent 2
lw_expect_eq "$(ts_due)" "" "nothing due after the expired message went"
lw_expect_eq "$(expired_sent)" 1 "the expired message went once"

# --- signed in again after it: the added message once more, and the next sign-out gets its own expired message
sign_in
pass
expect_sent 3
case $(last_text) in '✅ <b>Added to Tailscale as rtr</b>'*) ;; *) lw_fail "added again: $(last_text)" ;; esac
luci_signout
ts_once
pass
expect_sent 4
lw_expect_eq "$(expired_sent)" 2 "the second sign-out has its own expired message"

# --- added again before the message goes: it does not go (D399)
sign_in
pass
expect_sent 5
case $(last_text) in '✅ <b>Added to Tailscale as rtr</b>'*) ;; *) lw_fail "added again: $(last_text)" ;; esac
luci_signout
ts_once
lw_expect_eq "$(ts_due)" expired "due right after the sign-out, before the bot has looked"
sign_in
lw_expect_eq "$(ts_due)" added "the router is added again: the expired message is no longer due"
pass
expect_sent 6
case $(last_text) in '✅ <b>Added to Tailscale as rtr</b>'*) ;; *) lw_fail "added once more: $(last_text)" ;; esac
passes 2
expect_sent 6
lw_expect_eq "$(expired_sent)" 2 "no expired message for a sign-out that was undone"

# --- Tailscale gives no link: the message goes without one and says to send /tailscale (R72a)
luci_signout
ts_once
rm -f "$D/authurl" "$D/up-url"
echo noanswer >"$D/up-mode"
pass
expect_sent 7
lw_expect_eq "$(last_text)" "🔴 <b>This router is no longer in Tailscale</b> (the sign-in ended, or it was removed)
Sign in again to get access back:
$NOLINK
Only for the person who manages this router: whoever signs in first gets access." "expired message without a link"
passes 2
expect_sent 7

# --- the page's sign-out keeps the used-key record and puts nothing into the chat itself, and no link is logged
lw_expect_eq "$(grep -c 'logout' "$D/calls")" 4 "four sign-outs reached Tailscale, nothing else of the page did"
no_link_logged
lw_expect_no_grep "$T/syslog" "RELINK01"
echo ok

# The files of the LuCI page Status > Tailscale (SPEC R109, R109a, R109c, R115 to R115e, D401, D405) read as text:
# they ship only in a tailscale image, the JSON files parse, the menu points at the view behind the ACL group
# and the program's file, every line of the ACL is a call the page makes and the program accepts, `link` and
# `signout` are in the write group and nothing else is, and the page is English, runs only its program, keeps
# nothing in the browser and names no address but the one the spec gives.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup

TS=/fw/src/files-tailscale
ACL=$TS/usr/share/rpcd/acl.d/lw-tailscale.json
MENU=$TS/usr/share/luci/menu.d/lw-tailscale.json
JS=$TS/www/luci-static/resources/view/status/tailscale.js
PROG=$TS/usr/libexec/lw-tailscale-action
ACT=/usr/libexec/lw-tailscale-action
GROUP=lw-tailscale
NODE=admin/status/tailscale

# R109, R63: no file of the page in an image without Tailscale
[ -z "$(find /fw/src/files -ipath '*tailscale*')" ] || lw_fail "a file of the page is in src/files, the files of every image"
for f in "$ACL" "$MENU" "$JS" "$PROG"; do [ -f "$f" ] || lw_fail "$f is not there"; done
[ -x "$PROG" ] || lw_fail "the program is not executable"
for f in "$ACL" "$MENU"; do
    jsonfilter -i "$f" -e '@' >/dev/null || lw_fail "$f is not JSON"
done

# the menu entry: Status > Tailscale, a view, behind the ACL group and only where the service is
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].title")" Tailscale "menu title"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].action.type")" view "menu action"
view=$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].action.path")
[ -f "$TS/www/luci-static/resources/view/$view.js" ] || lw_fail "the menu names the view $view, which is not there"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].depends.acl[0]")" "$GROUP" "the menu depends on the ACL group"
# R115: beside Status > WireGuard, whose luci-proto-wireguard entry has order 92; Presence (8) must not come between
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].order")" 91 "menu order: just before WireGuard"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].depends.fs['/usr/sbin/lw-tailscale']")" executable \
    "the menu depends on the service's file, so an image without Tailscale shows nothing (R109)"
lw_expect_eq "$(jsonfilter -i "$MENU" -e '@[*]' | wc -l | tr -d ' ')" 1 "one menu entry"
[ -n "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].description")" ] || lw_fail "the ACL file has no group $GROUP"

# the ACL: state in the read group, link and signout in the write group (D401), exact command lines, the
# program and nothing else
acl_calls() {
    awk -v want="$1" '/"read"/ { s = "read" } /"write"/ { s = "write" }
        s == want && /lw-tailscale-action/ { sub(/.*lw-tailscale-action /, ""); sub(/".*/, ""); print }' "$ACL" | sort | tr '\n' '|'
}
lw_expect_eq "$(acl_calls read)" "state|" "the read entries"
lw_expect_eq "$(acl_calls write)" "link|signout|" "the write entries"
lw_expect_eq "$(grep -c '"/' "$ACL")" 3 "no other path than the program's three calls"
! grep -q '[*]' "$ACL" || lw_fail "a pattern in the ACL: every line is an exact command line"
for k in read write; do
    lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].${k}['cgi-io'][0]")" exec "$k: cgi-io exec"
done
lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].read.file['/usr/libexec/lw-tailscale-action link']")" "" "link is not readable with the read group"
lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].read.file['/usr/libexec/lw-tailscale-action signout']")" "" "signout is not readable with the read group"
for k in read write; do
    ! jsonfilter -i "$ACL" -e "@[\"$GROUP\"].$k.file['/usr/libexec/lw-tailscale-action']" | grep -q . || lw_fail "$k: the bare program is allowed"
done

# a call the ACL allows is not a usage error of the program, and the program has no call the ACL lacks
cp -a /fw/src/files-tailscale/. /
for args in state link signout; do
    rc=0
    REMOTE_ADDR='' LW_TS_ACTION_WAIT=1 LW_TS_ACTION_CALL=1 "$ACT" $args >/dev/null 2>&1 || rc=$?
    [ "$rc" != 2 ] || lw_fail "the program refuses '$args'"
done
for args in 'x' 'state state' 'link now' 'signout confirm'; do
    rc=0
    # shellcheck disable=SC2086
    "$ACT" $args >/dev/null 2>&1 || rc=$?
    lw_expect_eq "$rc" 2 "the program refuses '$args'"
done

# the page: the calls it makes are the calls of the ACL
calls=$(grep -o "call('[a-z]*')" "$JS" | sed "s/call('//; s/')//" | sort -u | tr '\n' '|')
lw_expect_eq "$calls" "link|signout|state|" "the calls of the page"
grep -q "ACTION = '$ACT'" "$JS" || lw_fail "the page does not run $ACT"
# R89a, R109a: no way out of the page but fs.exec_direct to its program, nothing kept in the browser, no markup
# built from a string, no inline style
! grep -qE 'XMLHttpRequest|fetch\(|WebSocket|sendBeacon|request\.(get|post)|rpc\.declare' "$JS" || lw_fail "the page reaches out another way than its program"
! grep -qE 'localStorage|sessionStorage|document\.cookie' "$JS" || lw_fail "the page stores something in the browser"
! grep -qE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function' "$JS" || lw_fail "the page builds markup from a string"
! grep -qE "'style':|\.style\b" "$JS" || lw_fail "an inline style (R87, R109b)"
# the only addresses in the page: the link of the machines page (R115a) and the one `https://` the page puts before a name or an address
urls=$(grep -oE 'https?://[A-Za-z0-9./_-]*' "$JS" | sort -u | tr '\n' ' ')
lw_expect_eq "$urls" "https:// https://login.tailscale.com/admin/machines " "the addresses the page names"
# English, no gettext call (R91d); no build placeholder
! grep -qE "(^|[^A-Za-z_.])_\('" "$JS" || lw_fail "the page translates strings (R91d)"
! grep -qE '@[A-Z][A-Z0-9_]*@' "$JS" "$ACL" "$MENU" "$PROG" || lw_fail "a build placeholder in the page files"
# the texts that R115 to R115e give word for word
for t in 'Tailscale is unavailable' 'Check again in a few minutes.' 'Connected' 'Not connected' \
    'Sign the router in to reach it from your own devices.' 'Get sign-in link' 'Open Tailscale sign-in' 'Copy link' \
    'Use the same Tailscale account as on your phone or computer. Keep this link private.' \
    'Tailscale did not give a sign-in link. Try again in a minute.' 'Open router' 'from any device in your Tailscale account' \
    "never (key expiry is off)" "manage this router in Tailscale" ' and choose Disable Key Expiry.' 'Tailscale access ends on ' \
    'Sign out of Tailscale…' "You\\'re connected through Tailscale. To sign out, open LuCI on the router\\'s local network or through WireGuard." \
    "The router could not confirm how you are connected. To sign out, open LuCI on the router\\'s local network" ' or through WireGuard.' \
    'Sign out of Tailscale?' "You\\'ll lose Tailscale access to this router. To reconnect it, get a new sign-in link from the bot, by SMS, over SSH or on this page." \
    "'Cancel'" "'Sign out'" 'Signed out of Tailscale.' 'The router could not sign out of Tailscale. Try again.' 'The sign-out could not be confirmed.' \
    "'Address'" "'Web'" "'SSH'" "'Access ends'" "'Last checked'"; do
    grep -qF -- "$t" "$JS" || lw_fail "the page lacks the text: $t"
done
# the confirm button of the dialog and Cancel (the runbook's classes), the trigger a plain negative button
grep -q "cbi-button cbi-button-negative important', 'data-lw': 'signout-confirm'" "$JS" || lw_fail "the confirm button lacks its classes"
grep -q "'btn cbi-button', 'data-lw': 'signout-cancel'" "$JS" || lw_fail "Cancel lacks its classes"
# the view has no footer, and the poll goes with the view
lw_expect_eq "$(grep -c -E 'handle(Save|SaveApply|Reset): null' "$JS")" 3 "no footer"
grep -q 'poll.remove' "$JS" || lw_fail "the page never takes its poll away"
echo ok

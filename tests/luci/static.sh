# The files of the LuCI page (SPEC R87, R89, R91d, D255) read as text: the JSON files parse, the ACL file
# allows exactly the calls that the program accepts and the page makes, the menu points at the view,
# and the page is English, makes no call but its program's and names no address outside the router.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup

SRC=/fw/src/files
ACL=$SRC/usr/share/rpcd/acl.d/lw-presence.json
MENU=$SRC/usr/share/luci/menu.d/lw-presence.json
JS=$SRC/www/luci-static/resources/view/status/presence.js
ACT=/usr/libexec/lw-presence-action
PROG=$SRC/usr/libexec/lw-presence-action
GROUP=lw-presence

for f in "$ACL" "$MENU"; do
    jsonfilter -i "$f" -e '@' >/dev/null || lw_fail "$f is not JSON"
done

# the menu entry: Status > Presence, a view, behind the ACL group of the file
lw_expect_eq "$(jsonfilter -i "$MENU" -e '@["admin/status/presence"].title')" Presence "menu title"
lw_expect_eq "$(jsonfilter -i "$MENU" -e '@["admin/status/presence"].action.type')" view "menu action"
view=$(jsonfilter -i "$MENU" -e '@["admin/status/presence"].action.path')
[ -f "$SRC/www/luci-static/resources/view/$view.js" ] || lw_fail "the menu names the view $view, which is not there"
[ -n "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].description")" ] || lw_fail "the ACL file has no group $GROUP"
lw_expect_eq "$(jsonfilter -i "$MENU" -e '@["admin/status/presence"].depends.acl[0]')" "$GROUP" "the menu depends on the ACL group"

# the ACL: read for what only reads, write for what changes something, nothing else, and nothing but
# the program (the MAC of `class` and the MAC and text of `name` are the parts that are patterns; a device name is the one call that
# changes the store of the bot's names, R117, so it is a write call like the rest, D401)
acl_calls() {
    awk -v want="$1" '/"read"/ { s = "read" } /"write"/ { s = "write" }
        s == want && /lw-presence-action/ { sub(/.*lw-presence-action /, ""); sub(/".*/, ""); print }' "$ACL" | sort | tr '\n' '|'
}
lw_expect_eq "$(acl_calls read)" "csv hours|csv stays|summary|" "the read entries"
lw_expect_eq "$(acl_calls write)" "alert arrived off|alert arrived on|alert empty off|alert empty on|class *|name *|presence off confirm|presence on|" "the write entries"
lw_expect_eq "$(grep -c '"/' "$ACL")" 11 "no other path than the program's eleven calls"
for k in read write; do
    lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].${k}['cgi-io'][0]")" exec "$k: cgi-io exec"
done
# a call the ACL allows is not a usage error of the program
for args in 'summary' 'csv stays' 'csv hours' 'presence on' 'presence off confirm' 'alert arrived on' 'alert arrived off' \
    'alert empty on' 'alert empty off' 'class aa:bb:cc:dd:ee:ff auto' 'name aa:bb:cc:dd:ee:ff' 'name aa:bb:cc:dd:ee:ff Kitchen'; do
    rc=0
    # shellcheck disable=SC2086
    LW_PRESENCE_ACTION_WAIT=1 "$ACT" $args >/dev/null 2>&1 || rc=$?
    [ "$rc" != 2 ] || lw_fail "the program refuses '$args'"
done

# the page: the calls it makes are the calls of the ACL
calls=$(grep -o "call(\[[^]]*\]" "$JS" | sed "s/call(\[//; s/\]//; s/'//g; s/, / /g" | sort -u | tr '\n' '|')
lw_expect_eq "$calls" "alert key want ? on : off|class dev.mac want|csv kind|name dev.mac|name dev.mac want|presence off confirm|presence on|summary|" "the calls of the page"
grep -q "ACTION = '$ACT'" "$JS" || lw_fail "the page does not run $ACT"
# no way out of the page but fs.exec_direct to its program; nothing kept in the browser
! grep -qE 'XMLHttpRequest|fetch\(|WebSocket|sendBeacon|request\.(get|post)|rpc\.declare' "$JS" || lw_fail "the page reaches out another way than its program (R89)"
! grep -qE 'https?://' "$JS" || lw_fail "the page names an address outside the router (R89)"
! grep -qE 'localStorage|sessionStorage|document\.cookie' "$JS" || lw_fail "the page stores presence data in the browser (R89)"
# English, no gettext call: a LuCI language with a catalog must not turn parts of the page into another language (R91d)
! grep -qE "(^|[^A-Za-z_.])_\('" "$JS" || lw_fail "the page translates strings (R91d)"
# no placeholder of the build, no leftover of the mockup's template language
! grep -qE '@[A-Z][A-Z0-9_]*@' "$JS" "$ACL" "$MENU" "$PROG" || lw_fail "a build placeholder in the page files"
! grep -qE '\{\{|sc-for|sc-if' "$JS" || lw_fail "mockup template syntax in the page"
# the texts that R87 gives word for word
for t in 'Presence is on' 'When someone was in the flat, from the devices on the network (Wi-Fi and cable): guest devices, the TV and the rest of the flat.' \
    'Someone there' 'Telegram is not set up in this image.' 'Off by default. Saved as soon as you tick a box; the bot has the same switches in ⚙️ Settings.' 'Data use per device: Services › Bandwidth Monitor.' \
    'Presence data cannot be read.' 'Devices most at once' 'someone here: quiet' 'busy (stronger colour = longer activity, the TV counts too)' \
    'A stay is the time someone lived in the flat, from arrival until everyone left. A day out doesn' 'The CSV has all stays and every hour.' \
    'No stays' 'No data' 'Download CSV' 'Auto (' 'Turn presence off?' \
    "Names save automatically, up to 24 characters. Clear the field to use the device\\'s original name." ' Telegram uses the same names.' 'Device name for '; do
    grep -qF -- "$t" "$JS" || lw_fail "the page lacks the text: $t"
done
# no traffic column (D236); the device list has the one setting and no other kind of device (D225)
! grep -qiE 'inet|bytes|traffic| GB' "$JS" || lw_fail "a traffic figure in the page (D236)"
lw_expect_eq "$(grep -c "'select'" "$JS")" 1 "one select per device (D258)"
echo ok

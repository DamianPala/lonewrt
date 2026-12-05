# The files of the Log History tab (SPEC R116 to R116c, R109a to R109c, R91d, R89a, D396, D401) read as text: the JSON files parse,
# the ACL file puts `info` in the read group and the three downloads, and only them, in the write group, each as an exact
# command line, the menu entry is a child of System Log behind the group, the page calls what the ACL grants and nothing else,
# is English, has no inline style and no way out but its program, and carries the texts of the spec word for word.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup

SRC=/fw/src/files
ACL=$SRC/usr/share/rpcd/acl.d/lw-loghistory.json
MENU=$SRC/usr/share/luci/menu.d/lw-loghistory.json
JS=$SRC/www/luci-static/resources/view/status/loghistory.js
ACT=/usr/libexec/lw-loghistory-action
PROG=$SRC/usr/libexec/lw-loghistory-action
GROUP=lw-loghistory
NODE='admin/status/logs/history'

for f in "$ACL" "$MENU"; do
    jsonfilter -i "$f" -e '@' >/dev/null || lw_fail "$f is not JSON"
done
[ -x "$PROG" ] || lw_fail "the program is not executable"

# the menu entry: a third tab of System Log, after its own two (order 1 and 2 in luci-mod-status), a view behind the ACL group
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].title")" "Log History" "menu title"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].order")" 3 "menu order: after System Log (1) and Kernel Log (2)"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].action.type")" view "menu action"
view=$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].action.path")
[ -f "$SRC/www/luci-static/resources/view/$view.js" ] || lw_fail "the menu names the view $view, which is not there"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].depends.acl[0]")" "$GROUP" "the menu depends on the ACL group"
lw_expect_eq "$(jsonfilter -i "$MENU" -e '@.*' | wc -l | tr -d ' ')" 1 "one node in the menu file"
# the stock System Log tabs, from the rootfs: the parent the node hangs under, and the orders it goes between
STOCK=/usr/share/luci/menu.d/luci-mod-status.json
lw_expect_eq "$(jsonfilter -i "$STOCK" -e '@["admin/status/logs/syslog"].order')" 1 "stock System Log tab"
lw_expect_eq "$(jsonfilter -i "$STOCK" -e '@["admin/status/logs/dmesg"].order')" 2 "stock Kernel Log tab"
lw_expect_eq "$(jsonfilter -i "$STOCK" -e '@["admin/status/logs"].action.type')" alias "System Log stays the alias of its first tab"
[ -n "$(jsonfilter -i "$STOCK" -e '@["admin/status/logs"].title')" ] || lw_fail "the parent node of the tab is gone from LuCI"

# the ACL: exact command lines, the read group only reads, every download needs write (D401)
[ -n "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].description")" ] || lw_fail "the ACL file has no group $GROUP"
acl_calls() {
    awk -v want="$1" '/"read"/ { s = "read" } /"write"/ { s = "write" }
        s == want && /lw-loghistory-action/ { sub(/.*lw-loghistory-action /, ""); sub(/".*/, ""); print }' "$ACL" | sort | tr '\n' '|'
}
lw_expect_eq "$(acl_calls read)" "info|" "the read group: the state only"
lw_expect_eq "$(acl_calls write)" "bundle|logs|sms|" "the write group: the three downloads, and only them"
lw_expect_eq "$(grep -c '"/' "$ACL")" 4 "no other path than the program's four calls"
for k in read write; do
    lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].${k}['cgi-io'][0]")" exec "$k: cgi-io exec"
done
! grep -q '\*' "$ACL" || lw_fail "a pattern in the ACL: every call is an exact command line"
! grep -qE "lw-loghistory-action\"" "$ACL" || lw_fail "the bare program is granted"
# no download in the read group, one by one
for d in logs bundle sms; do
    [ "$(awk -v d="$d" '/"write"/ { w = 1 } !w && $0 ~ "lw-loghistory-action " d "\"" { print "x" }' "$ACL")" = "" ] || lw_fail "$d is in the read group (D401)"
done
# a call the ACL allows is not a usage error of the program
for args in info logs bundle sms; do
    rc=0
    LW_LOGHISTORY_WAIT=1 "$ACT" "$args" >/dev/null 2>&1 || rc=$?
    [ "$rc" != 2 ] || lw_fail "the program refuses '$args'"
done

# the page: the calls it makes are the calls of the ACL, through the one program
grep -q "ACTION = '$ACT'" "$JS" || lw_fail "the page does not run $ACT"
grep -q "return fs.exec_direct(ACTION, \[arg\], type || 'json');" "$JS" || lw_fail "the page does not call its program with fs.exec_direct"
calls=$(grep -o "call([^)]*)" "$JS" | grep -v '^call(arg' | sed "s/call(//; s/)//; s/'//g; s/, / /g" | sort -u | tr '\n' '|')
lw_expect_eq "$calls" "info|kind blob|" "the calls of the page: info, and the download that the button asked for"
for k in logs bundle sms; do
    grep -q "^	$k: { part:" "$JS" || lw_fail "the page does not know the download $k"
done
! grep -qE 'XMLHttpRequest|fetch\(|WebSocket|sendBeacon|request\.(get|post)|rpc\.declare' "$JS" || lw_fail "the page reaches out another way than its program"
! grep -qE 'https?://' "$JS" || lw_fail "the page names an address outside the router"
! grep -qE 'localStorage|sessionStorage|document\.cookie' "$JS" || lw_fail "the page stores something in the browser"
! grep -qE "(^|[^A-Za-z_.])_\('" "$JS" || lw_fail "the page translates strings (R91d)"
# no inline style: colours live in the page's own CSS (R87, R109b), the link of the download is hidden by its attribute
! grep -qE "'style' *:|\.style\b|setAttribute\('style'|cssText" "$JS" || lw_fail "an inline style in the page"
# literal text: no markup built from text (R89a); that no child is a lone string is the browser test's (hostile answers)
! grep -qE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function' "$JS" || lw_fail "the page builds markup from text (R89a)"
! grep -qE '@[A-Z][A-Z0-9_]*@' "$JS" "$ACL" "$MENU" "$PROG" || lw_fail "a build placeholder in the files"
# no footer of a form
for h in handleSave handleSaveApply handleReset; do
    grep -q "$h: null" "$JS" || lw_fail "$h is not null: the view must have no footer"
done
# the texts that R116 to R116c give word for word
for t in 'Download system logs, a support bundle or an SMS archive.' 'Log History' 'System logs' \
    "May contain device names and network addresses. Don\\'t post this file publicly." 'Oldest saved entry' \
    'No older logs yet. You can download the current log.' 'Download current log' 'Download log history (' \
    'Support bundle' 'Firmware version, connection history and logs, for whoever helps you with a problem.' \
    'Includes system logs that may identify devices. Share privately with support.' 'Download support bundle' \
    'SMS archive' 'Last saved' "Contains private messages and sender numbers. Don\\'t post this file publicly." 'Download SMS archive' \
    'No SMS archive yet.' 'Download started' 'The download failed. Try again.' ' left out.' ' damaged pieces'; do
    grep -qF -- "$t" "$JS" || lw_fail "the page lacks the text: $t"
done
# the file names of R116
for n in "'.log.gz'" "'.tar.gz'" "part: 'logs'" "part: 'support'" "part: 'sms'"; do
    grep -qF -- "$n" "$JS" || lw_fail "the page lacks the file name part: $n"
done
echo ok

# The files of the Overview widget Internet and the page Status > Internet (SPEC R109 to R111e, R89a, D391, D401) read
# as text: the JSON files parse, the menu points at the view behind the ACL group, every exec line of the ACL is a
# call that the shared reader makes and the program accepts, the group has a read part and nothing else, the
# widget stands above System, the page has the sections of R111 in order with the two places of Balance and Speed
# test filled by lw/balance.js and lw/speedtest.js (their files are read by balance-speed-static.sh), and the three files are English, run only their program, keep nothing in the browser, build no
# markup from a string and carry no inline style.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup

SRC=/fw/src/files
ACL=$SRC/usr/share/rpcd/acl.d/lw-internet.json
MENU=$SRC/usr/share/luci/menu.d/lw-internet.json
RES=$SRC/www/luci-static/resources
VIEW=$RES/view/status/internet.js
WIDGET=$RES/view/status/include/05_internet.js
LIB=$RES/lw/internet.js
PROG=$SRC/usr/libexec/lw-internet-action
ACT=/usr/libexec/lw-internet-action
GROUP=lw-internet
NODE=admin/status/internet

for f in "$ACL" "$MENU" "$VIEW" "$WIDGET" "$LIB" "$PROG"; do [ -f "$f" ] || lw_fail "$f is not there"; done
[ -x "$PROG" ] || lw_fail "the program is not executable"
for f in "$ACL" "$MENU"; do
    jsonfilter -i "$f" -e '@' >/dev/null || lw_fail "$f is not JSON"
done

# the menu entry: Status > Internet after Overview (order 2, as Routing, ahead of it by name), a view, behind the group
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].title")" Internet "menu title"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].action.type")" view "menu action"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].action.path")" status/internet "menu view"
[ -f "$RES/view/status/internet.js" ] || lw_fail "the menu names a view that is not there"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].order")" 2 "menu order: after Overview (1), before Routes (by name)"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].depends.acl[0]")" "$GROUP" "the menu depends on the ACL group"
lw_expect_eq "$(jsonfilter -i "$MENU" -e '@[*]' | wc -l | tr -d ' ')" 1 "one menu entry"
[ -n "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].description")" ] || lw_fail "the ACL file has no group $GROUP"

# the ACL: the one read call, exact, and nothing that writes (R109c, D401: nothing here changes anything)
lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].read['cgi-io'][0]")" exec "read: cgi-io exec"
lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].read.file['$ACT state'][0]")" exec "read: the state call"
lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].write")" "" "no write part"
lw_expect_eq "$(grep -c '"/' "$ACL")" 1 "no other path than the program's one call"
! grep -q '[*]' "$ACL" || lw_fail "a pattern in the ACL: every line is an exact command line"
lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].read.file['$ACT']")" "" "the bare program is not allowed"

# every exec line of the ACL is a call the shared reader makes (the widget and the page read through it, and
# call nothing themselves), and a call the ACL allows is not a usage error of the program
calls=$(grep -o "exec_direct(ACTION, \[[^]]*\]" "$LIB" | sed "s/exec_direct(ACTION, \[//; s/\]//; s/'//g; s/, / /g" | sort -u | tr '\n' '|')
lw_expect_eq "$calls" "state|" "the calls of the reader"
grep -q "ACTION = '$ACT'" "$LIB" || lw_fail "the reader does not run $ACT"
for js in "$VIEW" "$WIDGET"; do
    ! grep -qE 'exec_direct|fs\.|require fs|rpc\.' "$js" || lw_fail "$js reads in a way of its own, not through lw/internet.js"
    grep -q "require lw.internet as lwi" "$js" || lw_fail "$js does not use lw/internet.js"
done
# R148, R110a: the program reads the flag only through lw_data_off (a damaged flag or a link is data on) and names no
# file of the data-off state itself
grep -q 'lw_data_off' "$PROG" || lw_fail "the program does not read the data-off state through lw_data_off"
! grep -qE 'lw-data|LW_DATA' "$PROG" || lw_fail "the program names a file of the data-off state itself"
cp -a "$SRC/." /
rc=0
LW_LINK_WALL=$T/wall "$ACT" state >/dev/null 2>&1 || rc=$?
[ "$rc" != 2 ] || lw_fail "the program refuses 'state'"

# the three files of the page: the only way out is the reader; nothing kept in the browser; no markup from a
# string; no inline style; no address at all
for js in "$VIEW" "$WIDGET" "$LIB"; do
    ! grep -qE 'XMLHttpRequest|fetch\(|WebSocket|sendBeacon|request\.(get|post)' "$js" || lw_fail "$js reaches out another way than its program"
    ! grep -qE 'localStorage|sessionStorage|document\.cookie' "$js" || lw_fail "$js stores something in the browser"
    ! grep -qE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function' "$js" || lw_fail "$js builds markup from a string (R89a)"
    ! grep -qE "'style':|\.style\b|setAttribute\('style" "$js" || lw_fail "$js has an inline style (R87, R109b)"
    ! grep -qE 'https?://' "$js" || lw_fail "$js names an address (R109a)"
    ! grep -qE "(^|[^A-Za-z_.])_\('" "$js" || lw_fail "$js translates strings (R91d)"
    ! grep -qE '@[A-Z][A-Z0-9_]*@' "$js" || lw_fail "a build placeholder in $js"
done
! grep -qE '@[A-Z][A-Z0-9_]*@' "$ACL" "$MENU" "$PROG" || lw_fail "a build placeholder in the page files"

# the widget: above System (Overview loads the folder by name), titled Internet, never rejecting and never null
lw_expect_eq "$(printf '%s\n%s\n' 10_system.js "${WIDGET##*/}" | LC_ALL=C sort | head -n 1)" 05_internet.js "the widget sorts above System"
grep -q "title: 'Internet'" "$WIDGET" || lw_fail "the widget has no title"
grep -q "View connection details" "$WIDGET" || lw_fail "the widget lacks its link"
grep -q "L.url('admin/status/internet')" "$WIDGET" || lw_fail "the link goes elsewhere than Status > Internet"
! grep -qE 'return null|return;' "$WIDGET" || lw_fail "the widget can return nothing (R110a)"
# R110c, D429: the one rule that gives Overview's Hide and Show labels a hand comes from the include, through `oneshot`
# (which Overview calls also when this widget is hidden), and touches nothing but the cursor
grep -q "^var CURSOR_RULE = '.cbi-title span.label\[data-clickable\] { cursor: pointer }';" "$WIDGET" || lw_fail "the widget lacks the one cursor rule (R110c)"
grep -q "oneshot: addCursorRule" "$WIDGET" || lw_fail "the cursor rule is not added through oneshot (R110c)"
grep -q '\.catch(' "$LIB" || lw_fail "the reader can reject (R110a)"

# the texts of R110 and R111 word for word
for t in 'Internet status unavailable' "The router\\'s status cannot be read right now." 'Checking the connection after startup' \
    'This can take up to 10 minutes.' 'Internet does not work' 'SIM PIN required. ' 'Open WWAN settings' ' to enter it.' \
    'The SIM card is not ready. Check the card.' 'Internet works, but slow (2G backup)' \
    'Internet works (4G in 2G backup mode)' 'The router returns to its normal 4G mode by itself.' \
    'Internet works, but slower (3G backup)' \
    'The router switches back to 4G by itself when it can.' \
    'The router could not reconnect by itself. If you are near it, unplug it for 10 seconds, then plug it back in.' \
    'The router is trying to reconnect.' "' Nothing to do yet.'" "'Internet works'" \
    'Mobile data is off' 'It was turned off by SMS. Send data on from an admin number to turn it back on.' \
    '4G off by SMS. Send data on from an admin number to turn it back on.' 'Chosen in LuCI. 4G off by SMS.'; do
    grep -qF -- "$t" "$LIB" || lw_fail "the shared words lack: $t"
done
for t in 'Connection' 'History' 'Firmware information' 'Last check at ' '. The router checks every 5 minutes; this page updates by itself.' \
    "'Network'" "'Signal'" "'Ping'" "'Self-repair'" "'Slow-cell check'" 'Signal history and modem details: ' 'Modem › Modemdata Status' \
    'the modem seems not to respond' 'the data package seems used up' 'cause unknown' 'stopped: waiting for the SIM' \
    ' restarts used; checks again every 5 min' ' restarts used, ' ' left out' "'Last outage'" "'Last restart'" 'None recorded' \
    'Now, since ' ' (on 2G)' 'Recovered automatically' 'Recovered after ' 'Router restarted itself to reconnect' 'Restarted from Telegram' \
    'Restarted by SMS from ' 'Settings put back by lw-guard' 'Power cut or manual restart' "'Up '" 'Include these details when reporting a problem.' \
    "' (profile '" "', built '" "'OpenWrt '" "'Tailscale '" "'Try again'"; do
    grep -qF -- "$t" "$VIEW" || lw_fail "the page lacks the text: $t"
done
# R111: the sections in order, Balance and Speed test as the two places between History and Firmware, no
# footer, no refresh button, Try again once, the poll goes with the view
order=$(grep -nE "connection\(ctx\),|history\(ctx\),|this\.renderBalance\(ctx\),|this\.renderSpeedtest\(ctx\),|firmware\(ctx\)$" "$VIEW" | sed 's/^[0-9]*:[[:space:]]*//; s/(ctx).*//; s/this\.//' | tr '\n' ' ')
lw_expect_eq "$order" "connection history renderBalance renderSpeedtest firmware " "the sections in the order of R111"
lw_expect_eq "$(sed -n '/renderBalance: function/,/^\t},/p' "$VIEW" | grep -c 'return ctx.bal.node')" 1 "renderBalance gives the section of lw/balance.js"
lw_expect_eq "$(sed -n '/renderSpeedtest: function/,/^\t},/p' "$VIEW" | grep -c 'return ctx.spd.node')" 1 "renderSpeedtest gives the section of lw/speedtest.js"
lw_expect_eq "$(grep -c -E 'handle(Save|SaveApply|Reset): null' "$VIEW")" 3 "no footer"
! grep -qiE "refresh'|'check again|'reload" "$VIEW" || lw_fail "a refresh button (R111)"
lw_expect_eq "$(grep -c "data-lw': 'retry'" "$VIEW")" 1 "one Try again"
grep -q 'poll.add(ctx.tick, POLL_S)' "$VIEW" || lw_fail "the page does not poll"
poll_s=$(sed -n 's/^var POLL_S = \([0-9]*\);$/\1/p' "$VIEW")
{ [ -n "$poll_s" ] && [ "$poll_s" -le 60 ]; } || lw_fail "the page polls less than once a minute"
grep -q 'poll.remove' "$VIEW" || lw_fail "the page never takes its poll away"
# the button classes of the runbook: Try again is the one primary action of its group
grep -q "btn cbi-button cbi-button-action important', 'data-lw': 'retry'" "$VIEW" || lw_fail "Try again lacks its classes"
echo ok

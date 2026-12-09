# The files of the page Network > Backup Wi-Fi and of the button `Use backup Wi-Fi now` (SPEC R118 to R118f, R131 to
# R131d, R128, R128b, R109a, R109c, R109d, R89a, R91d, D401) read as text: the JSON files parse, the menu puts the
# page after Wireless behind the ACL group of the rpcd plugin, the group's read part holds `read` and its write part
# `add`, `remove`, `move`, `edit`, `scan`, `now`, `back` and `test` with nothing else and no exec line, every call the two files make
# through rpc.declare is one the plugin lists and the ACL puts on the right side, the plugin answers all six, the
# files are English, keep nothing in the browser, build no markup from a string, carry no inline style and no
# address, and say the texts of the spec word for word. The plugin's behaviour is tests/wifi-backup/.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup

SRC=/fw/src/files
ACL=$SRC/usr/share/rpcd/acl.d/lw-wifi-backup.json
MENU=$SRC/usr/share/luci/menu.d/lw-wifi-backup.json
RES=$SRC/www/luci-static/resources
VIEW=$RES/view/network/backup-wifi.js
LIB=$RES/lw/backup.js
INT=$RES/view/status/internet.js
WIDGET=$RES/view/status/include/05_internet.js
ILIB=$RES/lw/internet.js
PLUGIN=$SRC/usr/libexec/rpcd/lw-wifi-backup
GROUP=lw-wifi-backup
NODE=admin/network/backup-wifi

for f in "$ACL" "$MENU" "$VIEW" "$LIB" "$INT" "$WIDGET" "$ILIB" "$PLUGIN"; do [ -f "$f" ] || lw_fail "$f is not there"; done
for f in "$ACL" "$MENU"; do
    jsonfilter -i "$f" -e '@' >/dev/null || lw_fail "$f is not JSON"
done

# the menu: Network > Backup Wi-Fi right after Wireless (order 15), a custom view, behind the group, one entry
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].title")" "Backup Wi-Fi" "menu title"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].action.type")" view "menu action"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].action.path")" network/backup-wifi "menu view"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].order")" 16 "menu order: after Wireless (15)"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].depends.acl[0]")" "$GROUP" "the menu depends on the ACL group"
lw_expect_eq "$(jsonfilter -i "$MENU" -e "@[\"$NODE\"].depends.acl[1]")" "" "and on nothing else"
lw_expect_eq "$(jsonfilter -i "$MENU" -e '@[*]' | wc -l | tr -d ' ')" 1 "one menu entry"

# the ACL: ubus only, exact method names; reads in read, everything that changes something in write (runbook 13.2)
[ -n "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].description")" ] || lw_fail "the ACL file has no group $GROUP"
lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].read.ubus['$GROUP'][*]" | tr '\n' ' ')" "read " "read: the one method that only reads"
lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].write.ubus['$GROUP'][*]" | tr '\n' ' ')" "add remove move edit scan now back test " "write: the methods that change something or start something (edit is a write, R118f)"
lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].read" | jsonfilter -e '@[*]' | wc -l | tr -d ' ')" 1 "read has the ubus part only"
lw_expect_eq "$(jsonfilter -i "$ACL" -e "@[\"$GROUP\"].write" | jsonfilter -e '@[*]' | wc -l | tr -d ' ')" 1 "write has the ubus part only"
! grep -qE '"(file|cgi-io|uci)"' "$ACL" || lw_fail "the ACL grants a file, an exec or uci (the page talks to the plugin only)"
! grep -q '[*]' "$ACL" || lw_fail "a pattern in the ACL: every method is named"

# every call the files declare is one the plugin lists, and its ACL side is the one of the mapping: read in read,
# the rest in write
"$PLUGIN" list >"$T/plugin-list"
declared=$(grep -ho "rpc.declare({ object: GROUP, method: '[a-z]*'" "$LIB" "$VIEW" | sed "s/.*method: '//; s/'//" | sort | tr '\n' ' ')
lw_expect_eq "$declared" "add back edit move now read remove scan test " "the calls the shared file declares (B6 added back and test, B8 edit)"
for m in $declared; do
    grep -q "\"$m\"" "$T/plugin-list" || lw_fail "the files call $m, the plugin does not list it"
    case $m in
        read) side='read' ;;
        *) side='write' ;;
    esac
    jsonfilter -i "$ACL" -e "@[\"$GROUP\"].$side.ubus['$GROUP'][*]" | grep -qx "$m" || lw_fail "$m is not in the $side part of the ACL"
done
grep -q "lwbk\.edit(" "$VIEW" || lw_fail "the page does not call edit through lw/backup.js (R118f)"
! grep -qE 'rpc\.declare' "$VIEW" "$INT" "$WIDGET" || lw_fail "a view declares a call of its own, not through lw/backup.js"
grep -q "object: 'session'" "$LIB" || lw_fail "the write check (R131d) is gone"
grep -q "params: \[ 'scope', 'object', 'function' \]" "$LIB" || lw_fail "the session call has other arguments"
grep -q "\[ 'access-group', GROUP, 'write' \]\|'access-group'" "$LIB" || lw_fail "the write check does not ask for the group's write part"
grep -q "reject: true" "$LIB" || lw_fail "a refused call (non-zero ubus status) would read as an empty answer"

# no file reads or writes in a way of its own
for js in "$VIEW" "$LIB"; do
    ! grep -qE 'exec_direct|require fs|fs\.' "$js" || lw_fail "$js runs a program (the page talks to the plugin only)"
done
grep -q "require lw.backup as lwbk" "$VIEW" || lw_fail "the page does not use lw/backup.js"
grep -q "require lw.backup as lwbk" "$INT" || lw_fail "Status > Internet does not use lw/backup.js"
! grep -q "require lw.backup" "$WIDGET" || lw_fail "the widget reads the backup list; it needs only the state (R128)"

# the files: the only way out is the plugin; nothing kept in the browser; no markup from a string; no inline style;
# no address; English; no build placeholder
for js in "$VIEW" "$LIB"; do
    ! grep -qE 'XMLHttpRequest|fetch\(|WebSocket|sendBeacon|request\.(get|post)' "$js" || lw_fail "$js reaches out another way than the plugin"
    ! grep -qE 'localStorage|sessionStorage|document\.cookie' "$js" || lw_fail "$js stores something in the browser"
    ! grep -qE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function' "$js" || lw_fail "$js builds markup from a string (R89a)"
    ! grep -qE "'style':|\.style\b|setAttribute\('style" "$js" || lw_fail "$js has an inline style (R87, R109b)"
    ! grep -qE 'https?://' "$js" || lw_fail "$js names an address (R109a)"
    ! grep -qE "(^|[^A-Za-z_.])_\('" "$js" || lw_fail "$js translates strings (R91d)"
    ! grep -qE '@[A-Z][A-Z0-9_]*@' "$js" || lw_fail "a build placeholder in $js"
done
! grep -qE '@[A-Z][A-Z0-9_]*@' "$ACL" "$MENU" "$PLUGIN" || lw_fail "a build placeholder in the page files"
# a password never travels as text through the page's own variables: only hex goes to the router (R118, R118f, R120)
grep -q "password_hex" "$LIB" || lw_fail "the password is not sent as hex"
grep -q "params: \[ 'ssid_hex', 'password_hex' \]" "$LIB" || lw_fail "edit does not take the name and the password as hex (R118f)"
grep -q "write(rpcEdit, \[ssidHex, hexOf(password)\])" "$LIB" || lw_fail "edit does not send its password as hex (R118f)"
! grep -hE "\.password\b" "$VIEW" "$LIB" | grep -vE "password (===|!==) 'none'" | grep -q . || lw_fail "the page uses a value of the router's password field other than the marker none (R118, R120)"

# the page: a view with no footer, one poll that goes with the view, English texts word for word (R118 to R118e)
lw_expect_eq "$(grep -c -E 'handle(Save|SaveApply|Reset): null' "$VIEW")" 3 "no footer"
grep -q 'poll.add(' "$VIEW" || lw_fail "the page does not poll"
grep -q 'poll.remove' "$VIEW" || lw_fail "the page never takes its poll away"
poll_s=$(sed -n 's/^var POLL_S = \([0-9]*\);$/\1/p' "$VIEW")
{ [ -n "$poll_s" ] && [ "$poll_s" -le 60 ]; } || lw_fail "the page polls less than once a minute"
grep -q "ui.showModal(" "$VIEW" || lw_fail "the page does not use LuCI's dialog"
grep -q "'lwb-modal'" "$VIEW" || lw_fail "the dialog is not scoped by its class"
for t in 'Saved' 'Password saved' 'No password' 'Remove this network?' 'Add a backup network' 'Add without a password?' \
    "The change could not be saved. The list stays as it was." 'Saved networks cannot be read.' 'Try again' \
    "No backup networks saved yet. Add one below, from a scan or by its name." 'Hidden networks cannot be used.' \
    "Enter the network" 'The list is full: up to 5 networks. Remove one before you add another.' \
    'This network is already in the list.' 'The password must have 8 to 63 characters.' \
    'Open network: anyone nearby can read and change what is sent unencrypted.' \
    'This account can only look at this page. Changing backup Wi-Fi needs write access.' \
    'Change password' 'This network is in use or being tried now. Change its password later.' \
    'This network is no longer in the list.' 'To change a password, click Edit.' "'Edit'" "'Save'" \
    'Scanning' 'Scan failed. Try again.' 'No 2.4 GHz networks found.' 'Scan again' 'Add network' 'Show password' \
    "This name is too long. Use at most 32 standard letters or digits (accented letters and emoji take more space)." \
    "The password can use only plain English letters (A-Z, a-z), digits (0-9), spaces and common symbols such as ! @ # \$ % (no accented letters, € or emoji)." \
    'Too weak right now: the router skips networks this weak until the signal is stronger.' \
    'The router forgets this network and its password.' ' To use it again, add it again.' \
    'It tries the other saved networks within 5 minutes; until one works, or 4G is back, there is no internet.' \
    'If you opened this page remotely (not from your home network), you will lose access to this page too.' \
    'Not supported' 'Enterprise'; do
    grep -qF -- "$t" "$VIEW" || grep -qF -- "${t//\'/\\\'}" "$VIEW" || lw_fail "the page lacks the text: $t"
done
# the button and its sentences (R131, R131a, R131c)
for t in 'Use backup Wi-Fi now' 'Already trying backup Wi-Fi.' \
    'Backup Wi-Fi could not be started. Try again in a minute.' 'Checking 4G…' \
    'Trying backup networks. This can take up to 3 minutes. This page updates by itself.' \
    'No result yet. Reload this page in a minute.' 'None of the saved networks works right now.' \
    'Tries the saved networks now, in the order below, instead of waiting up to 10 minutes.' "Devices on this router\\'s 2.4 GHz Wi-Fi may briefly disconnect."; do
    grep -qF -- "$t" "$LIB" || lw_fail "the shared file lacks the text: $t"
done
# R131e to R131i: the question, Back to 4G and their sentences, word for word
for t in 'Back to 4G' 'Leaving backup Wi-Fi…' 'Back on 4G.' 'Leaving backup Wi-Fi failed. The router tries again within 5 minutes.' \
    '4G is down now. Back to 4G works once 4G is back.' 'Use backup Wi-Fi anyway?' \
    '4G works now. The router uses the first saved network that works and stays on it until you click Back to 4G, the router restarts or that network stops working. Devices on its 2.4 GHz Wi-Fi reconnect.' \
    "Leaves the backup network now; the internet goes through 4G again. Devices on this router\\'s 2.4 GHz Wi-Fi may briefly disconnect."; do
    grep -qF -- "$t" "$LIB" || lw_fail "the shared file lacks the text: $t"
done
! grep -qF 'remove the network and add it again' "$VIEW" || lw_fail "the page still tells the owner to remove and add again to change a password (R118f)"
! grep -qF 'Backup Wi-Fi is used only while 4G is down' "$LIB" "$VIEW" || lw_fail "the refusal of R131 for 4G working is back: the page asks now (R131e)"
grep -q "^'require ui';" "$LIB" || lw_fail "the shared file does not use LuCI's dialog for the question"
grep -q "params: \[ 'confirm' \]" "$LIB" || lw_fail "now does not pass confirm"
grep -q "write(rpcNow, \[true\])" "$LIB" || lw_fail "the second button does not call now with confirm"
grep -q "write(rpcNow, \[\])" "$LIB" || lw_fail "the click does not call now without confirm"
# R131j: Test and its sentences; R118c: the signal as LuCI's icon and the dBm
for t in 'Test this network?' "The router\\'s 2.4 GHz Wi-Fi goes off for up to 30 s and again briefly when the test ends, and its devices reconnect." \
    '4G is down now. Use backup Wi-Fi now tries and keeps a working network.' 'Testing ' '. This takes up to 1 minute. This page updates by itself.' \
    'Test passed' 'icons/signal-' ' dBm'; do
    grep -qF -- "$t" "$VIEW" || grep -qF -- "$t" "$LIB" || lw_fail "the page lacks the text: $t"
done
! grep -qE "'(Good|Fair|Weak)'" "$VIEW" || lw_fail "the page still names the signal in words (R118c)"
# R131k: the word `backup` stands alone in no text of the page, only as `backup Wi-Fi` or `backup network(s)`
! grep -hoE "'[^']* backup[^A-Za-z.-][^']*'" "$VIEW" "$LIB" "$ILIB" "$INT" | grep -vE "backup (Wi-Fi|networks?)|2G backup|3G backup" | grep -q . || lw_fail "a text has the bare word backup (R131k)"
lw_expect_eq "$(grep -c "var LIMIT_MS = 180000;" "$LIB")" 1 "the wait ends after 3 minutes (R131)"
# R128, R128b: the row, the link, the line about 4G, the History mark, and the widget row stays in the shared reader
for t in 'Internet works (backup Wi-Fi)' 'The router returns to 4G by itself.' ' down since '; do
    grep -qF -- "$t" "$ILIB" || lw_fail "the shared words lack: $t"
done
for t in 'Manage backup networks: ' 'Network › Backup Wi-Fi' 'Network, Signal and Ping below are for 4G, not for the backup Wi-Fi.' ' (on backup Wi-Fi)'; do
    grep -qF -- "$t" "$INT" || lw_fail "Status > Internet lacks the text: $t"
done
grep -q "L.url('admin/network/backup-wifi')" "$INT" || grep -q "admin/network/backup-wifi" "$INT" || lw_fail "the link goes elsewhere than the page"

# the button classes of the runbook: LuCI's own; one filled button per group; the narrow-width query is ours
grep -q "btn cbi-button cbi-button-action important" "$LIB" || lw_fail "the click's button lacks LuCI's classes"
grep -q "cbi-button-negative" "$VIEW" || lw_fail "Remove lacks its class"
grep -q "@media (max-width: 600px)" "$VIEW" || lw_fail "the page has no narrow-width rules of its own"
grep -q "@media (max-width: 600px)" "$LIB" || lw_fail "the block has no narrow-width rules of its own"
! grep -qE 'min-height: *44px' <(sed -n '1,/@media (max-width: 600px)/p' "$VIEW") || lw_fail "buttons are 44 px high on a wide screen (runbook 12.7)"
! grep -qE '\.btn[^}]*(height|padding)[^}]*\}' <(sed -n '1,/@media (max-width: 600px)/p' "$VIEW") || lw_fail "the page changes the size of LuCI's buttons on a wide screen"
! grep -qE '\.(btn|cbi-button)[^{]*\{[^}]*(background|color)' "$VIEW" "$LIB" || lw_fail "the files recolour LuCI's buttons"
grep -q '\[data-darkmode="true"\]' "$VIEW" || lw_fail "the page has no dark-mode colours"
# every rule of the page's own style starts under its root or its dialog (colours cannot leak)
rules=$(sed -n '/^var CSS = \[/,/^\]\.join/p' "$VIEW" | grep -E "^\s*'[^@}].*\{" | sed "s/^\s*'//; s/\s*{.*//")
[ -n "$rules" ] || lw_fail "no rules found in the page's style"
bad=$(printf '%s\n' "$rules" | tr ',' '\n' | sed 's/^ *//' | grep -vE '^(\[data-darkmode="true"\] )?\.lwb' || :)
[ -z "$bad" ] || lw_fail "a rule of the page's style is not under .lwb: $bad"
echo ok

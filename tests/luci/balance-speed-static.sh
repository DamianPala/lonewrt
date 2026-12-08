# The files of the Balance and Speed test sections of Status > Internet (SPEC R113 to R114b, R109c, R109d, R89a,
# D394, D395, D401) read as text: the two ACL files parse; each exec line is a call that the module of the page
# makes and that its program accepts (a usage error is exit 2); `state` is in the read group, `query`, `poll` and
# `start` in the write group and nowhere else; every line is an exact command line, no pattern and no bare
# program; the worker `run` of the speed test is in no ACL; the modules run only their program, keep nothing in
# the browser, build no markup from a string, carry no inline style, no address, no `_()`, no confirmation
# step; and the texts of the spec are in them word for word.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup

SRC=/fw/src/files
RES=$SRC/www/luci-static/resources
BAL_ACL=$SRC/usr/share/rpcd/acl.d/lw-balance.json
SPD_ACL=$SRC/usr/share/rpcd/acl.d/lw-speedtest.json
BAL_JS=$RES/lw/balance.js
SPD_JS=$RES/lw/speedtest.js
BAL_ACT=/usr/libexec/lw-balance-action
SPD_ACT=/usr/libexec/lw-speedtest-action
VIEW=$RES/view/status/internet.js

for f in "$BAL_ACL" "$SPD_ACL"; do
    jsonfilter -i "$f" -e '@' >/dev/null || lw_fail "$f is not JSON"
done
[ -x "$SRC$SPD_ACT" ] || lw_fail "the speed test program is not executable"

# group_calls FILE GROUP read|write: the call words of the exec lines of that part, sorted, | after each
group_calls() {
    jsonfilter -i "$1" -e "@[\"$2\"].$3.file" | tr ',' '\n' | sed -n "s/.*$4 \\([a-z]*\\)\".*/\\1/p" | sort | tr '\n' '|'
}
# module_calls FILE: the calls the module makes through fs.exec_direct(ACTION, [...])
module_calls() {
    grep -o "exec_direct(ACTION, \[[^]]*\]" "$1" | sed "s/exec_direct(ACTION, \[//; s/\]//; s/'//g" | sort -u | tr '\n' '|'
}

# the ACL: read for what only reads, write for what changes something or uses the modem
lw_expect_eq "$(group_calls "$BAL_ACL" lw-balance read lw-balance-action)" "state|" "balance: the read entries"
lw_expect_eq "$(group_calls "$BAL_ACL" lw-balance write lw-balance-action)" "poll|query|" "balance: the write entries"
lw_expect_eq "$(group_calls "$SPD_ACL" lw-speedtest read lw-speedtest-action)" "state|" "speed test: the read entries"
lw_expect_eq "$(group_calls "$SPD_ACL" lw-speedtest write lw-speedtest-action)" "start|" "speed test: the write entries"
for pair in "$BAL_ACL lw-balance" "$SPD_ACL lw-speedtest"; do
    set -- $pair
    for k in read write; do
        lw_expect_eq "$(jsonfilter -i "$1" -e "@[\"$2\"].${k}['cgi-io'][0]")" exec "$2 $k: cgi-io exec"
    done
    [ -n "$(jsonfilter -i "$1" -e "@[\"$2\"].description")" ] || lw_fail "$1 has no group $2"
    ! grep -q '[*]' "$1" || lw_fail "a pattern in $1: every line is an exact command line"
done
lw_expect_eq "$(grep -c '"/' "$BAL_ACL")" 3 "balance: no other path than the program's three calls"
lw_expect_eq "$(grep -c '"/' "$SPD_ACL")" 2 "speed test: no other path than the program's two calls"
lw_expect_eq "$(jsonfilter -i "$SPD_ACL" -e "@['lw-speedtest'].read.file['$SPD_ACT']")$(jsonfilter -i "$SPD_ACL" -e "@['lw-speedtest'].write.file['$SPD_ACT']")" "" "no bare program"
! grep -q "speedtest-action run" "$SPD_ACL" || lw_fail "the worker is in the ACL"
# the read group never holds a call that sends an SMS, reads the store or starts a test
! sed -n '/"read"/,/"write"/p' "$BAL_ACL" | grep -qE 'query|poll' || lw_fail "balance: a write call in the read group"
! sed -n '/"read"/,/"write"/p' "$SPD_ACL" | grep -q 'start' || lw_fail "speed test: a write call in the read group"

# the modules: the calls they make are the calls of the ACL, and none is a usage error of its program
lw_expect_eq "$(module_calls "$BAL_JS")" "poll|query|state|" "the calls of lw/balance.js"
lw_expect_eq "$(module_calls "$SPD_JS")" "start|state|" "the calls of lw/speedtest.js"
grep -q "ACTION = '$BAL_ACT'" "$BAL_JS" || lw_fail "lw/balance.js does not run $BAL_ACT"
grep -q "ACTION = '$SPD_ACT'" "$SPD_JS" || lw_fail "lw/speedtest.js does not run $SPD_ACT"
cp -a "$SRC/." /
for a in state query poll; do
    rc=0
    "$BAL_ACT" "$a" >/dev/null 2>&1 || rc=$?
    [ "$rc" != 2 ] || lw_fail "the balance program refuses '$a'"
done
for a in state; do
    rc=0
    "$SPD_ACT" "$a" >/dev/null 2>&1 || rc=$?
    [ "$rc" != 2 ] || lw_fail "the speed test program refuses '$a'"
done
# `start` is not run here: it would start a test; its refusal of a call it does not know is
rc=0
"$SPD_ACT" bogus >/dev/null 2>&1 || rc=$?
lw_expect_eq "$rc" 2 "an unknown call is a usage error"
rc=0
"$SPD_ACT" >/dev/null 2>&1 || rc=$?
lw_expect_eq "$rc" 2 "no call is a usage error"

# the modules: the only way out is their program; nothing kept in the browser; no markup from a string; no
# inline style; no address; English; no confirmation step (D395, R41: none)
for js in "$BAL_JS" "$SPD_JS"; do
    ! grep -qE 'XMLHttpRequest|fetch\(|WebSocket|sendBeacon|request\.(get|post)' "$js" || lw_fail "$js reaches out another way than its program"
    lw_expect_eq "$(grep -c 'rpc\.declare' "$js")" 1 "$js declares one rpc call, session access (D401)"
    ! grep -qE 'localStorage|sessionStorage|document\.cookie' "$js" || lw_fail "$js stores something in the browser"
    ! grep -qE 'innerHTML|outerHTML|insertAdjacentHTML|document\.write|eval\(|new Function' "$js" || lw_fail "$js builds markup from a string (R89a)"
    ! grep -qE "'style':|\.style\b|setAttribute\('style" "$js" || lw_fail "$js has an inline style (R87, R109b)"
    ! grep -qE 'https?://' "$js" || lw_fail "$js names an address (R109a)"
    ! grep -qE "(^|[^A-Za-z_.])_\('" "$js" || lw_fail "$js translates strings (R91d)"
    ! grep -qE '@[A-Z][A-Z0-9_]*@' "$js" || lw_fail "a build placeholder in $js"
    ! grep -qE 'confirm\(|showModal|ui\.' "$js" || lw_fail "$js asks for a confirmation (D395, R41)"
    grep -q "'require baseclass'" "$js" || lw_fail "$js is not a module"
done
! grep -q "ui\.\|showModal" "$VIEW" || lw_fail "the page asks for a confirmation"
# the page loads both and gives both a poll that goes with the view
grep -q "require lw.balance as lwb" "$VIEW" || lw_fail "the page does not load lw/balance.js"
grep -q "require lw.speedtest as lws" "$VIEW" || lw_fail "the page does not load lw/speedtest.js"
grep -q "env.poll.remove" "$BAL_JS" || lw_fail "the balance wait never takes its poll away"
grep -q "env.poll.remove" "$SPD_JS" || lw_fail "the speed test wait never takes its poll away"
# a session without write access gets no button
# D401: each section asks the router whether this session may write to its own group (the menu depends on lw-internet
# only, so the view's own read-only mark would be set for everyone); an error is no
for pair in "$BAL_JS lw-balance" "$SPD_JS lw-speedtest"; do
    set -- $pair
    grep -q "^var GROUP = '$2';" "$1" || lw_fail "$1 does not name the group $2"
    grep -q "sessionAccess('access-group', GROUP, 'write')" "$1" || lw_fail "$1 does not ask for the write part of its group"
    grep -q "object: 'session'" "$1" && grep -q "method: 'access'" "$1" || lw_fail "$1 does not declare session access"
    grep -q "v === true; }, function() { return false; }" "$1" || lw_fail "$1 takes an error or a non-true answer for write access"
    ! grep -q 'hasViewPermission' "$1" || lw_fail "$1 decides read-only from the view's mark"
    grep -q "^'require rpc';" "$1" || lw_fail "$1 does not require rpc"
    grep -q "write === true" "$1" || lw_fail "$1 gives a button without a plain true"
done
grep -q "lwb.canWrite()" "$VIEW" && grep -q "lws.canWrite()" "$VIEW" || lw_fail "the page does not ask both sections for write access with its load"
! grep -q 'hasViewPermission' "$VIEW" || lw_fail "the page decides read-only from the view's mark"

# the texts of R113 to R114b word for word
for t in "Not checked yet" "Check balance" "Waiting for your operator\\'s SMS…" "The SMS could not be sent. Try again in a minute." \
    "No reply yet. Look in Modem › SMS Messages." \
    "Sends an SMS to your mobile operator. No internet needed. If no reply comes, look in " 'Modem › SMS Messages' \
    "Only while this page is open: this image does not check the balance on its own." \
    "Not available for this operator (" 'Balance unavailable right now.'; do
    grep -qF -- "$t" "$BAL_JS" || lw_fail "lw/balance.js lacks the text: $t"
done
for t in "Speed test unavailable right now." "A speed test is already running." "Testing… This takes about 1 minute." \
    "Speed test unavailable on 2G." "Reconnect to the internet to run a speed test." "Available once the first check is done." \
    "The test uses about 330 MB of mobile data and takes about 1 minute." "Run speed test" "Previous today at " \
    ": download " " Mbit/s · upload " " · jitter " " · server " " · used about " "'fast'" "'OK'" "'slow'" "'very slow'" \
    "Speed test failed: it did not finish in time." "Speed test failed: no speedtest.net server answered." \
    "Try again later." "The internet itself does not work either (no answer to ping), try again later." \
    "The internet itself works, try again later." "The internet itself works (ping "; do
    grep -qF -- "$t" "$SPD_JS" || lw_fail "lw/speedtest.js lacks the text: $t"
done
# R129: over a backup network the note names it, and the result row says where the test went; the old refusal is gone
for t in "The test runs over backup Wi-Fi " ", uses about 330 MB of its data and takes about 1 minute." "Through:" "backup Wi-Fi "; do
    grep -qF -- "$t" "$SPD_JS" || lw_fail "lw/speedtest.js lacks the text: $t"
done
! grep -qF "The speed test measures 4G" "$SPD_JS" || lw_fail "lw/speedtest.js still refuses a test over backup Wi-Fi (R129)"
! grep -qE "backup:" "$SPD_JS" || lw_fail "lw/speedtest.js still has the refusal code backup"
# the cost sentence stands above the button in the layout
cost=$(grep -n "data-lw': 'cost'" "$SPD_JS" | head -n 1 | cut -d: -f1)
run=$(grep -n "data-lw': 'run'" "$SPD_JS" | head -n 1 | cut -d: -f1)
{ [ -n "$cost" ] && [ -n "$run" ] && [ "$cost" -lt "$run" ]; } || lw_fail "the cost sentence is not above the button"
# the menu entry still needs one group only; the sections are in the same page
lw_expect_eq "$(jsonfilter -i "$SRC/usr/share/luci/menu.d/lw-internet.json" -e '@["admin/status/internet"].depends.acl[0]')" lw-internet "the menu group"
echo ok

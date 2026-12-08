#!/usr/bin/env bash
# The button `Use backup Wi-Fi now` and what shows while a backup network carries the internet (SPEC R131 to R131d,
# R128, R128a, R128b, R111c, R110, R40b, R109a, R89a) in a headless browser, with the real luci.js and cbi.js: the
# block on Network > Backup Wi-Fi and in Connection of Status > Internet (when it shows, its states, the refusal
# of each word of the router, the polling to the outcome and its end after 3 minutes, a page that loses the router,
# a page opened during a click, read-only and a session without the group), and the verdict of the widget, of the
# page and of History while a network is in use, above the SIM, EDGE and start-up rows, with a hostile name as
# text and `~` where the clock was not set. The time is a stand-in (Date.now), so 3 minutes take no time.
# LW_LUCI_INT_DIR points at another copy of the files, to see the test fail on it.
LWT_NAME=bk-click
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"

[ -f "$RES/lw/backup.js" ] || fail "no lw/backup.js"
open_page
PAGE='[data-lw=page]'
BLOCK='[data-lw=usenow-block]'
BTN='[data-lw=usenow]'
STATUS='[data-lw=usenow-status]'
click() { js "document.querySelector('$1').click(); true" >/dev/null; }
mount() { mount_backup "${2:-lwiBase(7)}" "window.lwbFake($1)"; }
mount_int() { mount_page "${2:-lwiBase(7)}" "window.lwbFake($1)"; }
st() { q "$BLOCK $STATUS"; }
polls() { js 'window.lwiPolls.map(function(p) { return p.s; }).sort(function(a, b) { return b - a; }).join()'; }
# a state while a network is in use: row ROW of the cellular side, the network NAME, 4G down since LOCAL
bkinfo() { echo "lwiBase($1, { backup: { active: true, ssid_hex: lwbHex($2), since: lwiSince('2027-01-15 07:50'), down: lwiSince('$3') } })"; }
LIST3="{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk')] }"
js "var real = Date.now; window.lwNow = 1800000000000; Date.now = function() { return window.lwNow; }; true" >/dev/null

# --- when the button shows (R131, R131d) ---------------------------------------------------------------------------------------------------------
mount "{ list: [lwbN('Office-2G', 'psk', 'Worked last time')] }"
expect "the page shows the button and its hint above the list, 4G working" "$(q "$BLOCK $BTN")|$(js "document.querySelector('$BTN').className")" "Use backup Wi-Fi now|btn cbi-button cbi-button-action important"
expect "the hint of the page while 4G works: that this asks first (R131e)" "$(q "$BLOCK [data-lw=usenow-hint]")" "4G works, so this asks first. It moves the router to the first saved network that works, in the order below, until you click Back to 4G. Devices on this router's 2.4 GHz Wi-Fi may briefly disconnect."
mount "{ list: [lwbN('Office-2G', 'psk', 'Worked last time')] }" "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })"
expect "the hint of the page while 4G is down" "$(q "$BLOCK [data-lw=usenow-hint]")" "Tries the saved networks now, in the order below, instead of waiting up to 10 minutes. Devices on this router's 2.4 GHz Wi-Fi may briefly disconnect."
expect "the button stands above the saved networks" "$(js "var b = document.querySelector('$BTN'), l = document.querySelector('$PAGE [data-lw=saved]'); !!(b.compareDocumentPosition(l) & Node.DOCUMENT_POSITION_FOLLOWING)")" true
expect "the status region is in the page from the start, empty" "$(js "var e = document.querySelector('$BLOCK $STATUS'); e.getAttribute('role') + '|' + e.textContent")" "status|"
expect "no click yet, no call of it" "$(js 'window.lwbR.log.length')" 0
mount '{}'
expect "no network saved: no button" "$(has "$BTN")" false
mount_backup 'lwiBase(7)' "window.lwiReadOnly = true; window.lwbFake({ list: [lwbN('Office-2G', 'psk')] })"
expect "read-only: no button" "$(has "$BTN")" false
js 'window.lwiReadOnly = false; true' >/dev/null
mount '{ unreadable: true, list: [lwbN("Office-2G", "psk")] }'
expect "an unreadable list: no button" "$(has "$BTN")" false
mount "{ list: [lwbN('Office-2G', 'psk', 'In use')] }" "$(bkinfo 6 "'Office-2G'" '2027-01-15 06:50')"
expect "a network in use: the verdict of the widget instead of the button" "$(has "$BTN")|$(q "$PAGE [data-lw=lead] [data-lw=verdict]")|$(q "$PAGE [data-lw=lead] [data-lw=descr]")" "false|Internet works (backup Wi-Fi)|Through Office-2G. 4G down since 06:50. The router returns to 4G by itself."
expect "the row of the network in use says In use, in green" "$(js "var o = document.querySelector('$PAGE [data-lw=outcome]'); o.textContent + '|' + o.className")" "In use|lwi-ok"
mount "{ list: [lwbN('Office-2G', 'psk', 'In use')] }" 'lwiBase(7)'
expect "the list says In use but the state cannot say so: no button either" "$(has "$BTN")" false

# --- the refusals, one sentence for each word of the router (R131, R131a) ------------------------------------------------------------------------
mount "$LIST3"
refuse() { # WORD EXPECTED
    js "window.lwbR.nowReply = { ok: false, error: '$1' }; true" >/dev/null
    click "$BTN"
    wait_for "document.querySelector('$BLOCK $STATUS').textContent !== '' && !document.querySelector('$BTN').disabled" || fail "no refusal for $1"
    expect "refusal $1" "$(st)" "$2"
    expect "refusal $1: no polling, the button usable again" "$(polls)|$(js "document.querySelector('$BTN').classList.contains('spinning')")" "30|false"
}
refuse busy "Already trying backup Wi-Fi."
refuse active "Backup Wi-Fi is in use already."
refuse error "Backup Wi-Fi could not be started. Try again in a minute."
refuse something-new "Backup Wi-Fi could not be started. Try again in a minute."
expect "a refusal is plain text, not a red notification" "$(js 'window.lwNotes.length')" 0
js "window.lwbRep.now = function() { return Promise.reject(new Error('no')); }; true" >/dev/null
click "$BTN"
wait_for "document.querySelector('$BLOCK $STATUS').textContent === 'Backup Wi-Fi could not be started. Try again in a minute.' && !document.querySelector('$BTN').disabled" || fail "a call that fails is not a refusal sentence"

# --- the click: checking, trying, the outcome (R131, R131c) --------------------------------------------------------------------------------------------------
mount "$LIST3"
js 'window.lwbHold = "now"; true' >/dev/null
click "$BTN"
expect "while the router checks 4G: the button spins and is off, the words say what happens" "$(js "var b = document.querySelector('$BTN'); b.disabled + '|' + b.classList.contains('spinning')")|$(st)" "true|true|Checking 4G…"
click "$BTN"
js 'window.lwbR.click = { state: "running", result: "", at: 1800000000 }; window.lwbRelease(); true' >/dev/null
wait_for "document.querySelector('$BLOCK $STATUS').textContent.indexOf('Trying') === 0" || fail "no trying text"
expect "trying: the sentence of R131" "$(st)" "Trying backup networks. This can take up to 3 minutes. This page updates by itself."
expect "one call of the worker, a second click while it waited did nothing" "$(js "window.lwbR.log.filter(function(l) { return l === 'now'; }).length")" 1
expect "the button stays off, and the page reads every 5 s besides its own 30 s" "$(js "document.querySelector('$BTN').disabled")|$(polls)" "true|30,5"
tick_page
expect "a read while it runs: still trying, nothing repainted away" "$(st)|$(has "$BTN")" "Trying backup networks. This can take up to 3 minutes. This page updates by itself.|true"
# 4G is down (no cellular status to say so here); the first network is in range now and nothing else: the list shows what the router says
js "window.lwbR.list[1].outcome = 'Trying now'; window.lwbR.trying = true; true" >/dev/null
tick_page
expect "the outcome of the network being tried shows in the list" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=outcome]'), function(o) { return o.textContent; }).join('|')")" "Worked last time|Trying now|Not tried yet"
# a network works: the click's file says done, the status says in use
js "window.lwbR.list[1].outcome = 'In use'; window.lwbR.trying = false; window.lwbR.click = { state: 'done', result: 'in_use', at: 1800000030 }; window.lwiReply = $(bkinfo 6 "'Cafe-Guest'" '2027-01-15 06:50'); true" >/dev/null
tick_page
expect "in use: the verdict replaces the button, the poll of the block is gone" "$(has "$BTN")|$(q "$PAGE [data-lw=lead] [data-lw=verdict]")|$(polls)" "false|Internet works (backup Wi-Fi)|30"
expect "the status region of the block does not show the old words" "$(has "$STATUS")" false

# none works: every reason shows beside its network (R131)
mount "$LIST3"
click "$BTN"
wait_for "document.querySelector('$BLOCK $STATUS').textContent.indexOf('Trying') === 0" || fail "no trying text"
js "window.lwbR.list[0].outcome = 'Wrong password'; window.lwbR.list[1].outcome = 'Same address range as this router'; window.lwbR.list[2].outcome = 'Needs a sign-in page'; window.lwbR.click = { state: 'done', result: 'none', at: 1800000090 }; true" >/dev/null
tick_page
expect "none works: the sentence, the poll ended, the button back" "$(st)|$(polls)|$(js "document.querySelector('$BTN').disabled")" "None of the saved networks works right now. See Last try for each network.|30|false"
expect "the reasons are in the list" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=outcome]'), function(o) { return o.textContent; }).join('|')")" "Wrong password|Same address range as this router|Needs a sign-in page"
# the worker was cut off: an error
mount "$LIST3"
click "$BTN"
wait_for "document.querySelector('$BLOCK $STATUS').textContent.indexOf('Trying') === 0" || fail "no trying text"
js "window.lwbR.click = { state: 'done', result: 'error', at: 1800000200 }; true" >/dev/null
tick_page
expect "a cut-off worker: said in words, button back" "$(st)|$(js "document.querySelector('$BTN').disabled")" "Trying backup Wi-Fi did not finish. Try again in a minute.|false"

# --- 3 minutes without an outcome (R131) ------------------------------------------------------------------------------------------------------------------------------
mount "$LIST3"
click "$BTN"
wait_for "document.querySelector('$BLOCK $STATUS').textContent.indexOf('Trying') === 0" || fail "no trying text"
js 'window.lwNow += 179000; true' >/dev/null
tick_page
expect "just under 3 minutes: still trying" "$(st | cut -c1-10)" "Trying bac"
js 'window.lwNow += 2000; true' >/dev/null
tick_page
expect "after 3 minutes: the terminal sentence, the quick poll ended, the button usable" "$(st)|$(polls)|$(js "document.querySelector('$BTN').disabled")" "No result yet. Reload this page in a minute.|30|false"
# R131c: the tries went on, the outcome shows at the next refresh
js "window.lwbR.list[2].outcome = 'In use'; window.lwbR.click = { state: 'done', result: 'in_use', at: 1800000170 }; window.lwiReply = $(bkinfo 6 "'Hotspot-Phone'" '2027-01-15 06:50'); true" >/dev/null
tick_page
expect "the outcome that comes after the wait shows at the next refresh" "$(has "$BTN")|$(q "$PAGE [data-lw=lead] [data-lw=verdict]")" "false|Internet works (backup Wi-Fi)"

# --- a page that loses the router during the tries (R122b, R131c) --------------------------------------------------------------------------------------------------
mount "$LIST3"
click "$BTN"
wait_for "document.querySelector('$BLOCK $STATUS').textContent.indexOf('Trying') === 0" || fail "no trying text"
js "window.lwbRep.read = 'reject'; true" >/dev/null
tick_page
expect "no answer: it says so and keeps asking" "$(st)|$(polls)" "The router does not answer right now. If this device uses the router's 2.4 GHz Wi-Fi, it may be reconnecting; the router keeps trying.|30,5"
expect "no answer: the last good list stays, not the sentence of an unreadable list (runbook 3.6)" "$(has "$PAGE [data-lw=unreadable]")|$(has "$PAGE [data-lw=list]")" "false|true"
js "window.lwiReply = 'reject'; window.lwNow += 181000; true" >/dev/null
tick_page
expect "no answer for 3 minutes: the terminal sentence" "$(st)|$(polls)" "No result yet. Reload this page in a minute.|30"

# --- a page opened while a click runs keeps waiting for the rest (R131c) ----------------------------------------------------------------------------------------
mount "{ list: [lwbN('Office-2G', 'psk')], click: { state: 'running', result: '', at: 1800000000 } }"
expect "a click that runs is waited for, the quick poll is on" "$(st)|$(polls)|$(js "document.querySelector('$BTN').disabled")" "Trying backup networks. This can take up to 3 minutes. This page updates by itself.|30,5|true"
mount "{ list: [lwbN('Office-2G', 'psk')], click: { state: 'done', result: 'none', at: 1800000000 } }"
expect "a click that ended before shows nothing" "$(st)|$(polls)" "|30"

# --- Status > Internet: the block in Connection after the verdict (R131, R128b) --------------------------------------------------------------------------------------
CONN='[data-lw=connection]'
mount_int "$LIST3" "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })"
expect "the verdict, then the button, then Last check" "$(js "[].map.call(document.querySelectorAll('$CONN > *'), function(e) { return e.getAttribute('data-lw') || e.tagName.toLowerCase(); }).slice(0, 5).join()")" "h3,verdict,descr,usenow-block,lastcheck"
expect "the hint that there is nothing to do yet is left out while the button shows" "$(q "$CONN [data-lw=descr]")" "Since 07:43. The router is trying to reconnect."
expect "the hint of Connection links to the page" "$(js "var a = document.querySelector('$BLOCK [data-lw=usenow-hint] a'); a.textContent + '|' + a.getAttribute('href')")" "Network › Backup Wi-Fi|/cgi-bin/luci/admin/network/backup-wifi"
expect "its words" "$(q "$BLOCK [data-lw=usenow-hint]")" "Tries the saved networks of Network › Backup Wi-Fi now, instead of waiting up to 10 minutes. Devices on this router's 2.4 GHz Wi-Fi may briefly disconnect."
expect "the button is the one filled button of the section, no Try again beside it" "$(js "document.querySelectorAll('$CONN .important').length")|$(has '[data-lw=retry]')" "1|false"
expect "the page reads the list besides its three programs" "$(js 'window.lwbCalls.map(function(c) { return c.split(" ")[0]; }).join()')" "read"
click "$BTN"
wait_for "document.querySelector('$BLOCK $STATUS').textContent.indexOf('Trying') === 0" || fail "no trying text on the Internet page"
expect "Internet: the same words, polling every 5 s besides its 30 s" "$(st)|$(polls)" "Trying backup networks. This can take up to 3 minutes. This page updates by itself.|30,5"
js "window.lwbR.list[0].outcome = 'Wrong password'; window.lwbR.list[1].outcome = 'Not in range'; window.lwbR.list[2].outcome = 'Could not connect'; window.lwbR.click = { state: 'done', result: 'none', at: 1800000090 }; true" >/dev/null
tick_page
expect "none works: the sentence and the reason of each network" "$(st)|$(js "[].map.call(document.querySelectorAll('$BLOCK [data-lw=usenow-out] li'), function(l) { return l.textContent; }).join('|')")" "None of the saved networks works right now:|Office-2G: Wrong password|Cafe-Guest: Not in range|Hotspot-Phone: Could not connect"
expect "a space or a colon between a name and its reason: they do not run together" "$(js "document.querySelector('$BLOCK [data-lw=usenow-out] li').textContent.indexOf('Office-2G: ') === 0")" true
mount_int "$LIST3" "lwiBase(7)"
expect "4G working: the button shows, and no sentence of row 6 to leave out" "$(has "$BTN")|$(q "$CONN [data-lw=verdict]")" "true|Internet works"
mount_int '{}' "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })"
expect "no saved network: no button, nothing about backup, the hint stays" "$(has "$BTN")|$(has '[data-lw=manage]')|$(q "$CONN [data-lw=descr]")" "false|false|Since 07:43. The router is trying to reconnect. Nothing to do yet."
mount_page "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })" "window.lwiReadOnly = true; window.lwbFake($LIST3)"
expect "read-only: no button, no sentence about it, the hint stays (R131d)" "$(has "$BTN")|$(has '[data-lw=manage]')|$(q "$CONN [data-lw=descr]")|$(js "document.querySelector('$CONN').innerText.indexOf('write access')")" "false|false|Since 07:43. The router is trying to reconnect. Nothing to do yet.|-1"
js 'window.lwiReadOnly = false; true' >/dev/null
mount_page "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })" "window.lwbRep = {}"
expect "a session without the group: no button, no link, the hint stays" "$(has "$BTN")|$(has '[data-lw=manage]')|$(q "$CONN [data-lw=descr]")" "false|false|Since 07:43. The router is trying to reconnect. Nothing to do yet."

# --- Status > Internet while a network is in use (R128b, R111c) ---------------------------------------------------------------------------------------------------------
mount_int "{ list: [lwbN('Office-2G', 'psk', 'In use')] }" "$(bkinfo 6 "'Office-2G'" '2027-01-15 06:50')"
expect "the verdict of the widget" "$(q "$CONN [data-lw=verdict]")|$(q "$CONN [data-lw=descr]")" "Internet works (backup Wi-Fi)|Through Office-2G. 4G down since 06:50. The router returns to 4G by itself."
expect "the link to the page" "$(q "$CONN [data-lw=manage]")|$(js "document.querySelector('$CONN [data-lw=manage] a').getAttribute('href')")" "Manage backup networks: Network › Backup Wi-Fi|/cgi-bin/luci/admin/network/backup-wifi"
expect "the line that the rows are for 4G, above them" "$(q "$CONN [data-lw=cellular-note]")|$(js "var n = document.querySelector('$CONN [data-lw=cellular-note]'), r = document.querySelector('$CONN [data-lw=rows]'); !!(n.compareDocumentPosition(r) & Node.DOCUMENT_POSITION_FOLLOWING)")" "Network, Signal and Ping below are for 4G, not for the backup Wi-Fi.|true"
expect "no button while a network is in use" "$(has "$BTN")" false
expect "the rows stay the cellular ones" "$(js "[].map.call(document.querySelectorAll('$CONN [data-lw=rows] .tr'), function(r) { return r.children[0].textContent; }).join()")" "Network,Signal,Ping"
mount_int "{ list: [lwbN('Office-2G', 'psk', 'In use')] }" "lwiBase(6, { since: lwiSince('2027-01-15 06:50'), outage: { state: 'open', start: { at: 1799999000, local: '2027-01-15 06:50', approx: false }, dur: 0, dur_approx: false, restarts: 0 }, backup: { active: true, ssid_hex: lwbHex('Office-2G'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })"
expect "History marks the outage carried by backup Wi-Fi" "$(js "document.querySelector('[data-lw=history] .tr').children[1].textContent")" "Now, since 06:50 (on backup Wi-Fi)"
mount_int "{ list: [lwbN('Office-2G', 'psk', 'In use')] }" "lwiBase(4, { network: 'EDGE', radio: '2g', since: lwiSince('2027-01-15 06:50'), outage: { state: 'open', start: { at: 1799999000, local: '2027-01-15 06:50', approx: false }, dur: 0, dur_approx: false, restarts: 0 }, backup: { active: true, ssid_hex: lwbHex('Office-2G'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })"
expect "the mark is in place of the EDGE suffix" "$(js "document.querySelector('[data-lw=history] .tr').children[1].textContent")" "Now, since 06:50 (on backup Wi-Fi)"
mount_int "{ list: [lwbN('Office-2G', 'psk', 'Worked last time')] }" "lwiBase(4, { network: 'EDGE', radio: '2g', since: lwiSince('2027-01-15 06:50'), outage: { state: 'open', start: { at: 1799999000, local: '2027-01-15 06:50', approx: false }, dur: 0, dur_approx: false, restarts: 0 } })"
expect "without a network in use the EDGE suffix stays" "$(js "document.querySelector('[data-lw=history] .tr').children[1].textContent")" "Now, since 06:50 (on 2G)"
mount_page "$(bkinfo 6 "'Office-2G'" '2027-01-15 06:50')" "window.lwiReadOnly = true; window.lwbFake({ list: [lwbN('Office-2G', 'psk', 'In use')] })"
expect "read-only while in use: the state shows, with the link, and no button" "$(q "$CONN [data-lw=verdict]")|$(has '[data-lw=manage]')|$(has "$BTN")" "Internet works (backup Wi-Fi)|true|false"
js 'window.lwiReadOnly = false; true' >/dev/null

# --- the Overview widget (R128, R128a, R40b) -------------------------------------------------------------------------------------------------------------------------------
widget() { mount_widget "$1"; }
WV='[data-lw=widget] [data-lw=verdict]'
WD='[data-lw=widget] [data-lw=descr]'
widget "$(bkinfo 6 "'Hotspot-Phone'" '2027-01-15 06:50')"
expect "the row: words, class" "$(q "$WV")|$(js "document.querySelector('$WV').className")" "Internet works (backup Wi-Fi)|lwi-verdict lwi-warn"
expect "its detail" "$(q "$WD")" "Through Hotspot-Phone. 4G down since 06:50. The router returns to 4G by itself."
expect "the link to the details stays" "$(q '[data-lw=details]')" "View connection details"
widget "lwiBase(6, { since: lwiSince('2027-01-15 06:40'), backup: { active: true, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })"
expect "4G down since: the repair's first offline cycle first" "$(q "$WD")" "Through Hotspot-Phone. 4G down since 06:40. The router returns to 4G by itself."
widget "lwiBase(6, { since: lwiSince('2027-01-15 06:40', true), backup: { active: true, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })"
expect "~ where the clock was not set (R40b)" "$(q "$WD")" "Through Hotspot-Phone. 4G down since ~06:40. The router returns to 4G by itself."
widget "lwiBase(7, { backup: { active: true, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50', true) } })"
expect "no failure yet, a click: the time of the click's check, with ~ when it was not set" "$(q "$WD")" "Through Hotspot-Phone. 4G down since ~06:50. The router returns to 4G by itself."
widget "lwiBase(7, { backup: { active: true, ssid_hex: lwbHex('Hotspot-Phone'), since: { at: 0, local: '', approx: false }, down: { at: 0, local: '', approx: false } } })"
expect "no time known: the sentence about the time is left out, not guessed" "$(q "$WD")" "Through Hotspot-Phone. The router returns to 4G by itself."
# above the SIM row, the EDGE row and the start-up row (R128): a SIM fault or the first 10 minutes do not hide that the internet works
BKX="backup: { active: true, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') }"
for row in 2 3 4 5 6 7; do
    widget "lwiBase($row, { sim_pin: true, network: 'EDGE', radio: 'lte', $BKX })"
    expect "row $row of the table, with a backup network in use: the backup row" "$(q "$WV")" "Internet works (backup Wi-Fi)"
done
widget "lwiBase(1, { $BKX })"
expect "a status that cannot be read stays row 1 (the backup lines are no good then)" "$(q "$WV")" "Internet status unavailable"
widget "lwiBase(6, { backup: { active: false, ssid_hex: '', since: lwiSince('', false), down: lwiSince('', false) } })"
expect "no backup network: the table of R110 as before" "$(q "$WV")" "Internet does not work"
widget "lwiBase(6, { backup: { active: true, ssid_hex: 'zz', since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })"
expect "a name that is not hex is no network" "$(q "$WV")" "Internet does not work"
js "window.lwiReply = lwiBase(6, { $BKX }); window.lwiWidgetTick(); true" >/dev/null
wait_for 'window.lwiDone === true' || fail "no tick"
expect "the widget is the same node after a tick, never empty" "$(has '[data-lw=widget]')" true

# --- hostile names, as text, in the widget, the page and the verdict (R109a, R89a) ------------------------------------------------------------------------------------------
js "window.EVIL = '<img src=x onerror=lwbXss=1>'; window.RTL = 'אבג‮evil'; true" >/dev/null
for name in EVIL RTL; do
    widget "$(bkinfo 6 "$name" '2027-01-15 06:50')"
    expect "the widget shows $name as text" "$(js "document.querySelector('$WD').textContent === 'Through ' + $name + '. 4G down since 06:50. The router returns to 4G by itself.'")" true
    expect "no element came out of the name" "$(js 'document.querySelectorAll("[data-lw=widget] img").length')" 0
    mount_int "{ list: [lwbN($name, 'psk', 'In use')] }" "$(bkinfo 6 "$name" '2027-01-15 06:50')"
    expect "Status > Internet shows $name as text" "$(js "document.querySelector('$CONN [data-lw=descr]').textContent === 'Through ' + $name + '. 4G down since 06:50. The router returns to 4G by itself.'")" true
    mount "{ list: [lwbN($name, 'psk', 'In use')] }" "$(bkinfo 6 "$name" '2027-01-15 06:50')"
    expect "the page shows $name as text, in the verdict and the list" "$(js "document.querySelector('[data-lw=lead] [data-lw=descr]').textContent === 'Through ' + $name + '. 4G down since 06:50. The router returns to 4G by itself.' && document.querySelector('[data-lw=row] [data-lw=name]').textContent === $name")" true
done
sleep 1
expect "no script ran" "$(js 'window.lwbXss === undefined')" true
# a name that is not UTF-8 (the router's own list says `[SSID <hex>]` for it, B1): the widget does the same, never a guess
widget "lwiBase(6, { backup: { active: true, ssid_hex: 'ff01', since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })"
expect "bytes that are not text" "$(q "$WD")" "Through [SSID ff01]. 4G down since 06:50. The router returns to 4G by itself."
# a name of 32 bytes
widget "$(bkinfo 6 "'0123456789012345678901234567890A'" '2027-01-15 06:50')"
expect "a name of 32 bytes" "$(q "$WD")" "Through 0123456789012345678901234567890A. 4G down since 06:50. The router returns to 4G by itself."
echo ok

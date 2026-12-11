#!/usr/bin/env bash
# The Speed test section of Status > Internet (SPEC R114 to R114b, R41, R41a, R41c, R109c, R89a, D395, D401) in a
# headless browser, with the real luci.js and cbi.js and stand-ins for the answers of lw-speedtest-action: the cost
# sentence above the button and no dialog; the click, `Testing… This takes about 1 minute.` and the result within
# the polls; a page opened while a test runs, and its result after it; each case of R114a in place of the button,
# from the state and from a refusal of the start whatever the page showed; the result words of R114 with the
# verdict thresholds of R41a, `used about <n> MB` only when it is there, `Previous today at <HH:MM>`, the failure
# with the ping verdict; a result of an earlier day shown only to a page that saw the test run; a read-only
# session with the state, the result and no button; hostile names as text. LW_LUCI_INT_DIR points at another
# copy of the files, to see the test fail on it.
LWT_NAME=int-speed
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"

open_page
SEC='[data-lw=speedtest]'
STATE="window.lwiRep['lw-speedtest-action state']"
START="window.lwiRep['lw-speedtest-action start']"
mount() { mount_page 'lwiBase(7)' "$STATE = $1; ${2:-}"; }
count() { js "lwiCount('$1')"; }
btn() { js "var b = document.querySelector('$SEC [data-lw=run]'); b ? (b.disabled ? 'disabled' : 'enabled') : 'none'"; }
fast() { js 'window.lwiPolls.length'; }
tick() { js 'window.lwiTick()' >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"; }
refusal() { q "$SEC [data-lw=refusal]"; }
rows() { js "[].map.call(document.querySelectorAll('$SEC [data-lw=result] .tr'), function(r) { return r.children[0].textContent + '=' + r.children[1].textContent; }).join('|')"; }
click() { js "document.querySelector('$SEC [data-lw=run]').click(); true" >/dev/null; }

COST="The test uses about 330 MB of mobile data and takes about 1 minute."

# --- an idle section: the cost above the button, no dialog (R114, D395) -------------------------------------------------
mount 'lwsBase()'
expect "the section is after Balance" "$(js '[].map.call(document.querySelectorAll(".lwi .cbi-section"), function(s) { return s.firstElementChild.textContent; }).join("|")')" "Connection|History|Balance|Speed test|Firmware information"
expect "the cost, word for word" "$(q "$SEC [data-lw=cost]")" "$COST"
expect "the button, its classes" "$(q "$SEC [data-lw=run]")|$(js "document.querySelector('$SEC [data-lw=run]').className")" "Run speed test|btn cbi-button cbi-button-action important"
expect "the cost stands above the button" "$(js "var c = document.querySelector('$SEC [data-lw=cost]'), b = document.querySelector('$SEC [data-lw=run]'); !!(c.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING)")" true
expect "no result, no refusal, no wait" "$(has "$SEC [data-lw=result]")|$(has "$SEC [data-lw=refusal]")|$(has "$SEC [data-lw=testing]")" "false|false|false"
expect "no dialog and no fast poll" "$(js 'document.querySelectorAll("[role=dialog], .modal").length')|$(fast)" "0|1"
expect "the page read the state, not more" "$(js 'window.lwiCalls.filter(function(c) { return c.indexOf("speedtest") > 0; }).join()')" "/usr/libexec/lw-speedtest-action state json"

# --- the click: at once, a wait, the result (R114) -----------------------------------------------------------------------------
RUNNING="lwsBase({ available: false, reason: 'running', running: true, by: 'luci' })"
mount 'lwsBase()' "$START = { ok: true, code: 'started' }"
js "window.lwiRepHold = 'lw-speedtest-action start'; true" >/dev/null
click
wait_for "window.lwiCount('lw-speedtest-action start') === 1" || fail "the click made no call"
expect "the call is the exact start" "$(js 'window.lwiCalls.filter(function(c) { return c.indexOf("start") > 0; }).join()')" "/usr/libexec/lw-speedtest-action start json"
expect "while the start is out the button is disabled" "$(btn)" disabled
js "document.querySelector('$SEC [data-lw=run]').click(); true" >/dev/null
expect "a second click sends nothing" "$(count 'lw-speedtest-action start')" 1
js "$STATE = $RUNNING; window.lwiRepRelease(); true" >/dev/null
wait_for "document.querySelector('$SEC [data-lw=testing]') !== null" || fail "no wait after the start"
expect "the wait: its words" "$(q "$SEC [data-lw=testing]")" "Testing… This takes about 1 minute."
expect "no button, no cost sentence while it runs" "$(btn)|$(has "$SEC [data-lw=cost]")" "none|false"
expect "the wait has its own poll beside the page's" "$(fast)" 2
RES="lwsOk()"
js "$STATE = lwsBase({ result: $RES }); true" >/dev/null
tick
expect "the result: Download with its verdict, Upload" "$(rows)" "Download=62 Mbit/s · fast|Upload=18 Mbit/s"
expect "the line under it" "$(q "$SEC [data-lw=detail]")" "Ping 38 ms · jitter 4 ms · server Example ISP, Exampletown, 12 km · used about 320 MB"
expect "no wait left, the button and the cost are back" "$(has "$SEC [data-lw=testing]")|$(btn)|$(q "$SEC [data-lw=cost]")" "false|enabled|$COST"
expect "the poll of the wait is gone, the page's stays" "$(fast)" 1
expect "a first test of the day has no Previous" "$(has "$SEC [data-lw=previous]")" false

# --- the result words (R114, R41a) -------------------------------------------------------------------------------------------------
verdict_of() { mount "lwsBase({ result: lwsOk({ download: $1 }) })"; rows; }
expect "50 is fast" "$(verdict_of 50)" "Download=50 Mbit/s · fast|Upload=18 Mbit/s"
expect "49 is OK" "$(verdict_of 49)" "Download=49 Mbit/s · OK|Upload=18 Mbit/s"
expect "10 is OK" "$(verdict_of 10)" "Download=10 Mbit/s · OK|Upload=18 Mbit/s"
expect "9 is slow" "$(verdict_of 9)" "Download=9 Mbit/s · slow|Upload=18 Mbit/s"
expect "2 is slow" "$(verdict_of 2)" "Download=2 Mbit/s · slow|Upload=18 Mbit/s"
expect "1 is very slow" "$(verdict_of 1)" "Download=1 Mbit/s · very slow|Upload=18 Mbit/s"
mount "lwsBase({ result: lwsOk({ used_mb: null, jitter: null }) })"
expect "no counters: no used line, no jitter" "$(q "$SEC [data-lw=detail]")" "Ping 38 ms · server Example ISP, Exampletown, 12 km"
mount "lwsBase({ result: lwsOk({ ping: null, distance: null, server: '', upload: null }) })"
expect "values the tool did not give: unknown" "$(q "$SEC [data-lw=detail]")|$(rows)" "Ping unknown · jitter 4 ms · server unknown · used about 320 MB|Download=62 Mbit/s · fast|Upload=unknown"
mount "lwsBase({ result: lwsOk({ prev: { at: '09:20', download: 48, upload: 15 } }) })"
expect "Previous today" "$(q "$SEC [data-lw=previous]")" "Previous today at 09:20: download 48 Mbit/s · upload 15 Mbit/s"
mount "lwsBase({ result: lwsOk({ prev: { at: 'x', download: 48, upload: 15 } }) })"
expect "a previous time that is no time: left out" "$(has "$SEC [data-lw=previous]")" false

# --- a result of an earlier day is shown only to a page that saw the test run (R114b) -----------------------------------------------
mount "lwsBase({ result: lwsOk({ today: false }) })"
expect "yesterday's test: not shown" "$(has "$SEC [data-lw=result]")|$(btn)" "false|enabled"
mount "lwsBase({ result: lwsOk({ today: false, at: '' }) })" "$START = { ok: true, code: 'started' }"
js "$STATE = $RUNNING; true" >/dev/null
click
wait_for "document.querySelector('$SEC [data-lw=testing]') !== null" || fail "no wait"
js "$STATE = lwsBase({ result: lwsOk({ today: false, at: '' }) }); true" >/dev/null
tick
expect "a router with no clock: the page that ran the test shows its result" "$(rows)" "Download=62 Mbit/s · fast|Upload=18 Mbit/s"

# --- a page opened while a test runs (R114a): the sentence, the result when it ends ----------------------------------------------
mount "lwsBase({ available: false, reason: 'running', running: true, by: 'bot' })"
expect "opened mid-test: A speed test is already running." "$(refusal)|$(btn)|$(has "$SEC [data-lw=cost]")" "A speed test is already running.|none|false"
expect "and it waits for the end with a poll of its own" "$(fast)" 2
js "$STATE = lwsBase({ result: lwsOk({ today: false }) }); true" >/dev/null
tick
expect "the test ended: its result, though it is of an earlier day by the clock" "$(rows)|$(btn)|$(fast)" "Download=62 Mbit/s · fast|Upload=18 Mbit/s|enabled|1"

# --- the cases of R114a in place of the button (from the state) --------------------------------------------------------------------
case_of() { # REASON TEXT
    mount "lwsBase({ available: false, reason: '$1' })"
    expect "$1: the sentence of R114a" "$(refusal)" "$2"
    expect "$1: no button, no cost" "$(btn)|$(has "$SEC [data-lw=cost]")" "none|false"
}
case_of unreadable "Speed test unavailable right now."
case_of backup "Speed test unavailable right now."
case_of data_off "Mobile data is off."
case_of edge "Speed test unavailable on 2G."
case_of edge_3g "Speed test unavailable on 3G."
case_of failure "Reconnect to the internet to run a speed test."
case_of no_signal "Available once the first check is done."
case_of 'surprise' "Speed test unavailable right now."
mount "'reject'"
expect "the state cannot be read: its sentence, no button" "$(refusal)|$(btn)" "Speed test unavailable right now.|none"
mount "{ ok: true, code: 'state' }"
expect "an answer that is no state: the same" "$(refusal)" "Speed test unavailable right now."
mount "lwsBase({ ok: false, code: 'state_error' })"
expect "an error answer: the same" "$(refusal)" "Speed test unavailable right now."
mount "lwsBase({ available: false, reason: 'edge', result: lwsOk() })"
expect "a result stays above the sentence" "$(has "$SEC [data-lw=result]")|$(refusal)" "true|Speed test unavailable on 2G."

# --- the router refuses a start whatever the page showed (R114b): the case's own sentence ---------------------------------------------------
refused() { # CODE TEXT
    mount 'lwsBase()' "$START = { ok: false, code: '$1' }"
    js "$STATE = lwsBase({ available: false, reason: '$1', running: $([ "$1" = running ] && echo true || echo false) }); true" >/dev/null
    click
    wait_for "document.querySelector('$SEC [data-lw=refusal]') !== null" || fail "no sentence for the refusal $1"
    expect "refused $1: the sentence" "$(refusal)" "$2"
    expect "refused $1: no button, no wait" "$(btn)|$(has "$SEC [data-lw=testing]")" "none|false"
}
refused running "A speed test is already running."
refused data_off "Mobile data is off."
refused edge "Speed test unavailable on 2G."
refused failure "Reconnect to the internet to run a speed test."
refused no_signal "Available once the first check is done."
refused unreadable "Speed test unavailable right now."
refused state_error "Speed test unavailable right now."
mount 'lwsBase()' "$START = 'reject'"
js "$STATE = lwsBase({ available: false, reason: 'unreadable' }); true" >/dev/null
click
wait_for "document.querySelector('$SEC [data-lw=refusal]') !== null" || fail "no sentence for a refused call"
expect "a call that fails altogether (no access): its sentence" "$(refusal)" "Speed test unavailable right now."
# a refusal because a test runs does not make this page the one that started it
mount 'lwsBase()' "$START = { ok: false, code: 'running' }"
js "$STATE = lwsBase({ available: false, reason: 'running', running: true, by: 'bot' }); true" >/dev/null
click
wait_for "document.querySelector('$SEC [data-lw=refusal]') !== null" || fail "no sentence"
expect "refused because a test runs: not Testing…" "$(has "$SEC [data-lw=testing]")" false

# --- the failure (R114, R41c): what failed and the ping verdict of that test -----------------------------------------------------------------
fail_of() { # REASON NET_PING
    mount "lwsBase({ result: { status: 'fail', at: '2027-01-15 07:30', today: true, reason: '$1', net_ping: '$2' } })"
    echo "$(q "$SEC [data-lw=failure]")|$(q "$SEC [data-lw=failure-ping]")"
}
expect "timeout, internet up" "$(fail_of timeout up)" "Speed test failed: it did not finish in time.|The internet itself works, try again later."
expect "gone, internet down" "$(fail_of gone down)" "Speed test failed: it did not finish in time.|The internet itself does not work either (no answer to ping), try again later."
expect "error, a ping time" "$(fail_of error 21)" "Speed test failed: no speedtest.net server answered.|The internet itself works (ping 21 ms), try again later."
expect "error, no verdict" "$(fail_of error '')" "Speed test failed: no speedtest.net server answered.|Try again later."
expect "a verdict that is no verdict" "$(fail_of error '<b>x</b>')" "Speed test failed: no speedtest.net server answered.|Try again later."
expect "a failure has no rows and the button is there" "$(has "$SEC [data-lw=result]")|$(btn)" "false|enabled"

# --- a session that can only read (D401): the state and the result, no button ------------------------------------------------------------------
mount "lwsBase({ result: lwsOk() })" 'window.lwiReadOnly = true'
expect "read-only: the result" "$(rows)" "Download=62 Mbit/s · fast|Upload=18 Mbit/s"
expect "read-only: no button, no cost" "$(btn)|$(has "$SEC [data-lw=cost]")" "none|false"
expect "read-only: it says so" "$(q "$SEC [data-lw=readonly]")" "This account can only look at this page. Running a speed test needs write access."
mount "$RUNNING" 'window.lwiReadOnly = true'
expect "read-only while a test runs: the sentence, and it reads the state" "$(refusal)|$(fast)" "A speed test is already running.|2"
mount "lwsBase({ available: false, reason: 'edge' })" 'window.lwiReadOnly = true'
expect "read-only: a refusal case shows as for anyone" "$(refusal)" "Speed test unavailable on 2G."
js 'window.lwiReadOnly = false; true' >/dev/null

# --- the router says who may write: `session access` for the group of this section, not the menu's groups (D401) ---------------------------------------
mount 'lwsBase()'
expect "the page asks for the write part of its own group, once" "$(js 'window.lwiAccessCalls.filter(function(c) { return c.indexOf("lw-speedtest") > 0; }).join("|")')" "session access access-group lw-speedtest write"
expect "a session that may write: the button, no read-only text" "$(btn)|$(has "$SEC [data-lw=readonly]")" "enabled|false"
mount 'lwsBase()' "window.lwiAccess = { 'lw-speedtest': false }"
expect "access false for this group: read-only text, no button" "$(btn)|$(q "$SEC [data-lw=readonly]")" "none|This account can only look at this page. Running a speed test needs write access."
mount 'lwsBase()' "window.lwiAccess = { 'lw-speedtest': 'reject' }"
expect "the access call fails: read-only too (no button is the safe side)" "$(btn)|$(has "$SEC [data-lw=readonly]")" "none|true"
mount 'lwsBase()' "window.lwiAccess = { 'lw-speedtest': 'yes' }"
expect "an answer that is not a plain true is no" "$(btn)" none
mount 'lwsBase()' "window.lwiAccess = { 'lw-balance': false }"
expect "the other section's group does not decide this one" "$(btn)" enabled
js 'window.lwiAccess = {}; true' >/dev/null

# --- over backup Wi-Fi (R129, D425): the router does not refuse; the page names the network ------------------------------------------------
BKNOTE() { echo "The test runs over backup Wi-Fi $1, uses about 330 MB of its data and takes about 1 minute."; }
mount "lwsBase({ backup_hex: lwbHex('Hotspot-Phone') })"
expect "a network in use: R129's sentence in place of R114's, word for word" "$(q "$SEC [data-lw=cost]")|$(js "document.querySelectorAll('$SEC [data-lw=cost]').length")" "$(BKNOTE Hotspot-Phone)|1"
expect "the button is there and the cost note of R114 is not" "$(btn)|$(js "document.querySelector('$SEC').textContent.indexOf('mobile data')")" "enabled|-1"
expect "no word of the old refusal (the test measures 4G)" "$(js "document.querySelector('$SEC').textContent.indexOf('measures 4G')")" -1
mount "lwsBase({ backup_hex: '' })"
expect "no network in use: R114's note" "$(q "$SEC [data-lw=cost]")" "$COST"
# the refusals of 2G, 3G and a failure do not apply: the router says available, the page shows the button
mount "lwsBase({ available: true, reason: '', backup_hex: lwbHex('Hotspot-Phone') })"
expect "available while in use (the router dropped the refusals of 2G, 3G and a failure)" "$(btn)|$(has "$SEC [data-lw=refusal]")" "enabled|false"
# the click goes through: no refusal code of the old kind is left
mount "lwsBase({ backup_hex: lwbHex('Hotspot-Phone') })" "$START = { ok: true, code: 'started' }"
js "window.lwiRepHold = 'lw-speedtest-action start'; true" >/dev/null
click
wait_for "window.lwiCount('lw-speedtest-action start') === 1" || fail "the click over backup made no call"
js "$STATE = $RUNNING; window.lwiRepRelease(); true" >/dev/null
wait_for "document.querySelector('$SEC [data-lw=testing]') !== null" || fail "no wait after the start over backup"
expect "a test over backup: the wait of R114" "$(q "$SEC [data-lw=testing]")" "Testing… This takes about 1 minute."
# the result: the first row `Through` = `backup Wi-Fi <network>`, a LuCI label without the colon, and no data used
js "$STATE = lwsBase({ backup_hex: lwbHex('Hotspot-Phone'), result: lwsOk({ through_hex: lwbHex('Hotspot-Phone'), used_mb: null }) }); true" >/dev/null
tick
expect "the result names the network in its first row, then Download and Upload" "$(rows)" "Through=backup Wi-Fi Hotspot-Phone|Download=62 Mbit/s · fast|Upload=18 Mbit/s"
expect "the line under it has no data used (the bytes of wwan0 were not the road)" "$(q "$SEC [data-lw=detail]")" "Ping 38 ms · jitter 4 ms · server Example ISP, Exampletown, 12 km"
expect "the row reads as the spec writes it" "$(js "document.querySelector(' [data-lw=result] .tr').innerText.replace(/\\s+/g, ' ').trim()")" "Through backup Wi-Fi Hotspot-Phone"
# a plain test of 4G afterwards: no row, the data used
js "$STATE = lwsBase({ result: lwsOk({ through_hex: '' }) }); true" >/dev/null
tick
expect "a test of 4G: no Through row, and the data used again" "$(rows)|$(q "$SEC [data-lw=detail]" | grep -c 'used about 320 MB')" "Download=62 Mbit/s · fast|Upload=18 Mbit/s|1"
# the result of a test over backup stays after the network was left: it says where the test went, the cost note is R114's again
js "$STATE = lwsBase({ backup_hex: '', result: lwsOk({ through_hex: lwbHex('Hotspot-Phone'), used_mb: null }) }); true" >/dev/null
tick
expect "a network left: the old result still names it, the note is R114's" "$(rows | cut -d'|' -f1)|$(q "$SEC [data-lw=cost]")" "Through=backup Wi-Fi Hotspot-Phone|$COST"
# a result with no through field (an older router) is a plain result
mount "lwsBase({ result: lwsOk({ used_mb: 320 }) })"
expect "no through field: no row" "$(rows)" "Download=62 Mbit/s · fast|Upload=18 Mbit/s"
# bytes that are not text show as the router's own list shows them
mount "lwsBase({ backup_hex: 'ff01', result: lwsOk({ through_hex: 'ff01', used_mb: null }) })"
expect "a name that is not UTF-8: [SSID <hex>], in the note and in the row" "$(q "$SEC [data-lw=cost]")|$(rows | cut -d'|' -f1)" "$(BKNOTE '[SSID ff01]')|Through=backup Wi-Fi [SSID ff01]"
# a hex that is no name is no network
mount "lwsBase({ backup_hex: 'zz', result: lwsOk({ through_hex: 'not-hex' }) })"
expect "a hex that is no hex: no network, no row" "$(q "$SEC [data-lw=cost]")|$(rows)" "$COST|Download=62 Mbit/s · fast|Upload=18 Mbit/s"
# read-only: the result with its row, no note, no button
mount "lwsBase({ backup_hex: lwbHex('Hotspot-Phone'), result: lwsOk({ through_hex: lwbHex('Hotspot-Phone'), used_mb: null }) })" 'window.lwiReadOnly = true'
expect "read-only over backup: the result names the network, no button, no note" "$(rows | cut -d'|' -f1)|$(btn)|$(has "$SEC [data-lw=cost]")" "Through=backup Wi-Fi Hotspot-Phone|none|false"
js 'window.lwiReadOnly = false; true' >/dev/null
# hostile names: the note, the row, as text
js "window.EVIL_NET = '<img src=x onerror=lwiXss=2>'; window.QUOTE_NET = 'a<b>bold</b>&amp; \"q\" \\'x\\''; true" >/dev/null
for name in EVIL_NET QUOTE_NET; do
    mount "lwsBase({ backup_hex: lwbHex($name), result: lwsOk({ through_hex: lwbHex($name), used_mb: null }) })"
    expect "$name: the note is literal text" "$(js "document.querySelector('$SEC [data-lw=cost]').textContent === 'The test runs over backup Wi-Fi ' + $name + ', uses about 330 MB of its data and takes about 1 minute.'")" true
    expect "$name: the row is literal text" "$(js "document.querySelector('$SEC [data-lw=through]').textContent === 'backup Wi-Fi ' + $name")" true
    expect "$name: no element came out" "$(js 'document.querySelectorAll(".lwi img, .lwi b, .lwi i").length')" 0
done
sleep 0.4
expect "no script of a network name ran" "$(js 'window.lwiXss === undefined')" true

# --- values from the router are text (R89a) -----------------------------------------------------------------------------------------------------
EVIL='<img src=x onerror=window.lwiXss=1>'
mount "lwsBase({ result: lwsOk({ server: '$EVIL', prev: { at: '09:20', download: 1, upload: 2 } }) })"
sleep 0.4
expect "the server name is text" "$(q "$SEC [data-lw=detail]")" "Ping 38 ms · jitter 4 ms · server $EVIL, 12 km · used about 320 MB"
mount "lwsBase({ available: false, reason: '$EVIL' })"
expect "a reason that is no case: the unreadable sentence" "$(refusal)" "Speed test unavailable right now."
sleep 0.4
expect "no script ran, no element came out of a value" "$(js 'window.lwiXss === undefined && !window.lwiUnhandled && document.querySelectorAll(".lwi img, .lwi b").length === 0')" true

# --- the page goes: the poll of the wait goes with it; the test goes on (nothing is called to stop it) ----------------------------------------------
mount "$RUNNING"
tick
js 'window.lwiCalls = []; document.getElementById("mount").textContent = ""; window.lwiTick()' >/dev/null
wait_for 'window.lwiTicked === true' || fail "the last tick did not finish"
expect "both polls are taken away" "$(js 'window.lwiPolls.length')" 0
expect "and nothing was called when the page went" "$(js 'window.lwiCalls.length')" 0
echo ok

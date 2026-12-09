#!/usr/bin/env bash
# The `Test` button of Network > Backup Wi-Fi (SPEC R131j, D423, R131k, R131d, R89a) in a headless browser, with the real luci.js
# and cbi.js and stand-ins for the answers of the router: the button in each row in the order Up, Down, Test, Remove; the question
# (static title, the network's name on its own line, the spec's body, Cancel first and focused, Escape, Cancel and a dialog closed
# from outside call nothing); the call `test <hex>` after the second button; the progress line while the router's record says
# `running`; the outcome in the row and in the line above the list; the refusals (busy, down, active, an unknown word, no answer);
# a page opened during a test; a test that gives no outcome (75 s); a page that loses the router; the button off while 4G is not
# online, with the note above the list; off while a click's tries run; gone while a backup network is in use; read-only sessions
# with no button. The time is a stand-in (Date.now). LW_LUCI_INT_DIR points at another copy of the files, to see the test fail on it.
LWT_NAME=bk-test
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"

[ -f "$RES/lw/backup.js" ] || fail "no lw/backup.js"
open_page
PAGE='[data-lw=page]'
TS='[data-lw=teststatus]'
NOTE='[data-lw=testnote]'
click() { js "document.querySelector('$1').click(); true" >/dev/null; }
mount() { mount_backup "${2:-lwiBase(7)}" "window.lwbFake($1)"; }
ts() { q "$TS"; }
polls() { js 'window.lwiPolls.map(function(p) { return p.s; }).sort(function(a, b) { return b - a; }).join()'; }
dialog() { js "document.body.classList.contains('modal-overlay-active')"; }
mtext() { js "document.querySelector('#modal_overlay .modal').innerText.replace(/\\s+/g, ' ').trim()"; }
hexof() { printf %s "$1" | od -An -tx1 | tr -d ' \n'; }
tcalls() { js "window.lwbCalls.filter(function(c) { return /^test/.test(c); }).join('|')"; }
outcomes() { js "[].map.call(document.querySelectorAll('$PAGE [data-lw=row]'), function(r) { return r.querySelector('[data-lw=name]').textContent + '=' + r.querySelector('[data-lw=outcome]').textContent; }).join('|')"; }
tbtn() { js "var b = document.querySelector('$PAGE [data-k=test-$1]'); b ? (b.disabled ? 'off' : 'on') + (b.classList.contains('spinning') ? '+spin' : '') : 'none'"; }
H_OFFICE=$(hexof Office-2G); H_CAFE=$(hexof Cafe-Guest); H_HOT=$(hexof Hotspot-Phone)
LIST="{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk')] }"
TESTBODY="The router's 2.4 GHz Wi-Fi goes off for up to 30 s and again briefly when the test ends, and its devices reconnect."
DOWNNOTE="4G is down now. Use backup Wi-Fi now tries and keeps a working network."
RUNNING_WORDS="Testing Office-2G. This takes up to 1 minute. This page updates by itself."
js "window.lwNow = 1800000000000; Date.now = function() { return window.lwNow; }; true" >/dev/null

# --- the button in each row (R131j) -----------------------------------------------------------------------------------------------
mount "$LIST"
expect "every row has Up, Down, Test, Edit (only beside a saved password, R118f), Remove in that order" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=row]'), function(r) { return [].map.call(r.querySelectorAll('button'), function(b) { return b.textContent; }).join(); }).join('|')")" "Up,Down,Test,Edit,Remove|Up,Down,Test,Remove|Up,Down,Test,Edit,Remove"
expect "the button is named by its network, and has LuCI's classes (not the filled one)" "$(js "var b = document.querySelector('$PAGE [data-k=test-$H_OFFICE]'); b.getAttribute('aria-label') + '|' + b.className")" "Test Office-2G|btn cbi-button cbi-button-action"
expect "4G works: the buttons are usable, no note above the list; the line of progress is there, empty, as a status region" "$(tbtn $H_OFFICE)|$(has "$NOTE")|$(js "var e = document.querySelector('$TS'); e.getAttribute('role') + '|' + e.textContent")" "on|false|status|"
expect "the hint of the page says what Test does" "$(js "document.querySelector('\ .lwb-hint').textContent.indexOf('Test joins a network once, says whether it works, and leaves it.') >= 0")" true
# 4G down: off, the note above the list
mount "$LIST" "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })"
expect "4G is down: Test is off in every row and the note stands above the list" "$(tbtn $H_OFFICE)|$(tbtn $H_HOT)|$(q "$NOTE")|$(js "var n = document.querySelector('$NOTE'), l = document.querySelector('$PAGE [data-lw=list]'); !!(n.compareDocumentPosition(l) & Node.DOCUMENT_POSITION_FOLLOWING)")" "off|off|$DOWNNOTE|true"
click "$PAGE [data-k=test-$H_OFFICE]"
expect "a click on the off button opens nothing and calls nothing" "$(dialog)|$(tcalls)" "false|"
# state unreadable: no note (the page does not know), button off
mount "$LIST" "'reject'"
expect "no state: off, and no note that claims 4G is down" "$(tbtn $H_OFFICE)|$(has "$NOTE")" "off|false"
# a network in use: no Test button (R131j: shown while no network is in use)
mount "{ list: [lwbN('Office-2G', 'psk', 'In use'), lwbN('Cafe-Guest', 'open')] }" "lwiBase(6, { lte_online: false, backup: { active: true, manual: false, ssid_hex: lwbHex('Office-2G'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })"
expect "a network in use: no Test button in any row, no note of 4G down for it" "$(has "$PAGE [data-lw=test]")|$(has "$NOTE")" "false|false"
# read-only: none
mount_backup "lwiBase(7)" "window.lwiReadOnly = true; window.lwbFake($LIST)"
expect "read-only: no Test button, no progress line, the outcomes show" "$(has "$PAGE [data-lw=test]")|$(has "$TS")|$(outcomes)" "false|false|Office-2G=Worked last time|Cafe-Guest=Not in range|Hotspot-Phone=Not tried yet"
js 'window.lwiReadOnly = false; true' >/dev/null

# --- the question (R131j, runbook 8) ------------------------------------------------------------------------------------------------
mount "$LIST"
click "$PAGE [data-k=test-$H_OFFICE]"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question"
expect "the title is static, the network's name stands on its own line, then the spec's sentence, Cancel, Test" "$(mtext)" "Test this network? Office-2G $TESTBODY Cancel Test"
expect "the name has its own element, apart from the title" "$(js "var d = document.querySelector('#modal_overlay .modal'); d.querySelector('h4').textContent + '|' + d.querySelector('[data-lw=mname]').textContent + '|' + d.querySelector('h4').contains(d.querySelector('[data-lw=mname]'))")" "Test this network?|Office-2G|false"
expect "the dialog is named by its title" "$(js "var d = document.querySelector('#modal_overlay .modal'); d.getAttribute('aria-labelledby') + '|' + d.querySelector('h4').id")" "lwbk-mt|lwbk-mt"
expect "Cancel is first, enabled and focused; .right is a direct child" "$(js "var d = document.querySelector('#modal_overlay .modal'), b = d.querySelector('.right > button'); [b.textContent, b.disabled, document.activeElement === b, d.querySelector(':scope > .right') !== null].join()")" "Cancel,false,true,true"
expect "Test is the one filled button of the dialog" "$(js "document.querySelector('#modal_overlay [data-lw=mok]').className")" "btn cbi-button cbi-button-action important"
expect "nothing was called by opening it" "$(tcalls)" ""
expect "Tab on the last button goes to the first" "$(js "var d = document.querySelector('#modal_overlay .modal'), bs = d.querySelectorAll('button'); bs[bs.length - 1].focus(); d.dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', bubbles: true, cancelable: true })); document.activeElement === bs[0]")" true
js "document.getElementById('modal_overlay').dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); true" >/dev/null
expect "Escape: closed, nothing called, the focus back on the row's Test" "$(dialog)|$(tcalls)|$(js "document.activeElement.getAttribute('data-k')")" "false||test-$H_OFFICE"
click "$PAGE [data-k=test-$H_CAFE]"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no second question"
expect "the name of the row clicked" "$(js "document.querySelector('#modal_overlay [data-lw=mname]').textContent")" "Cafe-Guest"
click '#modal_overlay [data-lw=mcancel]'
expect "Cancel: the same" "$(dialog)|$(tcalls)|$(js "document.activeElement.getAttribute('data-k')")" "false||test-$H_CAFE"
click "$PAGE [data-k=test-$H_OFFICE]"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no third question"
js 'ui.hideModal(); true' >/dev/null
wait_for "document.activeElement.getAttribute('data-k') === 'test-$H_OFFICE'" || fail "a dialog closed from outside did not return the focus"
expect "closed from outside: a cancel, nothing called, no content left in the hidden dialog" "$(tcalls)|$(js "document.querySelector('#modal_overlay .modal').children.length")" "|0"

# --- the test: the second button, the progress, the outcome (R131j, D423) ---------------------------------------------------------------
js "window.lwbHold = 'test'; true" >/dev/null
click "$PAGE [data-k=test-$H_OFFICE]"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question for the test"
click '#modal_overlay [data-lw=mok]'
wait_for "window.lwbCalls.filter(function(c) { return /^test/.test(c); }).length === 1" || fail "the second button made no call"
expect "the call names the network by its hex, nothing else" "$(tcalls)" "test [\"$H_OFFICE\"]"
expect "while the call is out: the dialog is gone, the words say what happens, the row's button spins, every Test is off" "$(dialog)|$(ts)|$(tbtn $H_OFFICE)|$(tbtn $H_CAFE)|$(tbtn $H_HOT)" "false|$RUNNING_WORDS|off+spin|off|off"
js "window.lwbR.testJob = { state: 'running', result: '', ssid_hex: '$H_OFFICE', at: 1800000000 }; window.lwbRelease(); true" >/dev/null
wait_for "window.lwiPolls.length === 2" || fail "no quick poll while the test runs"
expect "running: the same words, a read every 5 s besides the 30 s, the row's button still spins" "$(ts)|$(polls)|$(tbtn $H_OFFICE)" "$RUNNING_WORDS|30,5|off+spin"
expect "the other row's outcome did not change" "$(outcomes)" "Office-2G=Worked last time|Cafe-Guest=Not in range|Hotspot-Phone=Not tried yet"
js "window.lwNow += 20000; true" >/dev/null
tick_page
expect "20 s later: still running" "$(ts)" "$RUNNING_WORDS"
js "window.lwbR.testJob = { state: 'done', result: 'passed', ssid_hex: '$H_OFFICE', at: 1800000030 }; window.lwbR.list[0].outcome = 'Test passed'; true" >/dev/null
tick_page
expect "done: the outcome in the row, in green, and in the line above the list; the poll is gone and Test is usable" "$(outcomes | cut -d'|' -f1)|$(js "document.querySelector('$PAGE [data-lw=row] [data-lw=outcome]').className")|$(ts)|$(polls)|$(tbtn $H_OFFICE)" "Office-2G=Test passed|lwi-ok|Office-2G: Test passed.|30|on"
expect "the page asked for one test only" "$(tcalls)" "test [\"$H_OFFICE\"]"
# the same network again: the record of the first test, which the page's last read holds, does not end the second
js "window.lwbHold = 'read'; window.lwbR.testJob = { state: 'running', result: '', ssid_hex: '$H_OFFICE', at: 1800000040 }; true" >/dev/null
click "$PAGE [data-k=test-$H_OFFICE]"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question for the same network again"
click '#modal_overlay [data-lw=mok]'
wait_for "window.lwiPolls.length === 2" || fail "no quick poll for the same network again"
expect "the same network again, before the next read: running, not the old outcome" "$(ts)|$(tbtn $H_OFFICE)" "$RUNNING_WORDS|off+spin"
js "window.lwbR.testJob = { state: 'done', result: 'passed', ssid_hex: '$H_OFFICE', at: 1800000060 }; window.lwbRelease(); true" >/dev/null
wait_for "document.querySelector('$TS').textContent === 'Office-2G: Test passed.'" || fail "the second test of the same network did not end"
# the reason of a failed test is the outcome of the row (the router words it as its tries do, R122a)
js "window.lwbR.testJob = { state: 'done', result: 'failed', ssid_hex: '$H_CAFE', at: 1800000100 }; window.lwbR.list[1].outcome = 'Wrong password'; true" >/dev/null
js "window.lwbHold = null; true" >/dev/null
click "$PAGE [data-k=test-$H_CAFE]"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question for the second test"
js "window.lwbR.testJob = { state: 'running', result: '', ssid_hex: '$H_CAFE', at: 1800000090 }; true" >/dev/null
click '#modal_overlay [data-lw=mok]'
wait_for "window.lwiPolls.length === 2" || fail "no quick poll for the second test"
expect "a second test: its own words" "$(ts)" "Testing Cafe-Guest. This takes up to 1 minute. This page updates by itself."
js "window.lwbR.testJob = { state: 'done', result: 'failed', ssid_hex: '$H_CAFE', at: 1800000120 }; true" >/dev/null
tick_page
expect "a failed test: the reason of the router in the row and in the line" "$(outcomes | cut -d'|' -f2)|$(ts)" "Cafe-Guest=Wrong password|Cafe-Guest: Wrong password."
# the router did not finish it (result error)
js "window.lwbR.testJob = { state: 'running', result: '', ssid_hex: '$H_HOT', at: 1800000130 }; true" >/dev/null
click "$PAGE [data-k=test-$H_HOT]"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question for the third test"
click '#modal_overlay [data-lw=mok]'
wait_for "window.lwiPolls.length === 2" || fail "no quick poll for the third test"
js "window.lwbR.testJob = { state: 'done', result: 'error', ssid_hex: '$H_HOT', at: 1800000150 }; true" >/dev/null
tick_page
expect "an error result: the page says the test did not finish, the row is as the router left it" "$(ts)|$(outcomes | cut -d'|' -f3)" "The test did not finish. Try again in a minute.|Hotspot-Phone=Not tried yet"

# --- the router refuses (R131a, R131j): each word, its sentence, the button usable again --------------------------------------------------
refuse() { # WORD EXPECTED
    mount "$LIST"
    js "window.lwbR.testReply = { ok: false, error: '$1' }; true" >/dev/null
    click "$PAGE [data-k=test-$H_OFFICE]"
    wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question for $1"
    click '#modal_overlay [data-lw=mok]'
    wait_for "document.querySelector('$TS').textContent !== '' && document.querySelector('$TS').textContent.indexOf('Testing') !== 0" || fail "no refusal for $1"
    expect "refused with $1" "$(ts)|$(tbtn $H_OFFICE)|$(polls)" "$2|on|30"
}
refuse busy "Already trying backup Wi-Fi."
refuse active "Backup Wi-Fi is in use already."
refuse down "$DOWNNOTE"
refuse error "Backup Wi-Fi could not be started. Try again in a minute."
refuse write-failed "Backup Wi-Fi could not be started. Try again in a minute."
mount "$LIST"
js "window.lwbRep.test = 'reject'; true" >/dev/null
click "$PAGE [data-k=test-$H_OFFICE]"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question for a call that fails"
click '#modal_overlay [data-lw=mok]'
wait_for "document.querySelector('$TS').textContent.indexOf('could not be started') > 0" || fail "no sentence for a call that fails altogether"
expect "a call that fails altogether (no access): the same sentence" "$(ts)" "Backup Wi-Fi could not be started. Try again in a minute."

# --- the page waits for the router's record: no end in sight, a lost router, a page opened during a test ---------------------------------
mount "$LIST"
js "window.lwbR.testJob = { state: 'running', result: '', ssid_hex: '$H_OFFICE', at: 1800000000 }; true" >/dev/null
click "$PAGE [data-k=test-$H_OFFICE]"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question"
click '#modal_overlay [data-lw=mok]'
wait_for "window.lwiPolls.length === 2" || fail "no quick poll"
js "window.lwNow += 74000; true" >/dev/null
tick_page
expect "74 s: still waiting" "$(ts)" "$RUNNING_WORDS"
js "window.lwNow += 2000; true" >/dev/null
tick_page
expect "after 75 s: the page stops waiting and says so, no poll; Test stays off while the router's own record says running" "$(ts)|$(polls)|$(tbtn $H_OFFICE)" "No result yet. Reload this page in a minute.|30|off"
mount "$LIST"
js "window.lwbR.testJob = { state: 'running', result: '', ssid_hex: '$H_OFFICE', at: 1800000000 }; true" >/dev/null
click "$PAGE [data-k=test-$H_OFFICE]"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question"
click '#modal_overlay [data-lw=mok]'
wait_for "window.lwiPolls.length === 2" || fail "no quick poll"
js "window.lwbRep.read = 'reject'; true" >/dev/null
tick_page
expect "the router does not answer: the stale sentence, the poll goes on, the list stays" "$(ts)|$(polls)|$(has "$PAGE [data-lw=list]")" "The router does not answer right now. If this device uses the router's 2.4 GHz Wi-Fi, it may be reconnecting; the router keeps trying.|30,5|true"
# a page opened during a test (another tab, the router's record says running)
mount "{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Cafe-Guest', 'open')], testJob: { state: 'running', result: '', ssid_hex: '$H_OFFICE', at: 1800000000 } }"
expect "opened during a test: the words, the quick poll, every Test off, the row's button spins" "$(ts)|$(polls)|$(tbtn $H_OFFICE)|$(tbtn $H_CAFE)" "$RUNNING_WORDS|30,5|off+spin|off"
js "window.lwbR.testJob = { state: 'done', result: 'passed', ssid_hex: '$H_OFFICE', at: 1800000030 }; window.lwbR.list[0].outcome = 'Test passed'; true" >/dev/null
tick_page
expect "and its outcome after it" "$(ts)|$(polls)|$(tbtn $H_CAFE)" "Office-2G: Test passed.|30|on"
# an old record of a test (done, from before) is no news: nothing shows on a fresh page
mount "{ list: [lwbN('Office-2G', 'psk', 'Test passed')], testJob: { state: 'done', result: 'passed', ssid_hex: '$H_OFFICE', at: 1799999000 } }"
expect "a record of a test that ended before the page opened: no words, the outcome stays in the row" "$(ts)|$(outcomes)" "|Office-2G=Test passed"
# the record names a network that is gone: nothing to wait for
mount "{ list: [lwbN('Office-2G', 'psk')], testJob: { state: 'running', result: '', ssid_hex: '$H_CAFE', at: 1800000000 } }"
expect "a test of a network that is not in the list: the buttons wait (the router's lock), no words of a network" "$(ts)|$(tbtn $H_OFFICE)" "|off"

# --- the block and the tests wait for each other (R131a: one lock) -----------------------------------------------------------------------
mount "$LIST"
js "window.lwbHold = 'now'; window.lwbR.nowReply = { ok: true, result: 'started' }; true" >/dev/null
click "$PAGE [data-lw=usenow]"
expect "while Use backup Wi-Fi now runs: every Test is off" "$(tbtn $H_OFFICE)|$(tbtn $H_HOT)" "off|off"
js "window.lwbR.click = { state: 'done', result: 'none', at: 1800000000 }; window.lwbRelease(); true" >/dev/null
wait_for "document.querySelector('$PAGE [data-k=test-$H_OFFICE]') && !document.querySelector('$PAGE [data-k=test-$H_OFFICE]').disabled" || fail "Test stayed off after the tries ended"
expect "the tries ended: Test is usable again" "$(tbtn $H_OFFICE)" on
mount "$LIST"
js "window.lwbR.testJob = { state: 'running', result: '', ssid_hex: '$H_OFFICE', at: 1800000000 }; true" >/dev/null
click "$PAGE [data-k=test-$H_OFFICE]"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question"
click '#modal_overlay [data-lw=mok]'
wait_for "window.lwiPolls.length === 2" || fail "no quick poll"
expect "while a test runs: Use backup Wi-Fi now is off" "$(js "document.querySelector('$PAGE [data-lw=usenow]').disabled")" true

# --- hostile names: the question, the line of progress, the outcome (R109a, R89a) ---------------------------------------------------------
js "window.EVIL = '<img src=x onerror=lwbXss=1>'; window.QUOTE = 'a<b>bold</b>&amp; \"q\" \\'x\\''; window.RTL = 'אבג‮evil'; true" >/dev/null
for name in EVIL QUOTE RTL; do
    mount "{ list: [lwbN($name, 'psk', 'Not tried yet')] }"
    click "$PAGE [data-lw=test]"
    wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question for $name"
    expect "the dialog shows $name as text, in its own element; its title is the static one" "$(js "document.querySelector('#modal_overlay [data-lw=mname]').textContent === $name && document.querySelector('#modal_overlay h4').textContent === 'Test this network?'")" true
    js "window.lwbR.testJob = { state: 'running', result: '', ssid_hex: lwbHex($name), at: 1800000000 }; true" >/dev/null
    click '#modal_overlay [data-lw=mok]'
    wait_for "window.lwiPolls.length === 2" || fail "no quick poll for $name"
    expect "the line of progress shows $name as text" "$(js "document.querySelector('$TS').textContent === 'Testing ' + $name + '. This takes up to 1 minute. This page updates by itself.'")" true
    js "window.lwbR.testJob = { state: 'done', result: 'passed', ssid_hex: lwbHex($name), at: 1800000030 }; window.lwbR.list[0].outcome = 'Test passed'; true" >/dev/null
    tick_page
    expect "the outcome line shows $name as text" "$(js "document.querySelector('$TS').textContent === $name + ': Test passed.'")" true
done
sleep 0.5
expect "no script ran, no element came out of a name" "$(js 'window.lwbXss === undefined && document.querySelectorAll(".lwb img, .lwb b, #modal_overlay img, #modal_overlay b").length === 0')" true
expect "no promise was left unhandled" "$(js '!window.lwiUnhandled')" true
echo ok

#!/usr/bin/env bash
# Backup Wi-Fi by hand (SPEC R131e to R131i, R128, R118d, R118e, R131d, R131k, R89a) in a headless browser, with the real
# luci.js and cbi.js and stand-ins for the answers of the router: the question of R131e (static title, the spec's words, focus on
# Cancel, Escape and Cancel and a dialog closed from outside call nothing, `Use backup Wi-Fi` calls `now` with confirm and nothing
# else does); the lines of manual use on Network > Backup Wi-Fi, Status > Internet and the Overview widget (`Chosen in LuCI. 4G
# works too.` and `... 4G down since <time>.`); `Back to 4G` with its hint, its note and its disabled state while 4G is down;
# its answers `left`, `started`, a call that gets no answer (LuCI's 20 s) polled to the end, `failed`, `busy` and `none`; a page
# opened during a leave; read-only sessions with no button; Remove of the network in manual use; hostile names as text. The time is
# a stand-in (Date.now), so minutes take no time. LW_LUCI_INT_DIR points at another copy of the files, to see the test fail on it.
LWT_NAME=bk-manual
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"

[ -f "$RES/lw/backup.js" ] || fail "no lw/backup.js"
open_page
PAGE='[data-lw=page]'
BLOCK='[data-lw=usenow-block]'
USE='[data-lw=usenow]'
BACK='[data-lw=back4g]'
STATUS='[data-lw=usenow-status]'
NOTE='[data-lw=back4g-note]'
HINT='[data-lw=usenow-hint]'
CONN='[data-lw=connection]'
click() { js "document.querySelector('$1').click(); true" >/dev/null; }
mount() { mount_backup "${2:-lwiBase(7)}" "window.lwbFake($1)"; }
mount_int() { mount_page "${2:-lwiBase(7)}" "window.lwbFake($1)"; }
st() { q "$BLOCK $STATUS"; }
polls() { js 'window.lwiPolls.map(function(p) { return p.s; }).sort(function(a, b) { return b - a; }).join()'; }
dialog() { js "document.body.classList.contains('modal-overlay-active')"; }
mtext() { js "document.querySelector('#modal_overlay .modal').innerText.replace(/\\s+/g, ' ').trim()"; }
focused() { js "document.activeElement.getAttribute('data-lw') || document.activeElement.getAttribute('data-k')"; }
# the calls of `now` so far: plain, then with confirm (the first call of every click is a plain one)
nowcalls() { js "var n = window.lwbCalls.filter(function(c) { return /^now/.test(c); }); n.filter(function(c) { return c === 'now []'; }).length + '+' + n.filter(function(c) { return c === 'now [true]'; }).length"; }
# a state with a network in manual use: ROW, the network NAME (a JS expression), whether 4G works, and the time 4G went down
H_HOT=$(printf %s Hotspot-Phone | od -An -tx1 | tr -d ' \n')
NO_TIME="{ at: 0, local: '', approx: false }"
manual() { echo "lwiBase($1, { lte_online: $3, backup: { active: true, manual: true, ssid_hex: lwbHex($2), since: lwiSince('2027-01-15 07:50'), down: ${4:-$NO_TIME} } })"; }
LISTIN="{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Hotspot-Phone', 'psk', 'In use')], manual: true }"
LIST3="{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk')] }"
js "var real = Date.now; window.lwNow = 1800000000000; Date.now = function() { return window.lwNow; }; true" >/dev/null

# --- the question of R131e: 4G works, so the router answers `lte` and the page asks ------------------------------------------------------------------
ASK_BODY="4G works now. The router uses the first saved network that works and stays on it until you click Back to 4G, the router restarts or that network stops working. Devices on its 2.4 GHz Wi-Fi reconnect."
mount "$LIST3"
js "window.lwbR.nowReply = { ok: false, error: 'lte' }; window.lwbHold = 'now'; true" >/dev/null
click "$USE"
expect "while the first call runs: Checking 4G…, the button spins and is off" "$(st)|$(js "var b = document.querySelector('$USE'); b.disabled + '|' + b.classList.contains('spinning')")" "Checking 4G…|true|true"
js 'window.lwbRelease(); true' >/dev/null
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question after the answer lte"
expect "the title is the spec's question and static" "$(js "document.querySelector('#modal_overlay .modal h4').textContent")" "Use backup Wi-Fi anyway?"
expect "the dialog is named by its title" "$(js "var d = document.querySelector('#modal_overlay .modal'); d.getAttribute('aria-labelledby') + '|' + d.querySelector('h4').id + '|' + d.getAttribute('role') + '|' + d.getAttribute('aria-modal')")" "lwbk-mt|lwbk-mt|dialog|true"
expect "the text: the spec's sentence word for word, then Cancel and Use backup Wi-Fi" "$(mtext)" "Use backup Wi-Fi anyway? $ASK_BODY Cancel Use backup Wi-Fi"
expect "Cancel is first, enabled and focused; .right is a direct child (Escape needs it)" "$(js "var d = document.querySelector('#modal_overlay .modal'), b = d.querySelector('.right > button'); [b.textContent, b.disabled, document.activeElement === b, d.querySelector(':scope > .right') !== null].join()")" "Cancel,false,true,true"
expect "Use backup Wi-Fi is the one filled button, LuCI's classes" "$(js "document.querySelector('#modal_overlay [data-lw=mok]').className")" "btn cbi-button cbi-button-action important"
expect "the button of the page waits behind the dialog: not spinning, off" "$(js "var b = document.querySelector('$USE'); b.disabled + '|' + b.classList.contains('spinning')")|$(st)" "true|false|"
expect "one call so far, without confirm" "$(nowcalls)" "1+0"
expect "Tab on the last button goes to the first, Shift+Tab on the first to the last" "$(js "var d = document.querySelector('#modal_overlay .modal'), bs = d.querySelectorAll('button'); bs[bs.length - 1].focus(); d.dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', bubbles: true, cancelable: true })); var a = document.activeElement === bs[0]; bs[0].focus(); d.dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', shiftKey: true, bubbles: true, cancelable: true })); a + '|' + (document.activeElement === bs[bs.length - 1])")" "true|true"
# Escape cancels as ui.js does (the first `.right > button`)
js "document.getElementById('modal_overlay').dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); true" >/dev/null
expect "Escape: closed, nothing called, the focus back on the button, no words, the button usable again" "$(dialog)|$(nowcalls)|$(focused)|$(st)|$(js "document.querySelector('$USE').disabled")|$(polls)" "false|1+0|usenow||false|30"
click "$USE"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no second question"
click '#modal_overlay [data-lw=mcancel]'
expect "Cancel does the same: closed, a second plain call, no confirmed one, the focus back, no words" "$(dialog)|$(nowcalls)|$(focused)|$(st)" "false|2+0|usenow|"
click "$USE"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no third question"
js 'ui.hideModal(); true' >/dev/null
wait_for "document.activeElement.getAttribute('data-lw') === 'usenow'" || fail "a dialog closed from outside did not return the focus"
expect "closed from outside: a cancel, nothing confirmed, the button usable" "$(js "window.lwbCalls.filter(function(c) { return /^now \\[true\\]/.test(c); }).length")|$(js "document.querySelector('$USE').disabled")|$(st)" "0|false|"
expect "every cancel left no content in the hidden dialog (nothing typed or shown stays in the page)" "$(js "document.querySelector('#modal_overlay .modal').children.length")" 0

# the second button: now with confirm, once; the tries run as R131 says
js "window.lwbR.nowConfirmReply = { ok: true, result: 'started' }; window.lwbHold = null; true" >/dev/null
click "$USE"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no fourth question"
js "window.lwbHold = 'now'; true" >/dev/null
click '#modal_overlay [data-lw=mok]'
expect "the dialog is gone, the call is the confirmed one, the page says it tries; the button spins" "$(dialog)|$(js "window.lwbCalls.filter(function(c) { return /^now \\[true\\]/.test(c); }).length")|$(st)|$(js "var b = document.querySelector('$USE'); b.disabled + '|' + b.classList.contains('spinning')")" "false|1|Trying backup networks. This can take up to 3 minutes. This page updates by itself.|true|true"
js 'window.lwbR.click = { state: "running", result: "", at: 1800000000 }; window.lwbRelease(); true' >/dev/null
wait_for "window.lwiPolls.length === 2" || fail "no quick poll after the confirmed click"
expect "after the answer: still trying, the page reads every 5 s besides its 30 s, one confirmed call in all" "$(st)|$(polls)|$(nowcalls)" "Trying backup networks. This can take up to 3 minutes. This page updates by itself.|30,5|4+1"
# the network works: manual use shows, with Back to 4G in place of the button
js "window.lwbR.list[2].outcome = 'In use'; window.lwbR.manual = true; window.lwbR.click = { state: 'done', result: 'in_use', at: 1800000030 }; window.lwiReply = $(manual 7 "'Hotspot-Phone'" true); true" >/dev/null
tick_page
expect "manual use: Back to 4G in place of Use backup Wi-Fi now; the quick poll is gone; the old words are gone" "$(has "$USE")|$(q "$BLOCK $BACK")|$(polls)|$(st)" "false|Back to 4G|30|"

# answers of the confirmed call that are no start
refuse_confirm() { # WORD EXPECTED
    mount "$LIST3"
    js "window.lwbR.nowReply = { ok: false, error: 'lte' }; window.lwbR.nowConfirmReply = { ok: false, error: '$1' }; true" >/dev/null
    click "$USE"
    wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question for $1"
    click '#modal_overlay [data-lw=mok]'
    wait_for "document.querySelector('$BLOCK $STATUS').textContent !== '' && !document.querySelector('$USE').disabled" || fail "no refusal for $1"
    expect "confirmed, refused with $1" "$(st)|$(polls)" "$2|30"
}
refuse_confirm busy "Already trying backup Wi-Fi."
refuse_confirm active "Backup Wi-Fi is in use already."
refuse_confirm error "Backup Wi-Fi could not be started. Try again in a minute."
refuse_confirm lte "Backup Wi-Fi could not be started. Try again in a minute."
# the same question on Status > Internet, from its own button
mount_int "$LIST3" 'lwiBase(7)'
js "window.lwbR.nowReply = { ok: false, error: 'lte' }; true" >/dev/null
click "$USE"
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question on Status > Internet"
expect "Status > Internet: the same question" "$(mtext)" "Use backup Wi-Fi anyway? $ASK_BODY Cancel Use backup Wi-Fi"
expect "its hint, 4G working, with the link" "$(q "$BLOCK $HINT")" "4G works, so this asks first. It moves the router to the first network of Network › Backup Wi-Fi that works, until you click Back to 4G. Devices on this router's 2.4 GHz Wi-Fi may briefly disconnect."
click '#modal_overlay [data-lw=mcancel]'
expect "Status > Internet: Cancel returns the focus, calls nothing more" "$(dialog)|$(focused)|$(nowcalls)" "false|usenow|1+0"

# --- manual use, 4G works: the lines and Back to 4G (R131g, R131i) ---------------------------------------------------------------------------------------
BKHINT="Leaves the backup network now; the internet goes through 4G again. Devices on this router's 2.4 GHz Wi-Fi may briefly disconnect."
mount "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
expect "the verdict of R128 with R131i's line" "$(q "$PAGE [data-lw=lead] [data-lw=verdict]")|$(q "$PAGE [data-lw=lead] [data-lw=descr]")" "Internet works (backup Wi-Fi)|Through Hotspot-Phone. Chosen in LuCI. 4G works too."
expect "the verdict keeps the orange class" "$(js "document.querySelector('$PAGE [data-lw=lead] [data-lw=verdict]').className")" "lwi-verdict lwi-warn"
expect "Back to 4G in place of Use backup Wi-Fi now: the one filled button, LuCI's classes" "$(has "$USE")|$(q "$BLOCK $BACK")|$(js "document.querySelector('$BACK').className")|$(js "document.querySelectorAll('$PAGE .important').length")" "false|Back to 4G|btn cbi-button cbi-button-action important|2"
expect "the hint under the button; no note; the button is usable" "$(q "$BLOCK $HINT")|$(q "$BLOCK $NOTE")|$(js "document.querySelector('$BACK').disabled")" "$BKHINT||false"
expect "the verdict stands above the button, the button above the saved networks" "$(js "var v = document.querySelector('$PAGE [data-lw=lead] [data-lw=verdict]'), b = document.querySelector('$BACK'), l = document.querySelector('$PAGE [data-lw=saved]'); !!(v.compareDocumentPosition(b) & Node.DOCUMENT_POSITION_FOLLOWING) && !!(b.compareDocumentPosition(l) & Node.DOCUMENT_POSITION_FOLLOWING)")" true
expect "the network in use says In use in the list" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=outcome]'), function(o) { return o.textContent; }).join('|')")" "Worked last time|In use"
expect "no Test button while a network is in use (R131j)" "$(has "$PAGE [data-lw=test]")" false
# 4G down: the button is off, the note beside it, the hint gone (R131g)
mount "$LISTIN" "$(manual 6 "'Hotspot-Phone'" false "lwiSince('2027-01-15 06:50')")"
expect "4G down: R131i's line with the time" "$(q "$PAGE [data-lw=lead] [data-lw=descr]")" "Through Hotspot-Phone. Chosen in LuCI. 4G down since 06:50."
expect "Back to 4G is disabled and the note stands beside it, in the row of the button" "$(js "var b = document.querySelector('$BACK'); b.disabled + '|' + b.parentNode.querySelector('$NOTE').textContent")" "true|4G is down now. Back to 4G works once 4G is back."
expect "the note starts one gap (10 px) after the button, as every status text of the row (the empty live region takes no gap)" "$(js "var b = document.querySelector('$BACK').getBoundingClientRect(), n = document.querySelector('$BLOCK $NOTE').getBoundingClientRect(); b.top === n.top || Math.abs(b.top - n.top) < b.height ? Math.round(n.left - b.right) : 'wrapped'")" 10
expect "the hint is gone while nothing can be done" "$(js "document.querySelector('$BLOCK $HINT').hidden")|$(q "$BLOCK $HINT")" "true|"
ab set viewport 360 800 >/dev/null
expect "at 360 px the button fills its line and nothing of the row, its empty live region included, is wider than the screen (R109b)" "$(js "var w = window.innerWidth; [].filter.call(document.querySelectorAll('$BLOCK *'), function(e) { return e.getBoundingClientRect().right > w + 1; }).length")" 0
ab set viewport 1280 900 >/dev/null
click "$BACK"
js 'true' >/dev/null
expect "a click on the disabled button calls nothing" "$(js "window.lwbCalls.filter(function(c) { return /^back/.test(c); }).length")|$(st)" "0|"
js "document.querySelector('$BACK').dispatchEvent(new MouseEvent('click', { bubbles: true })); true" >/dev/null
expect "not even by a dispatched click" "$(js "window.lwbCalls.filter(function(c) { return /^back/.test(c); }).length")" 0
mount "$LISTIN" "$(manual 6 "'Hotspot-Phone'" false "lwiSince('2027-01-15 06:50', true)")"
expect "~ where the clock was not set (R40b)" "$(q "$PAGE [data-lw=lead] [data-lw=descr]")" "Through Hotspot-Phone. Chosen in LuCI. 4G down since ~06:50."
mount "$LISTIN" "$(manual 6 "'Hotspot-Phone'" false)"
expect "no time known: no guess, no time" "$(q "$PAGE [data-lw=lead] [data-lw=descr]")" "Through Hotspot-Phone. Chosen in LuCI. 4G is down now."
# 4G down and then back: the page follows the state
mount "$LISTIN" "$(manual 6 "'Hotspot-Phone'" false "lwiSince('2027-01-15 06:50')")"
js "window.lwiReply = $(manual 7 "'Hotspot-Phone'" true); true" >/dev/null
tick_page
expect "4G is back: the button is usable, the note and the old line are gone, the hint is back" "$(js "document.querySelector('$BACK').disabled")|$(q "$BLOCK $NOTE")|$(q "$PAGE [data-lw=lead] [data-lw=descr]")|$(q "$BLOCK $HINT")" "false||Through Hotspot-Phone. Chosen in LuCI. 4G works too.|$BKHINT"
# not manual (a failure joined it by itself): the verdict of R128, no button, no Chosen
mount "$LISTIN" "lwiBase(6, { since: lwiSince('2027-01-15 06:50'), lte_online: false, backup: { active: true, manual: false, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })"
expect "automatic use: its words, no button of R131 or R131g" "$(q "$PAGE [data-lw=lead] [data-lw=descr]")|$(has "$BACK")|$(has "$USE")" "Through Hotspot-Phone. 4G down since 06:50. The router returns to 4G by itself.|false|false"
# read-only: the line shows, no button, no note, no hint
mount_backup "$(manual 7 "'Hotspot-Phone'" true)" "window.lwiReadOnly = true; window.lwbFake($LISTIN)"
expect "read-only: the manual line, no button, no note, no Test, no call but read" "$(q "$PAGE [data-lw=lead] [data-lw=descr]")|$(has "$BACK")|$(has "$BLOCK")|$(has "$PAGE [data-lw=test]")|$(js "window.lwbCalls.filter(function(c) { return !/^read/.test(c); }).length")" "Through Hotspot-Phone. Chosen in LuCI. 4G works too.|false|false|false|0"
js 'window.lwiReadOnly = false; true' >/dev/null
# the state cannot be read: the list says In use, the page does not know it is manual, so there is no button
mount "$LISTIN" "'reject'"
expect "no state: In use in the list, no verdict, no button" "$(has "$BACK")|$(has "$PAGE [data-lw=lead] [data-lw=verdict]")" "false|false"

# --- Remove of the network in manual use (R118e, D422) ---------------------------------------------------------------------------------------------------
mount "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
click "$PAGE [data-k=remove-$H_HOT]"
expect "4G works: the internet goes back to 4G, no remote-access warning" "$(mtext)" "Remove this network? Hotspot-Phone The router forgets this network and its password. To use it again, add it again. The router uses this network now and leaves it at once; the internet goes back to 4G. Cancel Remove"
click '#modal_overlay [data-lw=mcancel]'
mount "$LISTIN" "$(manual 6 "'Hotspot-Phone'" false "lwiSince('2027-01-15 06:50')")"
click "$PAGE [data-k=remove-$H_HOT]"
expect "4G down: the sentences of the automatic case stay" "$(mtext | grep -c 'If you opened this page remotely')" 1
click '#modal_overlay [data-lw=mcancel]'

# --- Back to 4G (R131g): `left` ----------------------------------------------------------------------------------------------------------------------------
BACKON='Back on 4G.'
LEAVEWORDS='Leaving backup Wi-Fi…'
mount "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
js "window.lwbHold = 'back'; window.lwbR.backReply = { ok: true, result: 'left' }; window.lwOrigTimeout = L.env.rpctimeout; window.lwbLimits = []; true" >/dev/null
click "$BACK"
expect "while the call runs: the button spins and is off, the words say what happens" "$(js "var b = document.querySelector('$BACK'); b.disabled + '|' + b.classList.contains('spinning')")|$(st)|$(has "$NOTE")" "true|true|$LEAVEWORDS|true"
click "$BACK"
expect "a second click sends nothing" "$(js "window.lwbCalls.filter(function(c) { return /^back/.test(c); }).join()")" "back []"
tick_page
expect "a read made while the call is out keeps LuCI's own limit" "$(js "var r = window.lwbLimits.filter(function(s) { return /^read /.test(s); }); r.length > 0 && r.every(function(s) { return s === 'read ' + window.lwOrigTimeout; })")" true
js "window.lwbR.list[1].outcome = 'Worked last time'; window.lwbR.manual = false; window.lwiReply = lwiBase(7); window.lwbRelease(); true" >/dev/null
wait_for "document.querySelector('$BLOCK $STATUS').textContent === '$BACKON'" || fail "no Back on 4G."
expect "the call may last up to 28 s: LuCI's limit is raised for it" "$(js "window.lwbLimits.filter(function(s) { return /^back /.test(s); }).join()")" "back 32"
expect "left: Back on 4G. beside Use backup Wi-Fi now; no verdict of a network in use; LuCI's limit is back" "$(st)|$(q "$BLOCK $USE")|$(has "$BACK")|$(has "$PAGE [data-lw=lead] [data-lw=verdict]")|$(js "L.env.rpctimeout === window.lwOrigTimeout")" "$BACKON|Use backup Wi-Fi now|false|false|true"
expect "no polling left, the button usable, the hint is the one for 4G working" "$(polls)|$(js "document.querySelector('$USE').disabled")|$(q "$BLOCK $HINT" | cut -c1-29)" "30|false|4G works, so this asks first."
tick_page
expect "a later read keeps the words until the next click" "$(st)" "$BACKON"
js "window.lwbR.nowReply = { ok: true, result: 'started' }; true" >/dev/null
click "$USE"
wait_for "document.querySelector('$BLOCK $STATUS').textContent.indexOf('Trying') === 0 || document.querySelector('$BLOCK $STATUS').textContent === 'Checking 4G…'" || fail "no words after a new click"
expect "a new click clears Back on 4G." "$(js "document.querySelector('$BLOCK $STATUS').textContent.indexOf('Back on') < 0")" true

# --- `started`: the leave goes on, the page polls the router's record (R131g) ---------------------------------------------------------------------------
mount "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
js "window.lwbR.backReply = { ok: true, result: 'started' }; window.lwbR.back = { state: 'running', result: '', ssid_hex: '', at: 1800000000 }; window.lwbR.leaving = true; true" >/dev/null
click "$BACK"
wait_for "window.lwiPolls.length === 2" || fail "no quick poll after started"
expect "started: still leaving, the quick poll is on, the button waits" "$(st)|$(polls)|$(js "document.querySelector('$BACK').disabled")" "$LEAVEWORDS|30,5|true"
tick_page
expect "a read while it runs: still leaving" "$(st)|$(has "$BACK")" "$LEAVEWORDS|true"
js "window.lwbR.back = { state: 'done', result: 'ok', ssid_hex: '', at: 1800000020 }; window.lwbR.leaving = false; window.lwbR.manual = false; window.lwbR.list[1].outcome = 'Worked last time'; window.lwiReply = lwiBase(7); true" >/dev/null
tick_page
expect "the leave ended: Back on 4G., the poll is gone" "$(st)|$(polls)|$(has "$BACK")|$(q "$BLOCK $USE")" "$BACKON|30|false|Use backup Wi-Fi now"

# --- a call that gets no answer (LuCI's 20 s) is treated like `started` (R131g) -------------------------------------------------------------------------
mount "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
js "window.lwbRep.back = function() { return Promise.reject(new Error('XHR request timed out')); }; window.lwbR.back = { state: 'running', result: '', ssid_hex: '', at: 1800000000 }; window.lwbR.leaving = true; true" >/dev/null
click "$BACK"
wait_for "window.lwiPolls.length === 2" || fail "a timed-out call did not start the polling"
expect "a timed-out call: no failure text, still leaving, polling" "$(st)|$(polls)|$(js 'window.lwNotes.length')" "$LEAVEWORDS|30,5|0"
js "window.lwNow += 20000; true" >/dev/null
tick_page
expect "a read later: still leaving, under 90 s" "$(st)" "$LEAVEWORDS"
js "window.lwbR.back = { state: 'done', result: 'ok', ssid_hex: '', at: 1800000040 }; window.lwbR.leaving = false; window.lwbR.manual = false; window.lwbR.list[1].outcome = 'Worked last time'; window.lwiReply = lwiBase(7); true" >/dev/null
tick_page
expect "the router's record says it is done: Back on 4G." "$(st)|$(polls)" "$BACKON|30"
# the same, and the leave fails
mount "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
js "window.lwbRep.back = function() { return Promise.reject(new Error('XHR request timed out')); }; window.lwbR.back = { state: 'running', result: '', ssid_hex: '', at: 1800000000 }; window.lwbR.leaving = true; true" >/dev/null
click "$BACK"
wait_for "window.lwiPolls.length === 2" || fail "no polling after the timeout"
js "window.lwbR.back = { state: 'done', result: 'failed', ssid_hex: '', at: 1800000040 }; true" >/dev/null
tick_page
expect "a leave that failed, seen by the poll: the sentence of R131g, the network stays in manual use, the button is usable again" "$(st)|$(polls)|$(js "document.querySelector('$BACK').disabled")|$(q "$PAGE [data-lw=lead] [data-lw=descr]")" "Leaving backup Wi-Fi failed. The router tries again within 5 minutes.|30|false|Through Hotspot-Phone. Chosen in LuCI. 4G works too."
# the router retries each cycle and the leave works: the sentence goes
js "window.lwbR.back = { state: 'done', result: 'ok', ssid_hex: '', at: 1800000300 }; window.lwbR.leaving = false; window.lwbR.manual = false; window.lwbR.list[1].outcome = 'Worked last time'; window.lwiReply = lwiBase(7); true" >/dev/null
tick_page
expect "a later cycle left it: no sentence of failure, Use backup Wi-Fi now" "$(st)|$(q "$BLOCK $USE")" "|Use backup Wi-Fi now"
# no end in sight: after 90 s the page stops waiting
mount "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
js "window.lwbR.backReply = { ok: true, result: 'started' }; window.lwbR.back = { state: 'running', result: '', ssid_hex: '', at: 1800000000 }; window.lwbR.leaving = true; true" >/dev/null
click "$BACK"
wait_for "window.lwiPolls.length === 2" || fail "no polling"
js "window.lwNow += 89000; true" >/dev/null
tick_page
expect "89 s: still leaving" "$(st)" "$LEAVEWORDS"
js "window.lwNow += 2000; true" >/dev/null
tick_page
expect "after 90 s: the terminal sentence, no poll, the button usable" "$(st)|$(polls)|$(js "document.querySelector('$BACK').disabled")" "No result yet. Reload this page in a minute.|30|false"
# the page loses the router during the leave: the device may sit on the 2.4 GHz Wi-Fi
mount "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
js "window.lwbR.backReply = { ok: true, result: 'started' }; window.lwbR.leaving = true; true" >/dev/null
click "$BACK"
wait_for "window.lwiPolls.length === 2" || fail "no polling"
js "window.lwbRep.read = 'reject'; window.lwiReply = 'reject'; true" >/dev/null
tick_page
expect "no answer: the stale sentence, the poll goes on, the last list stays" "$(st)|$(polls)|$(has "$PAGE [data-lw=list]")" "The router does not answer right now. If this device uses the router's 2.4 GHz Wi-Fi, it may be reconnecting; the router keeps trying.|30,5|true"

# --- the other answers of `back` (R131g) ---------------------------------------------------------------------------------------------------------------
back_with() { # REPLY-JS EXPECTED-TEXT
    mount "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
    js "window.lwbR.backReply = $1; true" >/dev/null
    click "$BACK"
    wait_for "!document.querySelector('$BACK') || !document.querySelector('$BACK').disabled" || fail "the call did not end for $1"
    sleep 0.3
}
back_with "{ ok: false, error: 'failed' }"
expect "failed: the sentence of R131g, the button usable, no polling, still in manual use" "$(st)|$(js "document.querySelector('$BACK').disabled")|$(polls)" "Leaving backup Wi-Fi failed. The router tries again within 5 minutes.|false|30"
click "$BACK"
wait_for "window.lwbCalls.filter(function(c) { return /^back/.test(c); }).length === 2" || fail "no second try after a failure"
back_with "{ ok: false, error: 'busy' }"
expect "busy: Already trying backup Wi-Fi." "$(st)|$(js "document.querySelector('$BACK').disabled")" "Already trying backup Wi-Fi.|false"
back_with "{ ok: false, error: 'none' }"
expect "none (no manual network any more): no words, the page reads again" "$(st)" ""
back_with "{ ok: false, error: 'down' }"
expect "down (4G went away between the page and the router): no words; the state decides the note" "$(st)" ""
mount "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
js "window.lwbR.backReply = { ok: false, error: 'something-new' }; window.lwbR.leaving = true; true" >/dev/null
click "$BACK"
wait_for "window.lwiPolls.length === 2" || fail "an unknown word did not start the polling"
expect "a word nobody knows: treated like started, the router's record decides" "$(st)|$(polls)" "$LEAVEWORDS|30,5"
# the record of a leave that ended in busy
mount "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
js "window.lwbR.backReply = { ok: true, result: 'started' }; window.lwbR.leaving = true; true" >/dev/null
click "$BACK"
wait_for "window.lwiPolls.length === 2" || fail "no polling"
js "window.lwbR.back = { state: 'done', result: 'busy', ssid_hex: '', at: 1800000010 }; window.lwbR.leaving = false; true" >/dev/null
tick_page
expect "a leave the router could not start for a running try: Already trying backup Wi-Fi." "$(st)|$(polls)" "Already trying backup Wi-Fi.|30"
# a page opened during a leave keeps waiting for it, as for a click's tries
mount "{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Hotspot-Phone', 'psk', 'In use')], manual: true, leaving: true, back: { state: 'running', result: '', ssid_hex: '', at: 1800000000 } }" "$(manual 7 "'Hotspot-Phone'" true)"
expect "opened during a leave: the words, the quick poll, the button off" "$(st)|$(polls)|$(js "document.querySelector('$BACK').disabled")" "$LEAVEWORDS|30,5|true"

# --- Status > Internet: manual use (R131g, R131i, R128b) ---------------------------------------------------------------------------------------------------------
mount_int "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
expect "the order in Connection: verdict, line, Back to 4G with its hint, the link, Last check" "$(js "[].map.call(document.querySelectorAll('$CONN > *'), function(e) { return e.getAttribute('data-lw') || e.tagName.toLowerCase(); }).slice(0, 6).join()")" "h3,verdict,descr,usenow-block,manage,lastcheck"
expect "the verdict, the line" "$(q "$CONN [data-lw=verdict]")|$(q "$CONN [data-lw=descr]")" "Internet works (backup Wi-Fi)|Through Hotspot-Phone. Chosen in LuCI. 4G works too."
expect "Back to 4G is the one filled button of Connection; no Use backup Wi-Fi now, no Try again" "$(q "$BLOCK $BACK")|$(js "document.querySelectorAll('$CONN .important').length")|$(has "$USE")|$(has '[data-lw=retry]')" "Back to 4G|1|false|false"
expect "its hint is the plain one (there is a link right below)" "$(q "$BLOCK $HINT")" "$BKHINT"
expect "the link to the page and the line about the 4G rows stay" "$(q "$CONN [data-lw=manage]")|$(q "$CONN [data-lw=cellular-note]")" "Manage backup networks: Network › Backup Wi-Fi|Network, Signal and Ping below are for 4G, not for the backup Wi-Fi."
mount_int "$LISTIN" "$(manual 6 "'Hotspot-Phone'" false "lwiSince('2027-01-15 06:50')")"
expect "4G down: the line with the time, Back to 4G off with its note" "$(q "$CONN [data-lw=descr]")|$(js "document.querySelector('$BACK').disabled")|$(q "$BLOCK $NOTE")" "Through Hotspot-Phone. Chosen in LuCI. 4G down since 06:50.|true|4G is down now. Back to 4G works once 4G is back."
# Back to 4G from this page
mount_int "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
js "window.lwbR.list[1].outcome = 'Worked last time'; window.lwbR.manual = false; window.lwiReply = lwiBase(7); true" >/dev/null
click "$BACK"
wait_for "document.querySelector('$BLOCK $STATUS') && document.querySelector('$BLOCK $STATUS').textContent === '$BACKON'" || fail "no Back on 4G. on Status > Internet"
expect "Status > Internet: left; Use backup Wi-Fi now with Back on 4G.; the verdict is Internet works" "$(q "$BLOCK $USE")|$(q "$CONN [data-lw=verdict]")|$(has '[data-lw=manage]')|$(polls)" "Use backup Wi-Fi now|Internet works|true|30"
mount_int "$LISTIN" "$(manual 7 "'Hotspot-Phone'" true)"
js "window.lwbR.backReply = { ok: false, error: 'failed' }; true" >/dev/null
click "$BACK"
wait_for "document.querySelector('$BLOCK $STATUS').textContent.indexOf('failed') > 0" || fail "no failure sentence on Status > Internet"
expect "Status > Internet: failed" "$(st)|$(js "document.querySelector('$BACK').disabled")" "Leaving backup Wi-Fi failed. The router tries again within 5 minutes.|false"
# read-only: the verdict and the link, no button (R131d)
mount_page "$(manual 7 "'Hotspot-Phone'" true)" "window.lwiReadOnly = true; window.lwbFake($LISTIN)"
expect "read-only: the line and the link, no button, no hint, no note" "$(q "$CONN [data-lw=descr]")|$(has '[data-lw=manage]')|$(has "$BLOCK")|$(has "$BACK")" "Through Hotspot-Phone. Chosen in LuCI. 4G works too.|true|false|false"
js 'window.lwiReadOnly = false; true' >/dev/null

# --- the Overview widget (R128, R131i) ---------------------------------------------------------------------------------------------------------------------------
WV='[data-lw=widget] [data-lw=verdict]'
WD='[data-lw=widget] [data-lw=descr]'
mount_widget "$(manual 7 "'Hotspot-Phone'" true)"
expect "manual use, 4G works" "$(q "$WV")|$(q "$WD")" "Internet works (backup Wi-Fi)|Through Hotspot-Phone. Chosen in LuCI. 4G works too."
mount_widget "$(manual 6 "'Hotspot-Phone'" false "lwiSince('2027-01-15 06:50')")"
expect "manual use, 4G down since" "$(q "$WD")" "Through Hotspot-Phone. Chosen in LuCI. 4G down since 06:50."
mount_widget "$(manual 6 "'Hotspot-Phone'" false "lwiSince('2027-01-15 06:50', true)")"
expect "~ where the clock was not set" "$(q "$WD")" "Through Hotspot-Phone. Chosen in LuCI. 4G down since ~06:50."
for row in 2 3 4 5 6 7; do
    mount_widget "lwiBase($row, { sim_pin: true, network: 'EDGE', radio: 'lte', lte_online: true, backup: { active: true, manual: true, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: $NO_TIME } })"
    expect "row $row of the table, with a network in manual use: the backup row" "$(q "$WV")|$(q "$WD")" "Internet works (backup Wi-Fi)|Through Hotspot-Phone. Chosen in LuCI. 4G works too."
done
mount_widget "lwiBase(6, { lte_online: false, backup: { active: true, manual: false, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })"
expect "automatic use: no Chosen in LuCI" "$(q "$WD")" "Through Hotspot-Phone. 4G down since 06:50. The router returns to 4G by itself."

# --- hostile names, as text, in every place of manual use (R109a, R89a) ------------------------------------------------------------------------------------------
js "window.EVIL = '<img src=x onerror=lwbXss=1>'; window.QUOTE = 'a<b>bold</b>&amp; \"q\" \\'x\\''; window.RTL = 'אבג‮evil'; true" >/dev/null
for name in EVIL QUOTE RTL; do
    want="'Through ' + $name + '. Chosen in LuCI. 4G works too.'"
    mount_widget "$(manual 7 "$name" true)"
    expect "the widget shows $name as text" "$(js "document.querySelector('$WD').textContent === $want")" true
    mount_int "{ list: [lwbN($name, 'psk', 'In use')], manual: true }" "$(manual 7 "$name" true)"
    expect "Status > Internet shows $name as text" "$(js "document.querySelector('$CONN [data-lw=descr]').textContent === $want")" true
    mount "{ list: [lwbN($name, 'psk', 'In use')], manual: true }" "$(manual 7 "$name" true)"
    expect "the page shows $name as text, in the line and in the list" "$(js "document.querySelector('$PAGE [data-lw=lead] [data-lw=descr]').textContent === $want && document.querySelector('$PAGE [data-lw=row] [data-lw=name]').textContent === $name")" true
    click "$PAGE [data-lw=remove]"
    expect "the dialog of Remove shows $name as text" "$(js "document.querySelector('#modal_overlay [data-lw=mname]').textContent === $name")" true
    click '#modal_overlay [data-lw=mcancel]'
done
sleep 0.5
expect "no script ran, no element came out of a name" "$(js 'window.lwbXss === undefined && document.querySelectorAll(".lwb img, .lwb b, .lwi img, .lwi b, #modal_overlay img, #modal_overlay b").length === 0')" true
expect "no promise was left unhandled" "$(js '!window.lwiUnhandled')" true
echo ok

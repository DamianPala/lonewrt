#!/usr/bin/env bash
# The `Edit` button of Network > Backup Wi-Fi (SPEC R118f, D428, D431, R120, R89a, R109b, R109c) in a headless browser, with the real
# luci.js and cbi.js, a stand-in for the answers of the router and a stand-in `ui` that shows a dialog as ui.js does: the button
# only in the rows with `Password saved`, between Test and Remove, off while the row is `In use` or `Trying now` and on in the
# others; the dialog (static title `Change password`, the network's name as text, an empty password field with `Show password`,
# Cancel first and focused on the field, Escape and Cancel call nothing, Tab kept inside, focus back on the row's Edit); the
# refusals of the page's own check (the sentences of `Add`) and of the router (`in-use`, `not-found`, a failed save) with the dialog
# kept and the field emptied; Save: the call `edit <hex> <password as hex>`, the row at its place with `Not tried yet`, `Saved` beside the list, no
# password left in the page; hostile names as text; read-only sessions with no button; five buttons in a row at 360 px and 320 px.
# LW_LUCI_INT_DIR points at another copy of the files, to see the test fail on it.
LWT_NAME=bk-edit
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"
# shellcheck source=tests/luci-browser/theme.bash
source "$(dirname "$0")/theme.bash"

[ -f "$RES/view/network/backup-wifi.js" ] || fail "no view/network/backup-wifi.js"
open_page
theme_load
PAGE='[data-lw=page]'
SAVED="$PAGE [data-lw=saved-list]"
click() { js "document.querySelector('$1').click(); true" >/dev/null; }
type_in() { js "var e = document.querySelector('$1'); e.value = $2; e.dispatchEvent(new Event('input', { bubbles: true })); true" >/dev/null; }
mount() { mount_backup "${2:-lwiBase(7)}" "window.lwbFake($1)"; }
dialog() { js "document.body.classList.contains('modal-overlay-active')"; }
mtext() { js "document.querySelector('#modal_overlay .modal').innerText.replace(/\\s+/g, ' ').trim()"; }
rows() { js "[].map.call(document.querySelectorAll('$PAGE [data-lw=list] [data-lw=row]'), function(r) { return r.querySelector('[data-lw=name]').textContent; }).join('|')"; }
outcomes() { js "[].map.call(document.querySelectorAll('$PAGE [data-lw=outcome]'), function(c) { return c.textContent; }).join('|')"; }
buttons() { js "[].map.call(document.querySelectorAll('$PAGE [data-lw=row]'), function(r) { return [].map.call(r.querySelectorAll('button'), function(b) { return b.textContent + (b.disabled ? '(off)' : ''); }).join(); }).join('|')"; }
hexof() { printf %s "$1" | od -An -tx1 | tr -d ' \n'; }
edits() { js "window.lwbR.log.filter(function(l) { return /^edit/.test(l); }).join('|')"; }
focused() { js "document.activeElement.getAttribute('data-k')"; }
focus_in_dialog() { js "document.activeElement.getAttribute('data-k')"; }
gone() { wait_for "!document.body.classList.contains('modal-overlay-active')" || fail "the dialog did not close"; }
H_OFFICE=$(hexof Office-2G); H_CAFE=$(hexof Cafe-Guest); H_HOT=$(hexof Hotspot-Phone); H_GAR=$(hexof Garage-AP); H_SHOP=$(hexof Shop-WiFi)
js "window.lwNow = 1800000000000; Date.now = function() { return window.lwNow; }; true" >/dev/null

# --- the button in each row (R118f) ---------------------------------------------------------------------------------------------
mount "{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk', 'Wrong password')] }"
expect "Edit stands between Test and Remove in the rows with Password saved, and no Edit stands in the row with No password" "$(buttons)" "Up(off),Down,Test,Edit,Remove|Up,Down,Test,Remove|Up,Down(off),Test,Edit,Remove"
expect "the button is named by its network and has LuCI's classes (not the filled one)" "$(js "var b = document.querySelector('$PAGE [data-k=edit-$H_OFFICE]'); b.getAttribute('aria-label') + '|' + b.className + '|' + b.getAttribute('data-lw')")" "Edit Office-2G|btn cbi-button cbi-button-action|edit"
# in use, being tried: off in that row only, the others stay usable while a try runs (R118f)
mount "{ list: [lwbN('Office-2G', 'psk', 'In use'), lwbN('Cafe-Guest', 'open'), lwbN('Hotspot-Phone', 'psk', 'Wrong password'), lwbN('Garage-AP', 'psk', 'Trying now'), lwbN('Shop-WiFi', 'psk')], trying: true }"
expect "In use and Trying now: Edit is off in those rows; no Test while a network is in use" "$(buttons)" "Up(off),Down,Edit(off),Remove|Up,Down,Remove|Up,Down,Edit,Remove|Up,Down,Edit(off),Remove|Up,Down(off),Edit,Remove"
click "$PAGE [data-k=edit-$H_OFFICE]"
expect "a click on the off button opens nothing and calls nothing" "$(dialog)|$(js 'window.lwbCalls.filter(function(c) { return !/^read/.test(c); }).length')" "false|0"
# a test of this page on a network: its Edit is off while it runs (the router refuses it as well), the others stay
mount "{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Hotspot-Phone', 'psk')], testJob: { state: 'running', result: '', ssid_hex: '$H_OFFICE', at: 1800000000 } }"
expect "a test of Office-2G is running: its Edit is off, the other's is on" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=edit]'), function(b) { return b.disabled; }).join()")" "true,false"
# read-only: no Edit (R118e)
mount_backup 'lwiBase(7)' "window.lwiReadOnly = true; window.lwbFake({ list: [lwbN('Office-2G', 'psk'), lwbN('Cafe-Guest', 'open')] })"
expect "read-only: no Edit button, no button at all" "$(has "$PAGE [data-lw=edit]")|$(has "$PAGE button")" "false|false"
js 'window.lwiReadOnly = false; true' >/dev/null

# --- the dialog (R118f, R89a, runbook 8) ----------------------------------------------------------------------------------------
mount "{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk', 'Wrong password')] }"
click "$PAGE [data-k=edit-$H_HOT]"
expect "the dialog is named by its static title" "$(dialog)|$(js "document.querySelector('#modal_overlay .modal h4').textContent + '|' + document.querySelector('#modal_overlay .modal').getAttribute('aria-labelledby') + '|' + document.querySelector('#modal_overlay .modal h4').id + '|' + document.querySelector('#modal_overlay .modal').className")" "true|Change password|lwb-mt|lwb-mt|modal lwb-modal"
expect "the texts: the name, an empty password field with its rule, Show password, Cancel and Save" "$(mtext)" "Change password Network: Hotspot-Phone Password 8 to 63 characters. Show password Cancel Save"
expect "the field is empty, a password field, and has the focus" "$(js "var i = document.querySelector('#modal_overlay [data-lw=m-pw]'); i.value + '|' + i.type + '|' + (document.activeElement === i) + '|' + i.getAttribute('autocomplete')")" "|password|true|new-password"
expect "the name is text in its own element" "$(js "document.querySelector('#modal_overlay [data-lw=mname]').textContent")" "Hotspot-Phone"
expect "Cancel comes first and is enabled; .right is a direct child of the dialog (Escape needs it)" "$(js "var d = document.querySelector('#modal_overlay .modal'), b = d.querySelector('.right > button'); [b.textContent, b.disabled, d.querySelector(':scope > .right') !== null].join()")" "Cancel,false,true"
expect "Save is the one filled button of the dialog, and Cancel is plain" "$(js "[].map.call(document.querySelectorAll('#modal_overlay .modal button'), function(b) { return b.textContent + ':' + b.className.trim(); }).join('|')")" "Cancel:btn|Save:btn cbi-button cbi-button-action important"
expect "Tab on the last button goes to the first, Shift+Tab on the first to the last" "$(js "var d = document.querySelector('#modal_overlay .modal'), f = [].filter.call(d.querySelectorAll('input, button'), function(x) { return !x.disabled; }); f[f.length - 1].focus(); d.dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', bubbles: true, cancelable: true })); var a = document.activeElement === f[0]; f[0].focus(); d.dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', shiftKey: true, bubbles: true, cancelable: true })); a + '|' + (document.activeElement === f[f.length - 1])")" "true|true"
type_in '#modal_overlay [data-lw=m-pw]' "'Synthetic-Canary!'"
js "document.getElementById('modal_overlay').dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); true" >/dev/null
expect "Escape closes it, calls nothing, returns the focus to the row's Edit" "$(dialog)|$(edits)|$(js "window.lwbCalls.filter(function(c) { return !/^read/.test(c); }).length")|$(focused)" "false||0|edit-$H_HOT"
expect "nothing of what was typed stays in the page after Escape" "$(js "document.documentElement.outerHTML.indexOf('Synthetic-Canary') < 0 && document.querySelectorAll('#modal_overlay input').length === 0")" true
click "$PAGE [data-k=edit-$H_HOT]"
expect "a new dialog starts with an empty field" "$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').value")" ""
click '#modal_overlay [data-lw=mcancel]'
expect "Cancel does the same" "$(dialog)|$(edits)|$(focused)" "false||edit-$H_HOT"
click "$PAGE [data-k=edit-$H_HOT]"
js 'ui.hideModal(); true' >/dev/null
wait_for "document.activeElement.getAttribute('data-k') === 'edit-$H_HOT'" || fail "a dialog closed from outside did not return the focus"

# --- the page's own check: the sentences of Add, nothing sent -----------------------------------------------------------------
click "$PAGE [data-k=edit-$H_HOT]"
click '#modal_overlay [data-lw=msave]'
expect "an empty password" "$(q '#modal_overlay [data-lw=merr]')|$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').classList.contains('cbi-input-invalid') + '|' + (document.activeElement.getAttribute('data-k'))")" "The password must have 8 to 63 characters.|true|m-pw"
type_in '#modal_overlay [data-lw=m-pw]' "'abc123'"
click '#modal_overlay [data-lw=msave]'
expect "a short password" "$(q '#modal_overlay [data-lw=merr]')" "The password must have 8 to 63 characters."
type_in '#modal_overlay [data-lw=m-pw]' "'$(printf 'x%.0s' $(seq 64))'"
click '#modal_overlay [data-lw=msave]'
expect "a password of 64" "$(q '#modal_overlay [data-lw=merr]')" "The password must have 8 to 63 characters."
type_in '#modal_overlay [data-lw=m-pw]' "'hasło-zażółć-9'"
click '#modal_overlay [data-lw=msave]'
expect "a password with letters outside ASCII" "$(q '#modal_overlay [data-lw=merr]')" "The password can use only plain English letters (A-Z, a-z), digits (0-9), spaces and common symbols such as ! @ # \$ % (no accented letters, € or emoji)."
expect "what was typed stays in the field after the page's own refusal, and nothing was sent" "$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').value")|$(edits)" "hasło-zażółć-9|"
type_in '#modal_overlay [data-lw=m-pw]' "'Synthetic-Canary!'"
js "document.querySelector('#lwb-mshow').click(); true" >/dev/null
expect "Show password turns the field into text, keeps the text and the focus is on the checkbox" "$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').type + '|' + document.querySelector('#modal_overlay [data-lw=m-pw]').value")|$(focus_in_dialog)" "text|Synthetic-Canary!|m-show"
click '#modal_overlay [data-lw=mcancel]'

# --- a good Save: the call, the place, Not tried yet, Saved beside the list, no password left ---------------------------------
mount "{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk', 'Wrong password'), lwbN('Garage-AP', 'psk', 'Could not connect')] }"
click "$PAGE [data-k=edit-$H_HOT]"
type_in '#modal_overlay [data-lw=m-pw]' "'Synthetic-Canary!'"
js 'window.lwbHold = "edit"; true' >/dev/null
click '#modal_overlay [data-lw=msave]'
expect "while the call is out Save is off and spins" "$(js "var b = document.querySelector('#modal_overlay [data-lw=msave]'); b.disabled + '|' + b.classList.contains('spinning')")" "true|true"
js 'window.lwbRelease(); true' >/dev/null
gone
wait_for "document.querySelector('$SAVED').textContent === 'Saved'" || fail "no Saved beside the list after Edit"
expect "the router got the name and the password as hex, and nothing else" "$(js "window.lwbR.log.filter(function(l) { return !/^read/.test(l); }).join('|') === 'edit ' + lwbHex('Hotspot-Phone') + ' ' + lwbHex('Synthetic-Canary!')")" true
expect "the network keeps its place and shows Not tried yet; the others keep theirs" "$(rows)|$(outcomes)" "Office-2G|Cafe-Guest|Hotspot-Phone|Garage-AP|Worked last time|Not in range|Not tried yet|Could not connect"
expect "the focus is on the row's Edit" "$(focused)" "edit-$H_HOT"
expect "no notification" "$(js 'window.lwNotes.length')" 0
expect "the page holds no password: not in the markup, not in a field, not in the dialog's remains, not in a note" "$(js "document.documentElement.outerHTML.indexOf('Synthetic-Canary') < 0 && [].every.call(document.querySelectorAll('input'), function(i) { return i.value.indexOf('Synthetic') < 0; }) && document.querySelectorAll('#modal_overlay input').length === 0 && window.lwNotes.join().indexOf('Synthetic') < 0")" true
wait_for "document.querySelector('$SAVED').textContent === ''" || fail "Saved did not go after 2.5 s"
# the router's own refusal of the password (a word the page checked already): the sentence, the field emptied, the focus on it
click "$PAGE [data-k=edit-$H_HOT]"
type_in '#modal_overlay [data-lw=m-pw]' "'Synthetic-Canary!'"
js "window.lwbR.editError = 'password-characters'; true" >/dev/null
click '#modal_overlay [data-lw=msave]'
wait_for "document.querySelector('#modal_overlay [data-lw=merr]') !== null" || fail "no refusal in the dialog"
expect "a refusal of the router's password rule: the dialog stays with its sentence, the field is empty and has the focus" "$(dialog)|$(q '#modal_overlay [data-lw=merr]' | cut -c1-39)|$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').value")|$(focus_in_dialog)" "true|The password can use only plain English||m-pw"
click '#modal_overlay [data-lw=mcancel]'

# --- the refusals of the router (R118f): in use, gone, a failed save ------------------------------------------------------------
mount "{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Hotspot-Phone', 'psk', 'Wrong password')] }"
click "$PAGE [data-k=edit-$H_HOT]"
type_in '#modal_overlay [data-lw=m-pw]' "'Synthetic-Canary!'"
js "window.lwbR.editError = 'in-use'; window.lwbR.list[1].outcome = 'Trying now'; true" >/dev/null
click '#modal_overlay [data-lw=msave]'
wait_for "document.querySelector('#modal_overlay [data-lw=merr]') !== null" || fail "no in-use refusal in the dialog"
expect "in use: the sentence of the spec in the dialog's error line, the dialog stays, the field is empty" "$(dialog)|$(q '#modal_overlay [data-lw=merr]')|$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').value")" "true|This network is in use or being tried now. Change its password later.|"
expect "the error line is an alert, Cancel has the focus" "$(js "document.querySelector('#modal_overlay [data-lw=merr]').getAttribute('role')")|$(focus_in_dialog)" "alert|mcancel"
wait_for "document.querySelector('$PAGE [data-k=edit-$H_HOT]').disabled" || fail "the page behind the dialog was not read again"
expect "the page behind it was read again: the row's Edit is off now, the old password was not changed" "$(buttons)|$(outcomes)" "Up(off),Down,Test,Edit,Remove|Up,Down(off),Test,Edit(off),Remove|Worked last time|Trying now"
click '#modal_overlay [data-lw=mcancel]'
expect "Cancel closes it; the focus goes to the row's Edit, which is off, so it stays where it is" "$(dialog)|$(edits | grep -c .)" "false|1"
mount "{ list: [lwbN('Office-2G', 'psk'), lwbN('Hotspot-Phone', 'psk', 'Wrong password')] }"
click "$PAGE [data-k=edit-$H_HOT]"
type_in '#modal_overlay [data-lw=m-pw]' "'Synthetic-Canary!'"
js "window.lwbR.list = window.lwbR.list.filter(function(n) { return n.name !== 'Hotspot-Phone'; }); true" >/dev/null
click '#modal_overlay [data-lw=msave]'
wait_for "document.querySelector('#modal_overlay [data-lw=merr]') !== null" || fail "no not-found refusal in the dialog"
expect "gone from the list: its sentence, the dialog stays, the field is empty" "$(dialog)|$(q '#modal_overlay [data-lw=merr]')|$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').value")" "true|This network is no longer in the list.|"
wait_for "document.querySelectorAll('$PAGE [data-lw=row]').length === 1" || fail "the page did not read the list again"
expect "the page read the list again: the row is gone" "$(rows)" "Office-2G"
click '#modal_overlay [data-lw=mcancel]'
expect "Cancel: the row's Edit is gone, so the focus goes to the heading of the list" "$(dialog)|$(focused)" "false|h-list"
# a failed save keeps what was typed (R118e), as at Add
mount "{ list: [lwbN('Office-2G', 'psk', 'Wrong password')], failWrites: 1 }"
click "$PAGE [data-k=edit-$H_OFFICE]"
type_in '#modal_overlay [data-lw=m-pw]' "'Synthetic-Canary!'"
click '#modal_overlay [data-lw=msave]'
wait_for "document.querySelector('#modal_overlay [data-lw=merr]') !== null" || fail "no failed-save sentence in the dialog"
expect "a failed save: the sentence, the dialog stays with what was typed, Save is usable again, the outcome is the old one" "$(dialog)|$(q '#modal_overlay [data-lw=merr]')|$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').value + '|' + document.querySelector('#modal_overlay [data-lw=msave]').disabled")|$(outcomes)" "true|The change could not be saved. The list stays as it was.|Synthetic-Canary!|false|Wrong password"
click '#modal_overlay [data-lw=msave]'
gone
expect "the second try saved it" "$(edits | tr '|' '\n' | grep -c .)|$(outcomes)" "2|Not tried yet"
expect "the page holds no password after the dialog closed" "$(js "document.documentElement.outerHTML.indexOf('Synthetic-Canary') < 0 && document.querySelectorAll('#modal_overlay input').length === 0")" true
# Enter in the field does what Save does
mount "{ list: [lwbN('Office-2G', 'psk', 'Wrong password')] }"
click "$PAGE [data-k=edit-$H_OFFICE]"
type_in '#modal_overlay [data-lw=m-pw]' "'Synthetic-Canary!'"
js "document.querySelector('#modal_overlay [data-lw=m-pw]').dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true })); true" >/dev/null
gone
expect "Enter saved it" "$(outcomes)" "Not tried yet"

# --- hostile names stay text (R109a, R89a) --------------------------------------------------------------------------------------
js "window.HOSTILE = ['<img src=x onerror=lwbXss=1>', 'a<b>bold</b>&amp; \"q\" \\'x\\'', 'אבגדה‮evil', '0123456789012345678901234567890A']; true" >/dev/null
mount "{ list: [lwbN(HOSTILE[0], 'psk'), lwbN(HOSTILE[1], 'psk'), lwbN(HOSTILE[2], 'psk'), lwbN(HOSTILE[3], 'psk')] }"
for i in 0 1 2 3; do
    click "$PAGE [data-lw=row]:nth-child($((i + 2))) [data-lw=edit]"
    expect "name $i is literal text in the dialog and in the label of the button" "$(js "document.querySelector('#modal_overlay [data-lw=mname]').textContent === HOSTILE[$i] && document.querySelectorAll('#modal_overlay img, #modal_overlay b').length === 0 && document.querySelector('$PAGE [data-lw=row]:nth-child($((i + 2))) [data-lw=edit]').getAttribute('aria-label') === 'Edit ' + HOSTILE[$i]")" true
    click '#modal_overlay [data-lw=mcancel]'
done
expect "no script of a name ran" "$(js 'window.lwbXss === undefined')" true

# --- the look: five buttons in a row, LuCI's own size on a wide screen, 44 px and no overflow at phone width ------------------------
WIDE='(function() { var w = window.innerWidth; var out = [].filter.call(document.querySelectorAll(".lwb *"), function(e) { return e.getBoundingClientRect().right > w + 1; }); return out.length === 0 && document.documentElement.scrollWidth <= w; })()'
FULL="{ list: [lwbN('WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWW', 'psk', 'Wrong password'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk', 'Worked last time')] }"
ab set viewport 1400 900 >/dev/null
mount "$FULL"
expect "1400 px: five buttons in the first row, and the page fits" "$(js "document.querySelectorAll('$PAGE [data-lw=row]')[0].querySelectorAll('button').length")|$(js "$WIDE")" "5|true"
expect_stock_buttons "1400 px: Edit is as high as LuCI's own buttons" "$PAGE [data-lw=edit]"
expect "1400 px: the five buttons of a row stand on one line" "$(js "var r = document.querySelectorAll('$PAGE [data-lw=row]')[0], t = [].map.call(r.querySelectorAll('button'), function(b) { return Math.round(b.getBoundingClientRect().top); }); t.every(function(x) { return x === t[0]; })")" true
click "$PAGE [data-lw=edit]"
expect_stock_buttons "1400 px: the buttons of the dialog" '#modal_overlay .modal button'
expect "1400 px: right-aligned, Cancel first, Save the one filled button" "$(js "var r = document.querySelector('#modal_overlay .modal .right'); [r.firstChild.textContent, r.lastChild.textContent, getComputedStyle(r).textAlign, r.querySelectorAll('.important').length].join()")" "Cancel,Save,right,1"
click '#modal_overlay [data-lw=mcancel]'
ONELINE="[].every.call(document.querySelectorAll('$PAGE [data-lw=outcome], $PAGE .lwb-list .th'), function(e) { return e.getBoundingClientRect().height < 1.8 * parseFloat(getComputedStyle(e).fontSize) + 20; })"
OUTCOMES="{ list: [lwbN('Office-2G', 'psk', 'Not tried yet'), lwbN('Cafe-Guest', 'open', 'Wrong password'), lwbN('Hotspot-Phone', 'psk', 'Wrong password')] }"
ab set viewport 1400 900 >/dev/null
mount "$OUTCOMES"
expect "1400 px: the short outcomes and the headers stand on one line beside five row buttons" "$(js "[].every.call(document.querySelectorAll('$PAGE [data-lw=outcome]'), function(e) { return e.getClientRects().length === 1 && e.getBoundingClientRect().height < 1.8 * parseFloat(getComputedStyle(e).fontSize); }) && $ONELINE")" true
for width in 620 680; do
    ab set viewport "$width" 800 >/dev/null
    mount "$OUTCOMES"
    expect "$width px: between the stacked cards and the wide table the list stays inside the screen" "$(js "document.querySelector('$PAGE .lwb-list').getBoundingClientRect().right <= window.innerWidth + 1 && document.documentElement.scrollWidth <= window.innerWidth")" true
done
for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    mount "$FULL"
    expect "$width px: the page fits with five buttons in a row and a name of 32 wide letters" "$(js "$WIDE")" true
    expect_touch_buttons "$width px: the row's buttons, Edit among them, are 44 pixels high" "$PAGE [data-lw=row] button"
    expect "$width px: the buttons of a row wrap inside the row, none wider than the screen" "$(js "var r = document.querySelectorAll('$PAGE [data-lw=row]')[0]; [].every.call(r.querySelectorAll('button'), function(b) { var q = b.getBoundingClientRect(); return q.left >= 0 && q.right <= window.innerWidth && q.width >= 40; })")" true
    click "$PAGE [data-lw=edit]"
    expect_touch_buttons "$width px: the buttons of the dialog are 44 pixels high" '#modal_overlay .modal button'
    expect "$width px: the dialog fits, its field is as wide as the dialog's content" "$(js 'var m = document.querySelector("#modal_overlay .modal").getBoundingClientRect(); m.left >= 0 && m.right <= window.innerWidth')" true
    expect "$width px: the name of 32 wide letters stays inside the dialog" "$(js 'var m = document.querySelector("#modal_overlay .modal").getBoundingClientRect(), n = document.querySelector("#modal_overlay [data-lw=mname]").getBoundingClientRect(); n.right <= m.right + 1')" true
    click '#modal_overlay [data-lw=mcancel]'
done
echo ok

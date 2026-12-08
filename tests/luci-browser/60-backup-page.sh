#!/usr/bin/env bash
# The page Network > Backup Wi-Fi (SPEC R118 to R118e, R122a, R109a, R109c, R89a) in a headless browser, with the real luci.js
# and cbi.js, a stand-in for the answers of its helpers and a stand-in `ui` that shows a dialog as ui.js does: the list
# with its order, outcome and `Password saved` or `No password`; hostile names, as text (HTML, quotes, RTL, 32 bytes);
# immediate saves with `Saved` beside the control and one timer; Up, Down and Remove with the dialog (its texts by case,
# Cancel first and focused, Escape, Tab kept inside, focus back); Scan and its states; adding from the scan and by name
# with every refusal sentence of R118a and the open-network warning; a failed write that keeps the list and the dialog; the full
# list; read-only; an unreadable list and `Try again`; and that the page never holds a password.
# LW_LUCI_INT_DIR points at another copy of the files, to see the test fail on it.
LWT_NAME=bk-page
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"

[ -f "$RES/view/network/backup-wifi.js" ] || fail "no view/network/backup-wifi.js"
open_page
PAGE='[data-lw=page]'
# click SELECTOR, keys SELECTOR VALUE-JS: act on the page
click() { js "document.querySelector('$1').click(); true" >/dev/null; }
type_in() { js "var e = document.querySelector('$1'); e.value = $2; e.dispatchEvent(new Event('input', { bubbles: true })); true" >/dev/null; }
settled() { wait_for 'window.lwbCalls.length >= 0'; sleep 0.4; }
rows() { js "[].map.call(document.querySelectorAll('$PAGE [data-lw=list] [data-lw=row]'), function(r) { return r.querySelector('[data-lw=name]').textContent; }).join('|')"; }
install() { js "window.lwbFake($1)" >/dev/null; }
mount() { mount_backup "${2:-lwiBase(7)}" "window.lwbFake($1)"; }
dialog() { js "document.body.classList.contains('modal-overlay-active')"; }
mtext() { js "document.querySelector('#modal_overlay .modal').innerText.replace(/\\s+/g, ' ').trim()"; }

# --- the list: order, outcome, password, words (R118, R122a) -------------------------------------------------------------------
mount "{ list: [lwbN('Office-2G', 'psk', 'In use'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk', 'Wrong password')] }" 'lwiBase(7)'
expect "the title" "$(q "$PAGE h2")" "Backup Wi-Fi"
expect "no Save footer, no inline style" "$(js 'document.querySelectorAll(".cbi-page-actions, .cbi-button-save, .lwb [style]").length')" 0
expect "the networks in the order of the list" "$(rows)" "Office-2G|Cafe-Guest|Hotspot-Phone"
expect "the order numbers" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=row] .lwb-n'), function(c) { return c.textContent; }).join(',')")" "1,2,3"
expect "the password column: saved or none" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=row] .lwb-pwc'), function(c) { return c.textContent; }).join('|')")" "Password saved|No password|Password saved"
expect "the outcome of each" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=outcome]'), function(c) { return c.textContent; }).join('|')")" "In use|Not in range|Wrong password"
expect "the open network carries the warning under its name, the others none" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=row]'), function(r) { var o = r.querySelector('.lwb-open'); return o ? o.textContent : '-'; }).join('|')")" "-|Open network: anyone nearby can read and change what is sent unencrypted.|-"
expect "the hint under the list" "$(js "document.querySelector('$PAGE [data-lw=saved] .lwb-hint').textContent")" "The router tries the networks from the top. Up to 5 networks. To change a password, remove the network and add it again."
expect "the first Up and the last Down are off" "$(js "var r = document.querySelectorAll('$PAGE [data-lw=row]'); [r[0].querySelector('[data-lw=up]').disabled, r[2].querySelector('[data-lw=down]').disabled, r[1].querySelector('[data-lw=up]').disabled].join()")" "true,true,false"
expect "button classes: Up and Down action, Remove negative" "$(js "var r = document.querySelector('$PAGE [data-lw=row]'); [r.querySelector('[data-lw=up]').className, r.querySelector('[data-lw=remove]').className].join('|')")" "btn cbi-button cbi-button-action|btn cbi-button cbi-button-negative"
expect "the page reads the list, the state and nothing else when it opens" "$(js 'window.lwbCalls.map(function(c) { return c.split(" ")[0]; }).join()')" "read"
expect "it polls, at least once a minute" "$(js 'window.lwiPolls.length + "|" + (window.lwiPolls[0].s <= 60)')" "1|true"
expect "the outcome In use is marked, and the verdict of the router is not drawn without the state" "$(has '[data-lw=lead] [data-lw=verdict]')" false
expect "the description says the order" "$(q "$PAGE [data-lw=descr]")" "Wi-Fi networks this router may use for internet while 4G does not work. When 4G stops working, the router tries them in the order below within about 10 minutes, uses the first that gives internet, and returns to 4G by itself when 4G works again. While 4G works, Use backup Wi-Fi now moves the router to the first saved network that works, until you click Back to 4G."

# --- an empty list ---------------------------------------------------------------------------------------------------------------------
mount '{}'
expect "an empty list says so, and where to add" "$(q "$PAGE [data-lw=empty]")" "No backup networks saved yet. Add one below, from a scan or by its name."
expect "the description does not promise an order below" "$(js "document.querySelector('$PAGE [data-lw=descr]').textContent.includes('in your saved order')")" true
expect "no button of R131 with an empty list" "$(has '[data-lw=usenow]')" false
expect "the scan and the form are there" "$(has '[data-lw=scansec]')|$(has '[data-lw=addsec]')" "true|true"

# --- hostile names stay text (R109a, R89a) -------------------------------------------------------------------------------------------
js "window.HOSTILE = ['<img src=x onerror=lwbXss=1>', 'a<b>bold</b>&amp; \"q\" \\'x\\'', '\u05d0\u05d1\u05d2\u05d3\u05d4\u202eevil', '0123456789012345678901234567890A']; true" >/dev/null
mount "{ list: [lwbN(HOSTILE[0], 'psk'), lwbN(HOSTILE[1], 'open', 'In use'), lwbN(HOSTILE[2], 'psk'), lwbN(HOSTILE[3], 'psk')] }"
sleep 1
expect "no script of a name ran" "$(js 'window.lwbXss === undefined')" true
expect "no element came out of a name" "$(js 'document.querySelectorAll(".lwb img, .lwb b").length')" 0
expect "the names are literal text" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=row] [data-lw=name]'), function(n) { return n.textContent; }).join('\u0001') === HOSTILE.join('\u0001')")" true
expect "the labels of the buttons name them as text" "$(js "document.querySelector('$PAGE [data-lw=remove]').getAttribute('aria-label') === 'Remove ' + HOSTILE[0]")" true
click "$PAGE [data-lw=remove]"
expect "the dialog names the network as text" "$(js "document.querySelector('#modal_overlay [data-lw=mname]').textContent === HOSTILE[0]")" true
expect "no element in the dialog" "$(js 'document.querySelectorAll("#modal_overlay img, #modal_overlay b").length')" 0
click '#modal_overlay [data-lw=mcancel]'

# --- read-only (R118e, R131d): the list, no controls, one sentence --------------------------------------------------------------------------
mount_backup 'lwiBase(7)' "window.lwiReadOnly = true; window.lwbFake({ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Cafe-Guest', 'open')] })"
expect "the sentence" "$(q "$PAGE [data-lw=readonly]")" "This account can only look at this page. Changing backup Wi-Fi needs write access."
expect "the list shows" "$(rows)" "Office-2G|Cafe-Guest"
expect "no button, no field, no scan, no form" "$(js "document.querySelectorAll('$PAGE button, $PAGE input, $PAGE [data-lw=scansec], $PAGE [data-lw=addsec]').length")" 0
expect "no column of actions" "$(js "document.querySelectorAll('$PAGE .lwb-acts, $PAGE th').length")" 4
expect "the hint does not tell how to change the list" "$(js "document.querySelector('$PAGE [data-lw=saved] .lwb-hint').textContent")" "The router tries the networks from the top."
expect "the read-only page makes no write call" "$(js 'window.lwbCalls.filter(function(c) { return !/^read/.test(c); }).length')" 0
mount_backup 'lwiBase(7)' "window.lwiReadOnly = true; window.lwbFake({})"
expect "read-only, empty list" "$(q "$PAGE [data-lw=empty]")" "No backup networks saved."
js 'window.lwiReadOnly = false; true' >/dev/null

# --- an unreadable list (R118e): the sentence and Try again, also read-only; the scan and the form are hidden -----------------
mount '{ unreadable: true, list: [lwbN("Office-2G", "psk")] }'
expect "the sentence" "$(q "$PAGE [data-lw=unreadable]")" "Saved networks cannot be read."
expect "the description does not name an order below" "$(js "document.querySelector('$PAGE [data-lw=descr]').textContent.includes('in your saved order')")" true
expect "no list, no scan, no form (a save could overwrite a list the page never saw)" "$(js "document.querySelectorAll('$PAGE [data-lw=list], $PAGE [data-lw=scansec], $PAGE [data-lw=addsec]').length")" 0
expect "Try again is the one filled button" "$(js "var b = document.querySelector('$PAGE [data-lw=reread]'); b.textContent + '|' + b.className")" "Try again|btn cbi-button cbi-button-action important"
js 'window.lwbR.unreadable = false; true' >/dev/null
js 'window.lwbHold = "read"; true' >/dev/null
click "$PAGE [data-lw=reread]"
expect "Try again spins and is off while it reads" "$(js "var b = document.querySelector('$PAGE [data-lw=reread]'); b.disabled + '|' + b.classList.contains('spinning')")" "true|true"
js 'window.lwbRelease(); window.lwiRelease && 0; true' >/dev/null
wait_for "document.querySelector('$PAGE [data-lw=list]') !== null" || fail "Try again did not bring the list back"
expect "the list is back and the heading has the focus" "$(rows)|$(js "document.activeElement.getAttribute('data-k')")" "Office-2G|h-list"
mount_backup 'lwiBase(7)' "window.lwiReadOnly = true; window.lwbFake({ unreadable: true })"
expect "read-only sessions get Try again too (runbook 3.6)" "$(has "$PAGE [data-lw=reread]")" true
js 'window.lwiReadOnly = false; true' >/dev/null
mount_backup 'lwiBase(7)' "window.lwbRep = {}"
expect "a router that does not answer reads as an unreadable list" "$(q "$PAGE [data-lw=unreadable]")" "Saved networks cannot be read."


# --- immediate saves (R118): Up and Down, `Saved` beside the saved list, one timer; a failed write keeps the list -------------------
SAVED="$PAGE [data-lw=saved-list]"
hexof() { js "lwbHex('$1')"; }
mount "{ list: [lwbN('Office-2G', 'psk'), lwbN('Cafe-Guest', 'open'), lwbN('Hotspot-Phone', 'psk')] }"
H_OFFICE=$(hexof Office-2G); H_CAFE=$(hexof Cafe-Guest); H_HOT=$(hexof Hotspot-Phone)
expect "the saved region is in the page from the start, empty, and a status region" "$(js "var e = document.querySelector('$SAVED'); e.textContent + '|' + e.getAttribute('role')")" "|status"
click "$PAGE [data-k=down-$H_OFFICE]"
wait_for "document.querySelector('$SAVED').textContent === 'Saved'" || fail "no Saved after Down"
expect "Down: one call, with the name in hex and the way" "$(js 'window.lwbR.log.join()')" "move $H_OFFICE down"
expect "the new order is the router's" "$(rows)" "Cafe-Guest|Office-2G|Hotspot-Phone"
expect "the focus stays on the button that was pressed" "$(js "document.activeElement.getAttribute('data-k')")" "down-$H_OFFICE"
expect "no notification" "$(js 'window.lwNotes.length')" 0
wait_for "document.querySelector('$SAVED').textContent === ''" || fail "Saved did not go after 2.5 s"
# the last row's Down: the focus goes to its Up, as the pressed button is off now
click "$PAGE [data-k=down-$H_OFFICE]"
wait_for "document.querySelector('$SAVED').textContent === 'Saved'" || fail "no Saved after the second Down"
expect "a button that went off hands the focus to its twin" "$(js "document.activeElement.getAttribute('data-k')")" "up-$H_OFFICE"
expect "order after two moves" "$(rows)" "Cafe-Guest|Hotspot-Phone|Office-2G"
# a failed write: the list stays, a notification says so, no Saved
js 'window.lwbR.failWrites = 1; true' >/dev/null
click "$PAGE [data-k=up-$H_OFFICE]"
wait_for 'window.lwNotes.length === 1' || fail "no notification for a failed write"
expect "the notification says the list stays" "$(js 'window.lwNotes[0]')" "The change could not be saved. The list stays as it was."
expect "the list is the router's, unchanged" "$(rows)" "Cafe-Guest|Hotspot-Phone|Office-2G"
expect "no Saved after a failed write" "$(js "document.querySelector('$SAVED').textContent")" ""

# --- the dialog of Remove (R118e, runbook 8) ------------------------------------------------------------------------------------------------------------
mount "{ list: [lwbN('Office-2G', 'psk', 'In use'), lwbN('Cafe-Guest', 'open'), lwbN('Hotspot-Phone', 'psk')] }" 'lwiBase(7)'
click "$PAGE [data-k=remove-$H_OFFICE]"
expect "the dialog is shown, named by its title" "$(dialog)|$(js "document.querySelector('#modal_overlay .modal h4').textContent + '|' + document.querySelector('#modal_overlay .modal').getAttribute('aria-labelledby') + '|' + document.querySelector('#modal_overlay .modal h4').id")" "true|Remove this network?|lwb-mt|lwb-mt"
expect "its class scopes our styles" "$(js "document.querySelector('#modal_overlay .modal').className")" "modal lwb-modal"
expect "the text of a network in use with others" "$(mtext)" "Remove this network? Office-2G The router forgets this network and its password. To use it again, add it again. The router uses this network now and leaves it at once. It tries the other saved networks within 5 minutes; until one works, or 4G is back, there is no internet. If you opened this page remotely (not from your home network), you will lose access to this page too. Cancel Remove"
expect "Cancel comes first, is enabled and has the focus; .right is a direct child of the dialog (Escape needs it)" "$(js "var d = document.querySelector('#modal_overlay .modal'), b = d.querySelector('.right > button'); [b.textContent, b.disabled, document.activeElement === b, d.querySelector(':scope > .right') !== null].join()")" "Cancel,false,true,true"
expect "Remove in the dialog is the one filled button, and negative" "$(js "document.querySelector('#modal_overlay [data-lw=mremove]').className")" "btn cbi-button cbi-button-negative important"
# Tab stays inside, both ways
expect "Tab on the last button goes to the first" "$(js "var d = document.querySelector('#modal_overlay .modal'), bs = d.querySelectorAll('button'); bs[bs.length - 1].focus(); d.dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', bubbles: true, cancelable: true })); document.activeElement === bs[0]")" true
expect "Shift+Tab on the first goes to the last" "$(js "var d = document.querySelector('#modal_overlay .modal'), bs = d.querySelectorAll('button'); bs[0].focus(); d.dispatchEvent(new KeyboardEvent('keydown', { key: 'Tab', shiftKey: true, bubbles: true, cancelable: true })); document.activeElement === bs[bs.length - 1]")" true
# Escape cancels as ui.js does: the first .right > button is Cancel
js "document.getElementById('modal_overlay').dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); true" >/dev/null
expect "Escape closes it, changes nothing and returns the focus to Remove" "$(dialog)|$(js 'window.lwbR.log.length')|$(js "document.activeElement.getAttribute('data-k')")" "false|0|remove-$H_OFFICE"
click "$PAGE [data-k=remove-$H_OFFICE]"
click '#modal_overlay [data-lw=mcancel]'
expect "Cancel does the same" "$(dialog)|$(js 'window.lwbR.log.length')|$(js "document.activeElement.getAttribute('data-k')")" "false|0|remove-$H_OFFICE"
# a dialog that goes some other way than by its buttons (hideModal, a click on the overlay) is a cancel
click "$PAGE [data-k=remove-$H_OFFICE]"
js 'ui.hideModal(); true' >/dev/null
wait_for "document.activeElement.getAttribute('data-k') === 'remove-$H_OFFICE'" || fail "a dialog closed from outside did not return the focus"
# the texts by case: an open network, the network in use alone
click "$PAGE [data-k=remove-$H_CAFE]"
expect "an open network: no password to forget" "$(mtext)" "Remove this network? Cafe-Guest The router forgets this network. To use it again, add it again. Cancel Remove"
click '#modal_overlay [data-lw=mcancel]'
mount "{ list: [lwbN('Office-2G', 'psk', 'In use')] }"
click "$PAGE [data-k=remove-$H_OFFICE]"
expect "the only network, in use: nothing else to try" "$(mtext | grep -c 'There are no other saved networks; until 4G is back, there is no internet.')" 1
click '#modal_overlay [data-lw=mcancel]'
# Remove: a failed write keeps the dialog and says so, then it works
mount "{ list: [lwbN('Office-2G', 'psk', 'In use'), lwbN('Cafe-Guest', 'open'), lwbN('Hotspot-Phone', 'psk')], failWrites: 1 }"
click "$PAGE [data-k=remove-$H_OFFICE]"
js 'window.lwbHold = "remove"; true' >/dev/null
click '#modal_overlay [data-lw=mremove]'
expect "while the write is out the button is off and spins" "$(js "var b = document.querySelector('#modal_overlay [data-lw=mremove]'); b.disabled + '|' + b.classList.contains('spinning')")" "true|true"
js 'window.lwbRelease(); true' >/dev/null
wait_for "document.querySelector('#modal_overlay [data-lw=merr]') !== null" || fail "no error in the dialog after a failed write"
expect "the dialog stays, with the sentence, the list as it was and the button usable again" "$(dialog)|$(q '#modal_overlay [data-lw=merr]')|$(rows)|$(js "document.querySelector('#modal_overlay [data-lw=mremove]').disabled")" "true|The change could not be saved. The list stays as it was.|Office-2G|Cafe-Guest|Hotspot-Phone|false"
click '#modal_overlay [data-lw=mremove]'
wait_for "!document.body.classList.contains('modal-overlay-active')" || fail "the dialog did not close after a good write"
expect "the router was asked to remove that network, twice (the first failed)" "$(js 'window.lwbR.log.join()')" "remove $H_OFFICE,remove $H_OFFICE"
expect "the list is the router's, Saved shows beside it" "$(rows)|$(js "document.querySelector('$SAVED').textContent")" "Cafe-Guest|Hotspot-Phone|Saved"
expect "the focus is on the Remove of the row that took its place" "$(js "document.activeElement.getAttribute('data-k')")" "remove-$H_CAFE"
click "$PAGE [data-k=remove-$H_HOT]"
click '#modal_overlay [data-lw=mremove]'
wait_for "!document.body.classList.contains('modal-overlay-active')" || fail "the dialog did not close"
expect "after the last row went the focus goes to the previous one's Remove" "$(js "document.activeElement.getAttribute('data-k')")" "remove-$H_CAFE"
click "$PAGE [data-k=remove-$H_CAFE]"
click '#modal_overlay [data-lw=mremove]'
wait_for "!document.body.classList.contains('modal-overlay-active')" || fail "the dialog did not close"
expect "an empty list: the focus goes to the heading" "$(js "document.activeElement.getAttribute('data-k')")|$(has "$PAGE [data-lw=empty]")" "h-list|true"

# --- the scan (R118c) ---------------------------------------------------------------------------------------------------------------------------------------
SCANST="$PAGE [data-lw=scan-status]"
mount "{ list: [lwbN('Office-2G', 'psk')], scanReply: 'reject' }"
expect "before a scan: the button, the note about hidden networks, no table, no scan call" "$(q "$PAGE [data-lw=scan]")|$(q "$PAGE [data-lw=hidden-note]")|$(has "$PAGE [data-lw=scan-table]")|$(js 'window.lwbCalls.length')" "Scan|Hidden networks cannot be used.|false|1"
js 'window.lwbHold = "scan"; true' >/dev/null
click "$PAGE [data-lw=scan]"
expect "while it scans: off, spinning, and the state in the status region" "$(js "var b = document.querySelector('$PAGE [data-lw=scan]'); b.disabled + '|' + b.classList.contains('spinning') + '|' + document.querySelector('$SCANST').textContent")" "true|true|Scanning… This takes up to 30 seconds."
js 'window.lwbRelease(); true' >/dev/null
wait_for "document.querySelector('$SCANST').textContent === 'Scan failed. Try again.'" || fail "no failed-scan sentence"
expect "a failed scan: the sentence, no table, the button again" "$(has "$PAGE [data-lw=scan-table]")|$(q "$PAGE [data-lw=scan]")|$(js "document.querySelector('$PAGE [data-lw=scan]').disabled")" "false|Scan|false"
js "window.lwbR.scanReply = { ok: true, networks: [] }; true" >/dev/null
click "$PAGE [data-lw=scan]"
wait_for "document.querySelector('$SCANST').textContent === 'No 2.4 GHz networks found.'" || fail "no empty-scan sentence"
expect "an empty scan: the sentence, no table, Scan again" "$(has "$PAGE [data-lw=scan-table]")|$(q "$PAGE [data-lw=scan]")" "false|Scan again"
js "window.lwbR.scanReply = { ok: true, networks: [lwbS('Cafe-Guest', 'Good', 'open'), lwbS('Office-2G', 'Fair', 'psk-sae'), lwbS('Campus-Secure', 'Fair', 'enterprise'), lwbS('Old-Router', 'Weak', 'wep'), lwbS('Garage-AP', 'Weak', 'sae'), lwbS('Odd-One', 'Fair', 'unsupported')] }; window.lwbR.scanReply.networks[1].saved = true; true" >/dev/null
click "$PAGE [data-lw=scan]"
wait_for "document.querySelector('$PAGE [data-lw=scan-table]') !== null" || fail "no scan table"
scanrows() { js "[].map.call(document.querySelectorAll('$PAGE [data-lw=scanrow]'), function(r) { return [r.querySelector('[data-lw=name]').textContent, r.children[1].textContent.replace(/\\s+/g, ' ').trim(), r.children[2].textContent, r.children[3].textContent.trim()].join('/'); }).join('|')"; }
expect "the networks in the router's order with the dBm (R118c), security and the action" "$(scanrows)" "Cafe-Guest/-55 dBm/Open/Add|Office-2G/-72 dBm/WPA2/WPA3/Saved|Campus-Secure/-72 dBm/Enterprise/|Old-Router/-85 dBm/WEP/|Garage-AP/-85 dBm/WPA3/Add|Odd-One/-72 dBm/Not supported/"
expect "the notes sit under the names: open warning, enterprise, old security, weak, other" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=scanrow]'), function(r) { return [].map.call(r.querySelectorAll('.lwb-open, .lwb-note'), function(n) { return n.textContent; }).join(' + '); }).join('|')")" "Open network: anyone nearby can read and change what is sent unencrypted.||This network asks each person for their own login (Enterprise). Backup Wi-Fi can use only open networks and networks with one shared password.|This network uses old security (WEP or WPA) that backup Wi-Fi does not support. + Too weak right now: the router skips networks this weak until the signal is stronger.|Too weak right now: the router skips networks this weak until the signal is stronger.|This network uses a kind of security that backup Wi-Fi does not support."
expect "Scan again stands above the table, with its status" "$(js "var b = document.querySelector('$PAGE [data-lw=scan]'), t = document.querySelector('$PAGE [data-lw=scan-table]'); b.textContent + '|' + !!(b.compareDocumentPosition(t) & Node.DOCUMENT_POSITION_FOLLOWING)")" "Scan again|true"

# --- adding from the scan: a password network, then an open one (R118, R118a, R120) ------------------------------------------------------------------------
H_GARAGE=$(hexof Garage-AP)
click "$PAGE [data-k=scanadd-$H_GARAGE]"
expect "the dialog: title, name, password field, no Add yet" "$(dialog)|$(js "document.querySelector('#modal_overlay h4').textContent")|$(mtext)" "true|Add a backup network|Add a backup network Network: Garage-AP Password 8 to 63 characters. Show password Cancel Add network"
expect "the focus is on the password field" "$(js "document.activeElement.getAttribute('data-k')")" m-pw
click '#modal_overlay [data-lw=madd]'
expect "an empty password is refused in the dialog, the field marked, nothing sent" "$(q '#modal_overlay [data-lw=merr]')|$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').classList.contains('cbi-input-invalid')")|$(js 'window.lwbR.log.filter(function(l) { return /^add/.test(l); }).length')" "The password must have 8 to 63 characters.|true|0"
type_in '#modal_overlay [data-lw=m-pw]' "'abc123'"
click '#modal_overlay [data-lw=madd]'
expect "a short password" "$(q '#modal_overlay [data-lw=merr]')" "The password must have 8 to 63 characters."
type_in '#modal_overlay [data-lw=m-pw]' "'hasło-zażółć-9'"
click '#modal_overlay [data-lw=madd]'
expect "a password with non-ASCII letters" "$(q '#modal_overlay [data-lw=merr]')" "The password can use only plain English letters (A-Z, a-z), digits (0-9), spaces and common symbols such as ! @ # $ % (no accented letters, € or emoji)."
expect "the typed password is still in the field after a refusal" "$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').value")" "hasło-zażółć-9"
type_in '#modal_overlay [data-lw=m-pw]' "'Synthetic-Canary!'"
js "document.querySelector('#lwb-mshow').click(); true" >/dev/null
expect "Show password turns the field into text, and keeps what was typed" "$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').type + '|' + document.querySelector('#modal_overlay [data-lw=m-pw]').value")" "text|Synthetic-Canary!"
js 'window.lwbR.failWrites = 1; true' >/dev/null
click '#modal_overlay [data-lw=madd]'
wait_for "document.querySelector('#modal_overlay [data-lw=merr]') && document.querySelector('#modal_overlay [data-lw=merr]').textContent.indexOf('could not be saved') > 0" || fail "no failed-write sentence in the dialog"
expect "a failed write keeps the dialog, the typed password and the list" "$(dialog)|$(js "document.querySelector('#modal_overlay [data-lw=m-pw]').value")|$(rows)" "true|Synthetic-Canary!|Office-2G"
click '#modal_overlay [data-lw=madd]'
wait_for "!document.body.classList.contains('modal-overlay-active')" || fail "the dialog did not close after a good write"
expect "the router got the name, a security type of the scan and the password, both as hex" "$(js "window.lwbR.log.filter(function(l) { return /^add/.test(l); }).pop() === 'add ' + lwbHex('Garage-AP') + ' sae ' + lwbHex('Synthetic-Canary!')")" true
expect "the list shows it, with Password saved, and Saved is beside Scan" "$(rows)|$(js "document.querySelector('$PAGE [data-lw=row]:last-child .lwb-pwc').textContent")|$(js "document.querySelector('$SCANST').textContent")" "Office-2G|Garage-AP|Password saved|Saved"
expect "the page holds no password: not in its markup, not in a field, not in a note" "$(js "document.documentElement.outerHTML.indexOf('Synthetic-Canary') < 0 && [].every.call(document.querySelectorAll('input'), function(i) { return i.value.indexOf('Synthetic') < 0; }) && window.lwNotes.join().indexOf('Synthetic') < 0")" true
expect "the row of the scan turned into Saved" "$(scanrows | tr '|' '\n' | grep '^Garage-AP')" "Garage-AP/-85 dBm/WPA3/Saved"
H_CAFE=$(hexof Cafe-Guest)
click "$PAGE [data-k=scanadd-$H_CAFE]"
expect "an open network: the warning and no password field" "$(mtext)|$(has '#modal_overlay [data-lw=m-pw]')" "Add a backup network Network: Cafe-Guest Open network: anyone nearby can read and change what is sent unencrypted. Cancel Add network|false"
expect "the focus is on Cancel" "$(js "document.activeElement.getAttribute('data-k')")" mcancel
click '#modal_overlay [data-lw=madd]'
wait_for "!document.body.classList.contains('modal-overlay-active')" || fail "the dialog did not close"
expect "an open network is sent with the security open and an empty password" "$(js "window.lwbR.log.filter(function(l) { return /^add/.test(l); }).pop() === 'add ' + lwbHex('Cafe-Guest') + ' open '")" true
expect "the list holds it as No password" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=row] .lwb-pwc'), function(c) { return c.textContent; }).join('|')")" "Password saved|Password saved|No password"

# --- adding by name (R118, R118a): every refusal, in the order of the spec -----------------------------------------------------------------------------------
mount "{ list: [lwbN('Office-2G', 'psk')] }"
FERR="$PAGE [data-lw=ferr]"
add_by() { # NAME-JS PW-JS
    type_in "$PAGE [data-lw=f-name]" "$1"
    type_in "$PAGE [data-lw=f-pw]" "$2"
    click "$PAGE [data-lw=add]"
}
add_by "''" "''"
expect "an empty name" "$(q "$FERR")|$(js "document.querySelector('$PAGE [data-lw=f-name]').classList.contains('cbi-input-invalid')")|$(js "document.activeElement.getAttribute('data-k')")" "Enter the network's name.|true|f-name"
add_by "'Kawiarnia-Ogród-Śródmieście-Gość'" "'correct-horse-9'"
expect "a name over 32 bytes (letters with accents count as 2)" "$(q "$FERR")" "This name is too long. Use at most 32 standard letters or digits (accented letters and emoji take more space)."
add_by "'ĄĄĄĄĄĄĄĄĄĄĄĄĄĄĄĄ'" "'correct-horse-9'"
expect "16 letters of 2 bytes are 32 bytes and pass; the page asked the router" "$(js "window.lwbR.log.filter(function(l) { return /^add/.test(l); }).length")|$(q "$FERR")" "1|"
mount "{ list: [lwbN('Office-2G', 'psk')] }"
add_by "'Office-2G'" "'correct-horse-9'"
expect "a repeated name" "$(q "$FERR")" "This network is already in the list."
add_by "'office-2g'" "'correct-horse-9'"
expect "a name that differs in case is another name (SSIDs are case-sensitive)" "$(q "$FERR")|$(js 'window.lwbR.log.length')" "|1"
mount "{ list: [lwbN('Office-2G', 'psk')] }"
add_by "'Spare-Net'" "'abc123'"
expect "a short password marks the password field" "$(q "$FERR")|$(js "document.querySelector('$PAGE [data-lw=f-pw]').classList.contains('cbi-input-invalid') + '|' + document.querySelector('$PAGE [data-lw=f-name]').classList.contains('cbi-input-invalid') + '|' + document.querySelector('$PAGE [data-lw=f-pw]').getAttribute('aria-describedby')")" "The password must have 8 to 63 characters.|true|false|lwb-ferr"
add_by "'Spare-Net'" "'$(printf 'x%.0s' $(seq 64))'"
expect "a password of 64" "$(q "$FERR")" "The password must have 8 to 63 characters."
add_by "'Spare-Net'" "'hasło-zażółć-9'"
expect "a non-ASCII password" "$(q "$FERR" | cut -c1-39)" "The password can use only plain English"
expect "nothing was saved by any refusal" "$(js 'window.lwbR.log.length')|$(rows)" "0|Office-2G"
# a typed network with a password: added at once, as WPA2 or WPA3 (a typed name gives no security, R118a)
add_by "'Spare-Net'" "'Synthetic-Canary!'"
wait_for "document.querySelector('$PAGE [data-lw=saved-add]').textContent === 'Saved'" || fail "no Saved beside Add network"
expect "the router got the typed name as mixed WPA2/WPA3 with the password as hex" "$(js "window.lwbR.log[0] === 'add ' + lwbHex('Spare-Net') + ' psk-sae ' + lwbHex('Synthetic-Canary!')")" true
expect "the fields are empty and the focus is on the name; the list has it" "$(js "document.querySelector('$PAGE [data-lw=f-name]').value + '|' + document.querySelector('$PAGE [data-lw=f-pw]').value + '|' + document.activeElement.getAttribute('data-k')")|$(rows)" "||f-name|Office-2G|Spare-Net"
expect "the page holds no password" "$(js "document.documentElement.outerHTML.indexOf('Synthetic-Canary') < 0")" true
# a typed open network: asked first (D411)
add_by "'Open-Net'" "''"
expect "the dialog asks whether to add without a password, and warns" "$(dialog)|$(mtext)" "true|Add without a password? You left the password empty. Network: Open-Net Open network: anyone nearby can read and change what is sent unencrypted. Cancel Add network"
expect "Cancel has the focus and nothing was sent" "$(js "document.activeElement.getAttribute('data-k')")|$(js 'window.lwbR.log.length')" "mcancel|1"
click '#modal_overlay [data-lw=mcancel]'
expect "Cancel keeps what was typed and returns the focus to Add network" "$(js "document.querySelector('$PAGE [data-lw=f-name]').value + '|' + document.activeElement.getAttribute('data-k')")" "Open-Net|add"
click "$PAGE [data-lw=add]"
click '#modal_overlay [data-lw=madd]'
wait_for "!document.body.classList.contains('modal-overlay-active')" || fail "the dialog did not close"
expect "an open network typed by name is sent as open, with no password" "$(js "window.lwbR.log[1] === 'add ' + lwbHex('Open-Net') + ' open '")" true
# R118a: a sixth entry
mount "{ list: [lwbN('A1', 'psk'), lwbN('A2', 'psk'), lwbN('A3', 'psk'), lwbN('A4', 'psk'), lwbN('A5', 'psk')], scanReply: { ok: true, networks: [lwbS('Garage-AP', 'Good', 'psk'), lwbS('A1', 'Good', 'psk')] } }"
add_by "'Sixth'" "'correct-horse-9'"
expect "a sixth network: the sentence of the full list, no field marked invalid" "$(q "$FERR")|$(js "document.querySelectorAll('$PAGE .cbi-input-invalid').length")|$(js 'window.lwbR.log.length')" "The list is full: up to 5 networks. Remove one before you add another.|0|0"
click "$PAGE [data-lw=scan]"
wait_for "document.querySelector('$PAGE [data-lw=scan-table]') !== null" || fail "no scan table"
expect "with 5 saved the scan offers no Add and says why" "$(has "$PAGE [data-lw=scanadd]")|$(q "$PAGE [data-lw=full]")" "false|The list is full: up to 5 networks. Remove one before you add another."

# --- the signal of a scan row: LuCI's icon and the dBm beside it (R118c, D424) --------------------------------------------------------------------------
# the quality is dBm + 110 held between 0 and 70; as Network > Wireless computes it, the percent is floor(100 / 70 * quality) and the icon
# changes at 25, 50 and 75 %: quality 18, 35 and 53 are the first of their step
EDGES='-120:000-000 -110:000-000 -109:000-025 -93:000-025 -92:025-050 -76:025-050 -75:050-075 -58:050-075 -57:075-100 -40:075-100 -30:075-100'
NETS=''
for e in $EDGES; do NETS="$NETS, lwbS('S${e%%:*}', ${e%%:*}, 'psk')"; done
mount "{ list: [lwbN('Office-2G', 'psk')], scanReply: { ok: true, networks: [${NETS#, }] } }"
click "$PAGE [data-lw=scan]"
wait_for "document.querySelector('$PAGE [data-lw=scan-table]') !== null" || fail "no scan table"
for e in $EDGES; do
    dbm=${e%%:*}
    want=${e##*:}
    expect "$dbm dBm: the icon of the step ($want) and the text" "$(js "var r = document.querySelector('$PAGE [data-lw=scanrow][data-ssid=\"' + lwbHex('S$dbm') + '\"] [data-lw=badge]'); [r.querySelector('img').getAttribute('src') === L.resource('icons/signal-$want.svg'), r.textContent.replace(/\\s+/g, ' ').trim()].join('|')")" "true|$dbm dBm"
done
expect "the markup is LuCI's: a div.ifacebadge with the image, then the value; the image has no alt text and the badge a title" "$(js "var b = document.querySelector('$PAGE [data-lw=badge]'); [b.tagName, b.classList.contains('ifacebadge'), b.children[0].tagName, b.children[1].tagName, b.children[0].getAttribute('alt'), b.getAttribute('title')].join()")" "DIV,true,IMG,SPAN,,Signal -120 dBm"
expect "the dBm is written with a no-break space, as LuCI writes it" "$(js "document.querySelector('$PAGE [data-lw=badge] span').textContent.indexOf('-120\\u00a0dBm') > 0")" true
expect "the words Good, Fair and Weak are gone from the page" "$(js "/\\b(Good|Fair|Weak)\\b/.test(document.querySelector('$PAGE [data-lw=scansec]').textContent)")" false
expect "the column still has its header, and the dBm text is not a lone string child (R89a)" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=scan-table] th'), function(h) { return h.textContent; }).join()")" "Network,Signal,Security,"
# R118c: the note stands under every network weaker than -80 dBm, and not under -80 itself
js "window.lwbR.scanReply = { ok: true, networks: [lwbS('Edge-80', -80, 'psk'), lwbS('Edge-81', -81, 'psk'), lwbS('Strong', -50, 'open')] }; true" >/dev/null
click "$PAGE [data-lw=scan]"
wait_for "document.querySelector('$PAGE [data-lw=scan-table] [data-lw=scanrow] [data-lw=name]').textContent === 'Edge-80'" || fail "no second scan"
expect "Too weak right now: under -81 and weaker only; Add stays (R118a)" "$(js "[].map.call(document.querySelectorAll('$PAGE [data-lw=scanrow]'), function(r) { var w = [].filter.call(r.querySelectorAll('.lwb-open'), function(n) { return n.textContent.indexOf('Too weak right now:') === 0; }); return r.querySelector('[data-lw=name]').textContent + ':' + w.length + ':' + (r.querySelector('[data-lw=scanadd]') !== null); }).join('|')")" "Edge-80:0:true|Edge-81:1:true|Strong:0:true"
expect "its words" "$(js "document.querySelectorAll('$PAGE [data-lw=scanrow]')[1].querySelector('.lwb-open').textContent")" "Too weak right now: the router skips networks this weak until the signal is stronger."
# a scan row that carries no dBm is no network the page can show
js "window.lwbR.scanReply = { ok: true, networks: [{ ssid_hex: lwbHex('No-Dbm'), name: 'No-Dbm', signal: 'Good', security: 'psk', saved: false }, lwbS('Fine', -60, 'psk')] }; true" >/dev/null
click "$PAGE [data-lw=scan]"
wait_for "document.querySelector('$PAGE [data-lw=scan-table] [data-lw=scanrow] [data-lw=name]').textContent === 'Fine'" || fail "no third scan"
expect "a row without a dBm is left out" "$(js "document.querySelectorAll('$PAGE [data-lw=scanrow]').length")" 1

echo ok

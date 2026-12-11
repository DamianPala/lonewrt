#!/usr/bin/env bash
# The Overview widget Internet (SPEC R110, R110a, R89a, R109a) in a headless browser, with the real luci.js and
# cbi.js and a stand-in for the answers of its program: each of the seven rows shows the words of R110 with the
# class of its colour; the link of row 3 leads to the WWAN settings only for an answer of SIM PIN; `Since` is
# the first offline time, with ~ while the clock was not set and left out when there is none; a hostile value
# stays text or is ignored; and the widget never disappears: a read that fails or does not parse shows row 1,
# and the next good one the right row (the scenario of R110a). LW_LUCI_INT_DIR points at another copy of the
# files, to see the test fail on it.
LWT_NAME=int-widget
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"

open_page
V='[data-lw=verdict]'
D='[data-lw=descr]'
cls() { js "document.querySelector('$V').className"; }

# --- the seven rows (R110) ---------------------------------------------------------------------------------------
mount_widget 'lwiBase(1, { ok: false, failed: true })'
expect "row 1: the verdict" "$(q "$V")" "Internet status unavailable"
expect "row 1: the sentence" "$(q "$D")" "The router's status cannot be read right now."
expect "row 1: muted" "$(cls)" "lwi-verdict lwi-muted"
mount_widget 'lwiBase(2)'
expect "row 2: the verdict" "$(q "$V")" "Checking the connection after startup"
expect "row 2: the sentence" "$(q "$D")" "This can take up to 10 minutes."
expect "row 2: muted" "$(cls)" "lwi-verdict lwi-muted"
mount_widget 'lwiBase(3, { sim_pin: true })'
expect "row 3 with SIM PIN: the verdict" "$(q "$V")" "Internet does not work"
expect "row 3 with SIM PIN: the sentence" "$(q "$D")" "SIM PIN required. Open WWAN settings to enter it."
expect "row 3 with SIM PIN: the link" "$(js 'var a = document.querySelector("[data-lw=wwan]"); a.textContent + "|" + a.getAttribute("href")')" "Open WWAN settings|/cgi-bin/luci/admin/network/network"
expect "row 3: red" "$(cls)" "lwi-verdict lwi-bad"
mount_widget 'lwiBase(3)'
expect "row 3 without it: the sentence" "$(q "$D")" "The SIM card is not ready. Check the card."
expect "row 3 without it: no link" "$(has '[data-lw=wwan]')" false
mount_widget 'lwiBase(4)'
expect "row 4: the verdict" "$(q "$V")" "Internet works, but slow (2G backup)"
expect "row 4: the sentence" "$(q "$D")" "The router switches back to 4G by itself when it can."
expect "row 4: amber" "$(cls)" "lwi-verdict lwi-warn"
mount_widget "lwiBase(4, { radio: 'lte' })"
expect "row 4: LTE" "$(q "$V")" "Internet works (4G in 2G backup mode)"
expect "row 4: LTE detail" "$(q "$D")" "The router returns to its normal 4G mode by itself."
mount_widget "lwiBase(4, { radio: '3g' })"
expect "row 4: 3G" "$(q "$V")" "Internet works, but slower (3G backup)"
expect "row 4: 3G detail" "$(q "$D")" "The router switches back to 4G by itself when it can."
for radio in 2g unknown; do
    mount_widget "lwiBase(4, { radio: '$radio' })"
    expect "row 4: $radio" "$(q "$V")" "Internet works, but slow (2G backup)"
done
mount_widget "lwiBase(5, { since: lwiSince('2027-01-15 07:43') })"
expect "row 5: the verdict" "$(q "$V")" "Internet does not work"
expect "row 5: the sentence" "$(q "$D")" "Since 07:43. The router could not reconnect by itself. If you are near it, unplug it for 10 seconds, then plug it back in."
expect "row 5: red" "$(cls)" "lwi-verdict lwi-bad"
mount_widget "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })"
expect "row 6: the sentence" "$(q "$D")" "Since 07:43. The router is trying to reconnect. Nothing to do yet."
mount_widget "lwiBase(6, { since: lwiSince('2027-01-15 07:43', true) })"
expect "row 6 with an approximate start: ~" "$(q "$D")" "Since ~07:43. The router is trying to reconnect. Nothing to do yet."
mount_widget 'lwiBase(6)'
expect "row 6 without a start: no Since, no guess" "$(q "$D")" "The router is trying to reconnect. Nothing to do yet."
mount_widget 'lwiBase(7)'
expect "row 7: the verdict" "$(q "$V")" "Internet works"
expect "row 7: no sentence" "$(js 'document.querySelectorAll("[data-lw=state] [data-lw=descr]").length')" 0
expect "row 7: green" "$(cls)" "lwi-verdict lwi-ok"
expect "every verdict marks its row" "$(js 'document.querySelector("[data-lw=verdict]").getAttribute("data-row")')" 7

# --- the data-off row (R110, R110a, R148, R148f) ---------------------------------------------------------------------------------------
OFFV="Mobile data is off"
OFFD="It was turned off by SMS. Send data on from an admin number to turn it back on."
NONE="{ at: 0, local: '', approx: false }"
bkon() { echo "backup: { active: true, manual: $2, connected: true, ssid_hex: lwbHex($1), since: lwiSince('2027-01-15 07:50'), down: $NONE }"; }
mount_widget "lwiBase(7, { data_off: true })"
expect "R110: the data-off row" "$(q "$V")|$(q "$D")" "$OFFV|$OFFD"
expect "R110: muted, as rows 1 and 2" "$(cls)" "lwi-verdict lwi-muted"
expect "R110: it marks its row" "$(js 'document.querySelector("[data-lw=verdict]").getAttribute("data-row")')" data-off
expect "R110: the link to the details stays" "$(has '[data-lw=details]')" true
# R110a: it needs no status of the repair: none in this boot (row 2) and one older than 15 min (row 1) show it too
mount_widget "lwiBase(2, { data_off: true })"
expect "R110a: no status in this boot" "$(q "$V")" "$OFFV"
mount_widget "lwiBase(1, { data_off: true })"
expect "R110a: a status older than 15 min (row 1 of the program, data off)" "$(q "$V")|$(q "$D")" "$OFFV|$OFFD"
# the order: row 1 (a file that cannot be read, no data_off), R128c, R128, the data-off row, R110d, rows 2 to 7
mount_widget "lwiBase(1, { ok: false, failed: true })"
expect "row 1 of a failed read has no data-off row" "$(q "$V")" "Internet status unavailable"
mount_widget "lwiBase(1, { data_off: false })"
expect "row 1 of an unreadable file stands where the program says data_off false" "$(q "$V")" "Internet status unavailable"
for r in 3 4 5 6; do
    mount_widget "lwiBase($r, { data_off: true, since: lwiSince('2027-01-15 07:43') })"
    expect "the data-off row stands above row $r" "$(q "$V")" "$OFFV"
done
mount_widget "lwiBase(7, { data_off: true, lost: { active: true, newer: true, since: lwiSince('2027-01-15 07:58') } })"
expect "the data-off row stands above R110d" "$(q "$V")" "$OFFV"
mount_widget "lwiBase(7, { data_off: true, $(bkon "'Hotspot-Phone'" false) })"
expect "R128 stands above the data-off row, with 4G off by SMS in place of 4G down since (R148f)" "$(q "$V")|$(q "$D")|$(cls)" "Internet works (backup Wi-Fi)|Through Hotspot-Phone. 4G off by SMS. Send data on from an admin number to turn it back on.|lwi-verdict lwi-warn"
mount_widget "lwiBase(6, { data_off: true, since: lwiSince('2027-01-15 07:43'), $(bkon "'Hotspot-Phone'" false) })"
expect "R128 with data off over row 6: no 4G down since time" "$(q "$D")" "Through Hotspot-Phone. 4G off by SMS. Send data on from an admin number to turn it back on."
mount_widget "lwiBase(7, { data_off: true, $(bkon "'Hotspot-Phone'" true) })"
expect "R131i, R148f: a network in manual use says 4G off by SMS, not 4G works too" "$(q "$D")" "Through Hotspot-Phone. Chosen in LuCI. 4G off by SMS."
mount_widget "lwiBase(7, { data_off: true, $(bkon "'Hotspot-Phone'" false | sed 's/connected: true/connected: false/') })"
expect "R128c stands above the data-off row" "$(q "$V")" "Backup Wi-Fi connection lost"
mount_widget "lwiBase(7, { data_off: false, $(bkon "'Hotspot-Phone'" false) })"
expect "data on: the old words of R128 stay" "$(q "$D")" "Through Hotspot-Phone. The router returns to 4G by itself."
for bad in "'yes'" 1 '"true"' null; do
    mount_widget "lwiBase(7, { data_off: $bad })"
    expect "a data_off of $bad is not data off" "$(q "$V")" "Internet works"
done
mount_widget "lwiBase(7, { ok: false, failed: true, data_off: true })"
expect "a failed read says nothing of data off" "$(q "$V")" "Internet status unavailable"
widget_tick "lwiBase(7, { data_off: true })"
expect "the next read shows the data-off row" "$(q "$V")" "$OFFV"
widget_tick "lwiBase(7)"
expect "and the read after data on takes it away" "$(q "$V")" "Internet works"

# --- the link to the page, in every row ------------------------------------------------------------------------------
for r in 1 2 3 4 5 6 7; do
    mount_widget "lwiBase($r)"
    expect "row $r: the link to the details" "$(js 'var a = document.querySelector("[data-lw=details]"); a.textContent + "|" + a.getAttribute("href")')" "View connection details|/cgi-bin/luci/admin/status/internet"
done
expect "the widget has no button and no input" "$(js 'document.querySelectorAll(".lwi button, .lwi input, .lwi select").length')" 0
expect "no inline style" "$(js 'document.querySelectorAll(".lwi [style]").length')" 0
expect "the widget reads only the state, once" "$(js 'window.lwiCalls.join()')" "/usr/libexec/lw-internet-action state json"

# --- the widget never disappears (R110a) -------------------------------------------------------------------------------
# the scenario: a failure of class hang is row 6; the next read fails: row 1; the one after is good: row 6 again
mount_widget "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })"
expect "R110a: row 6" "$(q "$D")" "Since 07:43. The router is trying to reconnect. Nothing to do yet."
widget_tick "'reject'"
expect "R110a: a read that fails: row 1" "$(q "$V")" "Internet status unavailable"
expect "R110a: load() did not reject" "$(js 'window.lwiWidgetLoad')" resolved
expect "R110a: the widget is still there" "$(js 'document.querySelectorAll("[data-lw=widget]").length')" 1
widget_tick "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })"
expect "R110a: readable again: row 6" "$(q "$D")" "Since 07:43. The router is trying to reconnect. Nothing to do yet."
# every kind of bad answer is row 1, never nothing and never a throw
for bad in "'reject'" 'null' '"text"' '[1]' '42' '{}' '{ ok: false, code: "state_error" }' '{ ok: true, code: "state" }' \
    '{ ok: true, code: "state", row: "6" }' '{ ok: true, code: "state", row: 0 }' '{ ok: true, code: "state", row: 8 }' \
    '{ ok: true, code: "state", row: 2.5 }' '{ ok: true, code: "other", row: 7 }' '{ ok: true, row: 7 }' \
    '{ ok: true, code: "state", row: "<img src=x onerror=window.lwiXss=1>" }'; do
    mount_widget "$bad"
    expect "the answer $bad: row 1" "$(q "$V")" "Internet status unavailable"
    expect "the answer $bad: load() resolved and the widget is there" "$(js 'window.lwiWidgetLoad + "|" + document.querySelectorAll("[data-lw=widget]").length')" "resolved|1"
done
js 'window.lwiReply = function() { throw new Error("boom"); }; window.lwiWidgetTick()' >/dev/null
wait_for 'window.lwiWidgetLoad === "threw" || window.lwiDone === true' || fail "a reader that throws stopped the widget"
expect "a read that throws: row 1 and no throw out of load()" "$(js 'window.lwiWidgetLoad + "|" + document.querySelector("[data-lw=verdict]").textContent')" "resolved|Internet status unavailable"

# --- hostile values stay text or are ignored (R89a, R110) ----------------------------------------------------------------
EVIL='<img src=x onerror=window.lwiXss=1>'
mount_widget "lwiBase(6, { since: { at: 1799999000, local: '$EVIL', approx: false } })"
expect "a hostile time is no time: no Since" "$(q "$D")" "The router is trying to reconnect. Nothing to do yet."
mount_widget "lwiBase(3, { sim_pin: '$EVIL' })"
expect "a SIM PIN flag that is not true: no link" "$(has '[data-lw=wwan]')" false
mount_widget "lwiBase(7, { network: '$EVIL', net: '$EVIL', bands: '$EVIL' })"
expect "other hostile fields are not shown by the widget" "$(js 'document.querySelectorAll(".lwi img").length')" 0
sleep 0.5
expect "no script ran" "$(js 'window.lwiXss === undefined && !window.lwiUnhandled')" true
echo ok

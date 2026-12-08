#!/usr/bin/env bash
# The look of Network > Backup Wi-Fi and of its button on Status > Internet against LuCI's own stylesheet (SPEC R109b,
# R118, R131; runbook 5, 7, 12), with the real cascade.css of the rootfs loaded next to the harness's stand-ins:
# buttons as high as LuCI's own (28 px, 14 px of padding) on a wide screen and at least 44 px high and as wide as the
# screen at phone width; one filled button per group; our colours only inside the page's own root, both in the light
# and the dark theme (the text of the outcomes and of the refusals stays readable on the background); nothing wider
# than the screen at 360 px and 320 px, with a 32-byte name of wide letters and a name that cannot break; the
# dialog's buttons are LuCI's too. LW_LUCI_INT_DIR points at another copy of the files, to see the test fail on it.
LWT_NAME=bk-look
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"
# shellcheck source=tests/luci-browser/theme.bash
source "$(dirname "$0")/theme.bash"

[ -f "$RES/view/network/backup-wifi.js" ] || fail "no view/network/backup-wifi.js"
open_page
theme_load
PAGE='[data-lw=page]'
mount() { mount_backup "${2:-lwiBase(7)}" "window.lwbFake($1)"; }
WIDE_NAME='WWWWWWWWWWWWWWWWWWWWWWWWWWWWWWWW'
LONG='MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM'
LIST="{ list: [lwbN('$WIDE_NAME', 'psk', 'Wrong password'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk', 'Worked last time')], scanReply: { ok: true, networks: [lwbS('$LONG', 'Good', 'open'), lwbS('Campus-Secure', 'Fair', 'enterprise'), lwbS('Garage-AP', 'Weak', 'psk')] } }"
WIDE='(function() { var w = window.innerWidth; var out = [].filter.call(document.querySelectorAll(".lwb *, .lwbk *"), function(e) { return e.getBoundingClientRect().right > w + 1; }); return out.length === 0 && document.documentElement.scrollWidth <= w; })()'
BTNS="$PAGE button"

# --- a wide screen: LuCI's own button size, one filled button per group ---------------------------------------------------
ab set viewport 1400 900 >/dev/null
mount "$LIST"
expect_stock_buttons "1400 px: Use backup Wi-Fi now, Up, Down, Remove, Scan and Add network" "$BTNS"
expect "1400 px: the one filled button of the lead is the click's; the filled ones are the primary of each group" "$(js "[].map.call(document.querySelectorAll('$PAGE .important'), function(b) { return b.getAttribute('data-lw'); }).join()")" "usenow,add"
click_scan() { js "document.querySelector('$PAGE [data-lw=scan]').click(); true" >/dev/null; wait_for "document.querySelector('$PAGE [data-lw=scan-table]') !== null" || fail "no scan table"; }
click_scan
expect_stock_buttons "1400 px: the scan's Add buttons" "$PAGE [data-lw=scanadd]"
expect "1400 px: Scan is not filled (it is a step towards Add, and the click is the main action)" "$(js "document.querySelector('$PAGE [data-lw=scan]').classList.contains('important')")" false
expect "1400 px: the table of the list and the scan stand in a stock table" "$(js "!!document.querySelector('$PAGE [data-lw=list]').matches('table.table') && !!document.querySelector('$PAGE [data-lw=scan-table]').matches('table.table')")" true
js "document.querySelector('$PAGE [data-lw=remove]').click(); true" >/dev/null
expect_stock_buttons "1400 px: the buttons of the dialog" '#modal_overlay .modal button'
expect "1400 px: the dialog's buttons are right-aligned in a stock row, Cancel first" "$(js "var r = document.querySelector('#modal_overlay .modal .right'); [r.firstChild.textContent, r.lastChild.textContent, getComputedStyle(r).textAlign].join()")" "Cancel,Remove,right"
js 'ui.hideModal(); true' >/dev/null
js 'document.body.classList.remove("modal-overlay-active"); true' >/dev/null
mount "{ list: [lwbN('Office-2G', 'psk')], click: { state: 'none', result: '', at: 0 } }"
expect_stock_buttons "1400 px: the click's button on the page alone" "[data-lw=usenow]"
mount_page "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })" "window.lwbFake({ list: [lwbN('Office-2G', 'psk')] })"
expect_stock_buttons "1400 px: the click's button on Status > Internet" "[data-lw=usenow]"
expect "1400 px: on Status > Internet it is the one filled button" "$(js "document.querySelectorAll('.lwi .important').length")" 1

# --- colours: only inside our root, readable in both themes -------------------------------------------------------------------
mount "$LIST"
click_scan
expect "every rule of the page's style is under its own root or its dialog (colours cannot leak)" "$(js "[].filter.call(document.querySelectorAll('style'), function(s) { return s.textContent.indexOf('.lwb') >= 0; }).every(function(s) { return s.textContent.split('}').every(function(r) { var sel = r.split('{')[0].trim(); return sel === '' || sel.charAt(0) === '@' || sel.split(',').every(function(x) { return x.indexOf('.lwb') >= 0 || x.indexOf('.lwi') >= 0; }); }); })")" true
contrast() { # SELECTOR: the contrast ratio of the text colour against the first opaque background above it
    js "(function(sel) { var e = document.querySelector(sel); function rgb(c) { var m = c.match(/[\\d.]+/g).map(Number); return { r: m[0], g: m[1], b: m[2], a: m.length > 3 ? m[3] : 1 }; }
 function lum(c) { var f = [c.r, c.g, c.b].map(function(v) { v /= 255; return v <= 0.03928 ? v / 12.92 : Math.pow((v + 0.055) / 1.055, 2.4); }); return 0.2126 * f[0] + 0.7152 * f[1] + 0.0722 * f[2]; }
 var fg = rgb(getComputedStyle(e).color), n = e, bg = null; while (n) { var c = rgb(getComputedStyle(n).backgroundColor); if (c.a > 0.9) { bg = c; break; } n = n.parentElement; } if (!bg) bg = { r: 255, g: 255, b: 255, a: 1 };
 var a = lum(fg), b = lum(bg); return ((Math.max(a, b) + 0.05) / (Math.min(a, b) + 0.05)).toFixed(1); })('$1')"
}
for mode in light dark; do
    dark=false
    [ "$mode" = dark ] && dark=true
    js "document.documentElement.setAttribute('data-darkmode', '$dark'); document.body.style.background = '$([ $dark = true ] && echo '#1b1b1b' || echo '#fff')'; document.body.style.color = '$([ $dark = true ] && echo '#ddd' || echo '#000')'; true" >/dev/null
    for sel in "$PAGE [data-lw=row]:nth-child(2) [data-lw=outcome]" "$PAGE [data-lw=row]:nth-child(3) [data-lw=outcome]" "$PAGE [data-lw=row]:nth-child(3) .lwb-open" "$PAGE [data-lw=scanrow] .lwb-note"; do
        ratio=$(contrast "$sel")
        [ "$(js "$ratio >= 4.5")" = true ] || fail "$mode: the text of $sel has a contrast of $ratio, under 4.5"
    done
done
js "document.documentElement.setAttribute('data-darkmode', 'false'); document.body.style.background = ''; document.body.style.color = ''; true" >/dev/null
# the reasons after a failed click on Status > Internet: cascade.css greys every li, ours must stay readable
mount_page "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })" "window.lwbFake({ list: [lwbN('Office-2G', 'psk')] })"
js "var u = document.querySelector('[data-lw=usenow-out]'); u.appendChild(E('li', {}, [E('span', { 'class': 'lwbk-name' }, ['Office-2G']), ': ', E('span', { 'class': 'lwi-muted' }, ['Not in range'])])); true" >/dev/null
for mode in light dark; do
    dark=false
    [ "$mode" = dark ] && dark=true
    js "document.documentElement.setAttribute('data-darkmode', '$dark'); document.body.style.background = '$([ $dark = true ] && echo '#1b1b1b' || echo '#fff')'; true" >/dev/null
    for sel in '[data-lw=usenow-out] li' '[data-lw=usenow-out] li .lwbk-name'; do
        ratio=$(contrast "$sel")
        [ "$(js "$ratio >= 4.5")" = true ] || fail "$mode: the text of $sel has a contrast of $ratio, under 4.5"
    done
done
js "document.documentElement.setAttribute('data-darkmode', 'false'); document.body.style.background = ''; true" >/dev/null

# --- phone width: nothing wider than the screen, buttons of 44 px, the click's as wide as the screen -------------------------------
for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    mount "$LIST"
    click_scan
    expect "$width px: the window is that wide" "$(js 'window.innerWidth')" "$width"
    expect "$width px: the page fits, with a name of 32 wide letters" "$(js "$WIDE")" true
    expect_touch_buttons "$width px: the buttons of the page are 44 pixels high" "$BTNS"
    expect "$width px: the click's button is as wide as its section" "$(js "var b = document.querySelector('$PAGE [data-lw=usenow]'), p = b.closest('.lwb-lead').getBoundingClientRect(); Math.abs(b.getBoundingClientRect().width - (p.width - parseFloat(getComputedStyle(b.closest('.lwb-lead')).paddingLeft) * 2)) <= 4 || b.getBoundingClientRect().width >= p.width - 40")" true
    expect "$width px: every cell of the list and the scan has the inset of a stock cell and no border of its own" "$(js "var cs = document.querySelectorAll('$PAGE .table .td'); cs.length > 0 && [].every.call(cs, function(td) { var c = getComputedStyle(td); return parseFloat(c.paddingLeft) >= 10 && parseFloat(c.paddingRight) >= 0 && c.borderTopWidth === '0px'; })")" true
    expect "$width px: the cells that hold text keep 10 px on both sides" "$(js "[].every.call(document.querySelectorAll('$PAGE .table .td.lwb-nm, $PAGE .table .td.lwb-pwc'), function(td) { var c = getComputedStyle(td); return parseFloat(c.paddingLeft) >= 10 && parseFloat(c.paddingRight) >= 10; })")" true
    expect "$width px: every row has its own rule above it" "$(js "[].every.call(document.querySelectorAll('$PAGE .table .tr:not(.table-titles)'), function(r) { return getComputedStyle(r).borderTopWidth === '1px'; })")" true
    js "document.querySelector('$PAGE [data-lw=remove]').click(); true" >/dev/null
    expect_touch_buttons "$width px: the buttons of the dialog are 44 pixels high" '#modal_overlay .modal button'
    expect "$width px: the dialog fits" "$(js 'var m = document.querySelector("#modal_overlay .modal").getBoundingClientRect(); m.left >= 0 && m.right <= window.innerWidth')" true
    js 'ui.hideModal(); document.body.classList.remove("modal-overlay-active"); true' >/dev/null
    mount "{ list: [lwbN('$WIDE_NAME', 'psk', 'In use')] }" "$(printf 'lwiBase(6, { backup: { active: true, ssid_hex: lwbHex("%s"), since: lwiSince("2027-01-15 07:50"), down: lwiSince("2027-01-15 06:50") } })' "$WIDE_NAME")"
    expect "$width px: the verdict with a long name fits" "$(js "$WIDE")" true
    mount_page "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })" "window.lwbFake({ list: [lwbN('Office-2G', 'psk')] })"
    expect_touch_buttons "$width px: the click's button on Status > Internet is 44 pixels high" "[data-lw=usenow]"
    expect "$width px: Status > Internet fits" "$(js "$WIDE")" true
    mount_page "lwiBase(6, { since: lwiSince('2027-01-15 07:50'), backup: { active: true, ssid_hex: lwbHex('$WIDE_NAME'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })" "window.lwbFake({ list: [lwbN('$WIDE_NAME', 'psk', 'In use')] })"
    expect "$width px: Status > Internet with a long name in use fits" "$(js "$WIDE")" true
done

# --- the states of 0.12.1: Back to 4G, the note, Test, the badge and the two questions (R118c, R131e to R131j) -------------------------
MAN() { echo "lwiBase($1, { lte_online: $2, backup: { active: true, manual: true, ssid_hex: lwbHex('$WIDE_NAME'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })"; }
MLIST="{ list: [lwbN('$WIDE_NAME', 'psk', 'In use'), lwbN('Cafe-Guest', 'open')], manual: true }"
ab set viewport 1400 900 >/dev/null
mount "$MLIST" "$(MAN 7 true)"
expect_stock_buttons "1400 px: Back to 4G, Remove (no Test while a network is in use)" "$PAGE button"
expect "1400 px: Back to 4G is the one filled button of the lead" "$(js "[].map.call(document.querySelectorAll('$PAGE .important'), function(b) { return b.getAttribute('data-lw'); }).join()")" "back4g,add"
mount "$MLIST" "$(MAN 6 false)"
expect "1400 px: Back to 4G is disabled and its note stands in the same row, after the button" "$(js "var b = document.querySelector('$PAGE [data-lw=back4g]'), n = document.querySelector('$PAGE [data-lw=back4g-note]'); b.disabled + '|' + (b.parentNode === n.parentNode) + '|' + !!(b.compareDocumentPosition(n) & Node.DOCUMENT_POSITION_FOLLOWING)")" "true|true|true"
mount "$LIST" "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })"
expect "1400 px: with 4G down the note of Test stands above the list, outside the table" "$(js "var n = document.querySelector('$PAGE [data-lw=testnote]'); !!n && !n.closest('table')")" true
mount "$LIST"
click_scan
expect "1400 px: the badge is LuCI's: its image is the theme's 32 px and the dBm sits beside it on one line" "$(js "var b = document.querySelector('$PAGE [data-lw=scanrow] [data-lw=badge]'), i = b.querySelector('img'), r = i.getBoundingClientRect(), t = b.querySelector('span').getBoundingClientRect(); [Math.round(r.width), Math.round(r.height), Math.abs((r.top + r.height / 2) - (t.top + t.height / 2)) < 10].join()")" "32,32,true"
js "document.querySelector('$PAGE [data-lw=test]').click(); true" >/dev/null
expect_stock_buttons "1400 px: the buttons of the question of Test" '#modal_overlay .modal button'
expect "1400 px: in it, Test is the one filled button and Cancel is first" "$(js "var r = document.querySelector('#modal_overlay .modal .right'); [r.firstChild.textContent, r.lastChild.textContent, r.querySelectorAll('.important').length].join()")" "Cancel,Test,1"
js 'ui.hideModal(); document.body.classList.remove("modal-overlay-active"); true' >/dev/null
mount "$LIST" 
js "window.lwbR.nowReply = { ok: false, error: 'lte' }; document.querySelector('$PAGE [data-lw=usenow]').click(); true" >/dev/null
wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question of R131e"
expect_stock_buttons "1400 px: the buttons of the question of R131e" '#modal_overlay .modal button'
expect "1400 px: Use backup Wi-Fi is the one filled button of it" "$(js "var r = document.querySelector('#modal_overlay .modal .right'); [r.firstChild.textContent, r.lastChild.textContent, r.querySelectorAll('.important').length].join()")" "Cancel,Use backup Wi-Fi,1"
js 'ui.hideModal(); document.body.classList.remove("modal-overlay-active"); true' >/dev/null
for mode in light dark; do
    dark=false
    [ "$mode" = dark ] && dark=true
    js "document.documentElement.setAttribute('data-darkmode', '$dark'); document.body.style.background = '$([ $dark = true ] && echo '#1b1b1b' || echo '#fff')'; document.body.style.color = '$([ $dark = true ] && echo '#ddd' || echo '#000')'; true" >/dev/null
    mount "$MLIST" "$(MAN 6 false)"
    js "document.querySelector('$PAGE [data-lw=usenow-status]').textContent = 'Leaving backup Wi-Fi…'; true" >/dev/null
    for sel in "$PAGE [data-lw=back4g-note]" "$PAGE [data-lw=usenow-status]" "$PAGE [data-lw=usenow-hint]" "$PAGE [data-lw=outcome]"; do
        ratio=$(contrast "$sel")
        [ "$(js "$ratio >= 4.5")" = true ] || fail "$mode: the text of $sel has a contrast of $ratio, under 4.5"
    done
    mount "$LIST"
    js "document.querySelector('$PAGE [data-lw=teststatus]').textContent = 'Testing Cafe-Guest. This takes up to 1 minute. This page updates by itself.'; true" >/dev/null
    for sel in "$PAGE [data-lw=teststatus]" "$PAGE [data-lw=row]:nth-child(2) [data-lw=outcome]"; do
        ratio=$(contrast "$sel")
        [ "$(js "$ratio >= 4.5")" = true ] || fail "$mode: the text of $sel has a contrast of $ratio, under 4.5"
    done
    click_scan
    ratio=$(contrast "$PAGE [data-lw=scanrow] [data-lw=badge] span")
    [ "$(js "$ratio >= 4.5")" = true ] || fail "$mode: the dBm of the badge has a contrast of $ratio, under 4.5"
done
js "document.documentElement.setAttribute('data-darkmode', 'false'); document.body.style.background = ''; document.body.style.color = ''; true" >/dev/null
for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    mount "$MLIST" "$(MAN 7 true)"
    expect "$width px: Back to 4G in manual use fits" "$(js "$WIDE")" true
    expect_touch_buttons "$width px: Back to 4G and the other buttons are 44 pixels high" "$PAGE button"
    expect "$width px: Back to 4G is as wide as its section" "$(js "var b = document.querySelector('$PAGE [data-lw=back4g]'), p = b.closest('.lwb-lead').getBoundingClientRect(); b.getBoundingClientRect().width >= p.width - 40")" true
    mount "$MLIST" "$(MAN 6 false)"
    expect "$width px: the note of the disabled button fits" "$(js "$WIDE")" true
    mount "$LIST"
    click_scan
    expect "$width px: the list with Test buttons and the scan with badges fit" "$(js "$WIDE")" true
    expect_touch_buttons "$width px: Up, Down, Test, Remove, Scan, Add are 44 pixels high" "$PAGE button"
    expect "$width px: the badge keeps its dBm beside the icon" "$(js "var b = document.querySelector('$PAGE [data-lw=scanrow] [data-lw=badge]'), i = b.querySelector('img').getBoundingClientRect(), t = b.querySelector('span').getBoundingClientRect(); Math.abs((i.top + i.height / 2) - (t.top + t.height / 2)) < 10")" true
    js "document.querySelector('$PAGE [data-lw=test]').click(); true" >/dev/null
    expect_touch_buttons "$width px: the buttons of the question of Test are 44 pixels high" '#modal_overlay .modal button'
    expect "$width px: the question of Test fits" "$(js 'var m = document.querySelector("#modal_overlay .modal").getBoundingClientRect(); m.left >= 0 && m.right <= window.innerWidth')" true
    js 'ui.hideModal(); document.body.classList.remove("modal-overlay-active"); true' >/dev/null
    mount "$LIST"
    js "window.lwbR.nowReply = { ok: false, error: 'lte' }; document.querySelector('$PAGE [data-lw=usenow]').click(); true" >/dev/null
    wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no question of R131e at $width px"
    expect_touch_buttons "$width px: the buttons of the question of R131e are 44 pixels high" '#modal_overlay .modal button'
    expect "$width px: the question of R131e fits" "$(js 'var m = document.querySelector("#modal_overlay .modal").getBoundingClientRect(); m.left >= 0 && m.right <= window.innerWidth')" true
    js 'ui.hideModal(); document.body.classList.remove("modal-overlay-active"); true' >/dev/null
    mount_page "$(MAN 7 true)" "window.lwbFake($MLIST)"
    expect "$width px: Status > Internet in manual use fits" "$(js "$WIDE")" true
    expect_touch_buttons "$width px: Back to 4G on Status > Internet is 44 pixels high" "[data-lw=back4g]"
done
echo ok

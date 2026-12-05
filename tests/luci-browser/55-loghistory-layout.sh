#!/usr/bin/env bash
# The view of the tab Log History at phone width and in LuCI's dark mode (SPEC R109b, R87, R87h; D324): at 360 and 320 pixels
# nothing is wider than the screen, the rows of the table stack, the buttons are at least 44 pixels high and fit; the colours
# of the status line come from classes, never from a style attribute, so the theme's `data-darkmode` swaps them. The page is
# shown with the longest values it gets: a 63-character host name in the page, a long time text and every status line.
# LW_LUCI_LH_VIEW points at another copy of the view, to see the test fail on it.
LWT_NAME=lh-layout
# shellcheck source=tests/luci-browser/loghistory.bash
source "$(dirname "$0")/loghistory.bash"

open_lh
WIDE='(function() { var w = window.innerWidth; var out = [].filter.call(document.querySelectorAll(".lwh *"), function(e) { return e.getBoundingClientRect().right > w + 1; }); return out.length === 0 && document.documentElement.scrollWidth <= w; })()'
BTNS='[].every.call(document.querySelectorAll(".lwh .lwh-btns .btn"), function(b) { var r = b.getBoundingClientRect(); return r.height >= 44 && r.left >= 0 && r.right <= window.innerWidth; })'
STACK='[].every.call(document.querySelectorAll(".lwh .table .tr"), function(r) { return getComputedStyle(r).display === "block" && getComputedStyle(r.children[1]).display === "block" && r.children[1].getBoundingClientRect().top >= r.children[0].getBoundingClientRect().bottom - 1; })'
LONG=$(printf 'a%.0s' $(seq 80))

for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    mountlh "lhInfo({ logs: { pieces: 3, bytes: 2726297, damaged: 4, oldest: '$LONG' }, sms: { files: 3, last: '$LONG' } })" "window.lwtReplies.logs = function() { return Promise.resolve(new Blob([])); }"
    expect "$width px: the window is that wide" "$(js 'window.innerWidth')" "$width"
    expect "$width px: the page with the longest values fits" "$(js "$WIDE")" true
    expect "$width px: the rows stack, label above value" "$(js "$STACK")" true
    expect "$width px: the buttons are 44 pixels high and inside" "$(js "$BTNS")" true
    expect "$width px: the long value is on the page whole" "$(js "document.querySelector('[data-lw=logs] .table .tr').textContent.indexOf('$LONG') > 0")" true
    js 'document.querySelector("[data-lw=dl-logs]").click()' >/dev/null
    wait_for 'document.querySelector("[data-lw=status-logs]").textContent === "The download failed. Try again."' || fail "$width px: no failure text"
    expect "$width px: the page with a failure text fits" "$(js "$WIDE")" true
    mountlh 'lhInfo({ logs: { pieces: 0, bytes: 10, damaged: 0, oldest: "" }, sms: { files: 0, last: "" } })'
    expect "$width px: the empty page fits" "$(js "$WIDE")" true
    expect "$width px: its button fits" "$(js "$BTNS")" true
    mountlh 'lhInfo()' "window.lwtReadOnly = true"
    expect "$width px: the read-only page fits" "$(js "$WIDE")" true
    js 'window.lwtReadOnly = false' >/dev/null
    mountlh '"reject"'
    expect "$width px: the unavailable page fits" "$(js "$WIDE")" true
done
ab set viewport 1280 900 >/dev/null
mountlh 'lhInfo()'
expect "desktop: the rows are a table again" "$(js 'getComputedStyle(document.querySelector(".lwh .table .tr")).display')" "table-row"
expect "desktop: the buttons sit side by side or alone, not stretched" "$(js 'document.querySelector("[data-lw=dl-logs]").getBoundingClientRect().width < 500')" true

# light and dark: the colours of the success and failure lines, none of them inline
colour() { js "getComputedStyle(document.querySelector('$1')).$2"; }
for mode in light dark; do
    dark=false
    [ "$mode" = dark ] && dark=true
    js "document.documentElement.setAttribute('data-darkmode', '$dark')" >/dev/null
    mountlh 'lhInfo()' "lhServe('logs', lhBlob('$LHB64_LOG'))"
    js 'document.querySelector("[data-lw=dl-logs]").click()' >/dev/null
    wait_for 'document.querySelector("[data-lw=status-logs]").textContent === "Download started"' || fail "$mode: no download"
    expect "$mode: no element of the page has an inline style" "$(js 'document.querySelectorAll(".lwh [style]").length')" 0
    expect "$mode: the colour of Download started" "$(colour '[data-lw=status-logs]' color)" "$([ "$mode" = dark ] && echo 'rgb(111, 208, 140)' || echo 'rgb(30, 123, 52)')"
    mountlh 'lhInfo()' "window.lwtReplies.bundle = 'reject'"
    js 'document.querySelector("[data-lw=dl-bundle]").click()' >/dev/null
    wait_for 'document.querySelector("[data-lw=status-bundle]").textContent === "The download failed. Try again."' || fail "$mode: no failure"
    expect "$mode: the colour of the failure text" "$(colour '[data-lw=status-bundle]' color)" "$([ "$mode" = dark ] && echo 'rgb(255, 180, 171)' || echo 'rgb(138, 28, 28)')"
    expect "$mode: the page's own text follows the theme" "$(js 'document.querySelector(".lwh .lwh-lede").textContent.length > 0 && getComputedStyle(document.body).backgroundColor')" "$([ "$mode" = dark ] && echo 'rgb(43, 43, 43)' || echo 'rgb(255, 255, 255)')"
done
echo ok

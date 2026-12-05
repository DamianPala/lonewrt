#!/usr/bin/env bash
# The Balance and Speed test sections of Status > Internet at phone width and in LuCI's dark mode (SPEC R109b,
# R87, R87h, R114): at 360 and 320 pixels nothing is wider than the screen with the longest values (a long
# currency, a long server name, long notes), the result rows stack with the label above the value, both buttons
# are at least 44 pixels high; the colours come from classes, never from a style attribute, so the theme's
# `data-darkmode` swaps them: the failure sentence has its light and its dark colour and the words do not change.
# LW_LUCI_INT_DIR points at another copy of the files.
LWT_NAME=int-act-layout
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"

open_page
LONGWORD=$(printf 'wide%.0s' $(seq 1 40))
STATE_B="window.lwiRep['lw-balance-action state']"
STATE_S="window.lwiRep['lw-speedtest-action state']"
WIDE='(function() { var w = window.innerWidth; var out = [].filter.call(document.querySelectorAll(".lwi *"), function(e) { return e.getBoundingClientRect().right > w + 1; }); return out.length === 0 && document.documentElement.scrollWidth <= w; })()'
STACK='[].every.call(document.querySelectorAll(".lwi [data-lw=speedtest] .table .tr"), function(r) { return getComputedStyle(r).display === "block" && getComputedStyle(r.children[1]).display === "block" && r.children[1].getBoundingClientRect().top >= r.children[0].getBoundingClientRect().bottom - 1; })'
BTNS='[].every.call(document.querySelectorAll(".lwi [data-lw=balance] button, .lwi [data-lw=speedtest] button"), function(b) { return b.getBoundingClientRect().height >= 44; })'
# idle sections with the longest values: the reading, the result and its lines
FULL_B="$STATE_B = lwbBase({ amount: '1234567.89', currency: '$LONGWORD', checked_at: '2027-01-05 09:12' })"
FULL_S="$STATE_S = lwsBase({ result: lwsOk({ server: '$LONGWORD, $LONGWORD', prev: { at: '09:20', download: 48, upload: 15 } }) })"
FULL="$FULL_B; $FULL_S"

for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    mount_page 'lwiBase(7)' "$FULL"
    expect "$width px: the window is that wide" "$(js 'window.innerWidth')" "$width"
    expect "$width px: both sections with the longest values fit" "$(js "$WIDE")" true
    expect "$width px: the result rows stack" "$(js "$STACK")" true
    expect "$width px: both buttons are 44 pixels high" "$(js "$BTNS")" true
    expect "$width px: the long server name is on the page whole" "$(js "document.querySelector('[data-lw=detail]').textContent.indexOf('$LONGWORD, $LONGWORD') > 0")" true
    mount_page 'lwiBase(7)' "$STATE_B = lwbBase({ channel: 'luci', active: true, remaining: 300, weekly: true }); $STATE_S = lwsBase({ available: false, reason: 'running', running: true, by: 'luci' })"
    expect "$width px: the waits fit" "$(js "$WIDE")" true
    mount_page 'lwiBase(7)' "$STATE_B = lwbBase({ preset: 'unavailable', mccmnc: '$LONGWORD' }); $STATE_S = lwsBase({ available: false, reason: 'failure' })"
    expect "$width px: the refusals fit" "$(js "$WIDE")" true
    mount_page 'lwiBase(7)' "window.lwiReadOnly = true; $FULL"
    expect "$width px: a read-only session fits" "$(js "$WIDE")" true
    js 'window.lwiReadOnly = false; true' >/dev/null
done
ab set viewport 1280 900 >/dev/null
mount_page 'lwiBase(7)' "$FULL"
expect "desktop: the result rows are a table again" "$(js 'getComputedStyle(document.querySelector("[data-lw=speedtest] .table .tr")).display')" "table-row"

FAILED="$STATE_S = lwsBase({ result: { status: 'fail', at: '2027-01-15 07:30', today: true, reason: 'timeout', net_ping: 'up' } })"
BADREP="$STATE_B = lwbBase(); window.lwiRep['lw-balance-action query'] = lwbBase({ ok: false, code: 'send_failed' })"
colour() { js "getComputedStyle(document.querySelector('$1')).color"; }
for mode in light dark; do
    dark=false
    [ "$mode" = dark ] && dark=true
    js "document.documentElement.setAttribute('data-darkmode', '$dark')" >/dev/null
    mount_page 'lwiBase(7)' "$BADREP; $FAILED"
    js "document.querySelector('[data-lw=balance] [data-lw=check]').click(); true" >/dev/null
    wait_for "document.querySelector('[data-lw=balance] [data-lw=failed]') !== null" || fail "no send failure text"
    want='rgb(179, 38, 30)'
    [ "$mode" = dark ] && want='rgb(255, 138, 128)'
    expect "$mode: the speed test failure colour" "$(colour '[data-lw=speedtest] [data-lw=failure]')" "$want"
    expect "$mode: the send failure colour" "$(colour '[data-lw=balance] [data-lw=failed]')" "$want"
    expect "$mode: no inline style in either section" "$(js 'document.querySelectorAll(".lwi [style]").length')" 0
    expect "$mode: the words do not depend on the mode" "$(q '[data-lw=speedtest] [data-lw=failure]')|$(q '[data-lw=balance] [data-lw=failed]')" "Speed test failed: it did not finish in time.|The SMS could not be sent. Try again in a minute."
    mount_page 'lwiBase(7)' "$FULL"
    text=$([ "$mode" = dark ] && echo 'rgb(250, 250, 250)' || echo 'rgb(0, 0, 0)')
    expect "$mode: the reading follows the theme's text colour" "$(colour '[data-lw=reading]')" "$text"
done
echo ok

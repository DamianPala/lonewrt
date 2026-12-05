#!/usr/bin/env bash
# The widget and the page Status > Internet at phone width and in LuCI's dark mode (SPEC R109b, R110, R87, R87h): at
# 360 and 320 pixels nothing is wider than the screen with the longest values (a long band list, a long restart
# name, a long firmware profile), the rows of the table stack with the label above the value and the one button is
# at least 44 pixels high; the colours come from classes, never from a style attribute, so the theme's
# `data-darkmode` swaps them: each verdict has its light and its dark colour, and the words stay the same
# (colour backs the words and never stands alone). LW_LUCI_INT_DIR points at another copy of the files.
LWT_NAME=int-layout
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"

open_page
LONG=$(printf 'B%d+' $(seq 1 40))
WHO=$(printf 'long-name-%.0s' $(seq 12))
PROFILE=$(printf 'p%.0s' $(seq 80))

WIDE='(function() { var w = window.innerWidth; var out = [].filter.call(document.querySelectorAll(".lwi *"), function(e) { return e.getBoundingClientRect().right > w + 1; }); return out.length === 0 && document.documentElement.scrollWidth <= w; })()'
STACK='[].every.call(document.querySelectorAll(".lwi .table .tr"), function(r) { return getComputedStyle(r).display === "block" && getComputedStyle(r.children[1]).display === "block" && r.children[1].getBoundingClientRect().top >= r.children[0].getBoundingClientRect().bottom - 1; })'
BTNS='[].every.call(document.querySelectorAll(".lwi button"), function(b) { return b.getBoundingClientRect().height >= 44; })'
# the page with the longest values and every optional row
FULL="lwiBase(6, { since: lwiSince('2027-01-15 07:43'), bands: '$LONG', repair: { active: true, cause: 'hang', used: 2, limit: 6, at_limit: false }, slow_cell: { active: true, band: 3, until: { at: 1800001200, local: '2027-01-15 08:20', approx: true } }, restart: { start: { at: 1799990000, local: '2027-01-15 05:13', approx: false }, uptime: 9999, cause: 'tg', who: '$WHO' }, outage: { state: 'closed', start: { at: 1799900000, local: '2027-01-14 04:13', approx: true }, dur: 200000, dur_approx: true, restarts: 3 }, firmware: { version: '0.10.0', profile: '$PROFILE', built: '2026-12-04', openwrt: '25.12.6', tailscale_image: true, tailscale: '1.104.6' } })"

for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    mount_page "$FULL"
    expect "$width px: the window is that wide" "$(js 'window.innerWidth')" "$width"
    expect "$width px: the page with the longest values fits" "$(js "$WIDE")" true
    expect "$width px: the rows stack, label above value" "$(js "$STACK")" true
    expect "$width px: the long band list is on the page whole" "$(js "document.querySelector('[data-lw=connection] .table').textContent.indexOf('${LONG%+}') > 0")" true
    expect "$width px: the long profile is in the block whole" "$(js "document.querySelector('[data-lw=copy]').textContent.indexOf('$PROFILE') > 0")" true
    mount_page '"reject"'
    expect "$width px: a failed read with Try again fits" "$(js "$WIDE")" true
    expect "$width px: Try again is 44 pixels high" "$(js "$BTNS")" true
    mount_widget "lwiBase(5, { since: lwiSince('2027-01-15 07:43') })"
    expect "$width px: the widget fits" "$(js "$WIDE")" true
    mount_widget 'lwiBase(3, { sim_pin: true })'
    expect "$width px: the widget with the SIM PIN link fits" "$(js "$WIDE")" true
done
ab set viewport 1280 900 >/dev/null
mount_page "$FULL"
expect "desktop: the rows are a table again" "$(js 'getComputedStyle(document.querySelector(".lwi .table .tr")).display')" "table-row"

# light and dark: the colour of each verdict, none of them inline; the words do not change with the colour
colour() { js "getComputedStyle(document.querySelector('[data-lw=verdict]')).color"; }
declare -A LIGHT=([7]='rgb(30, 123, 52)' [6]='rgb(179, 38, 30)' [4]='rgb(138, 90, 0)')
declare -A DARK=([7]='rgb(111, 208, 140)' [6]='rgb(255, 138, 128)' [4]='rgb(240, 195, 109)')
for mode in light dark; do
    dark=false
    [ "$mode" = dark ] && dark=true
    js "document.documentElement.setAttribute('data-darkmode', '$dark')" >/dev/null
    for row in 7 6 4; do
        want=${LIGHT[$row]}
        [ "$mode" = dark ] && want=${DARK[$row]}
        mount_widget "lwiBase($row)"
        expect "$mode: the widget's verdict of row $row" "$(colour)" "$want"
        expect "$mode: no inline style in the widget" "$(js 'document.querySelectorAll(".lwi [style]").length')" 0
        mount_page "lwiBase($row)"
        expect "$mode: the page's verdict of row $row" "$(colour)" "$want"
        expect "$mode: no inline style on the page" "$(js 'document.querySelectorAll(".lwi [style]").length')" 0
    done
    mount_widget 'lwiBase(2)'
    expect "$mode: a muted verdict keeps the text colour of the theme" "$(colour)" "$([ "$mode" = dark ] && echo 'rgb(250, 250, 250)' || echo 'rgb(0, 0, 0)')"
    mount_page 'lwiBase(7)'
    expect "$mode: the page's own text follows the theme" "$(js 'getComputedStyle(document.body).backgroundColor')" "$([ "$mode" = dark ] && echo 'rgb(43, 43, 43)' || echo 'rgb(255, 255, 255)')"
    expect "$mode: the firmware block has its own colours" "$(js 'getComputedStyle(document.querySelector("[data-lw=copy]")).backgroundColor')" "$([ "$mode" = dark ] && echo 'rgb(31, 31, 31)' || echo 'rgb(244, 244, 244)')"
    expect "$mode: the words of the verdict do not depend on the mode" "$(q '[data-lw=verdict]')" "Internet works"
done
echo ok

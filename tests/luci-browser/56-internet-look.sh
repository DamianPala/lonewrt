#!/usr/bin/env bash
# The look of the Overview widget Internet and of the buttons of Status > Internet against LuCI's own stylesheet
# (SPEC R109b, R110, R111e, R113, R114; the owner's review of 2026-12-06), with the real cascade.css of the rootfs
# loaded next to the harness's stand-ins: the widget is a LuCI `table` like the stock includes, its text has the
# inset of the stock cells and it leaves the same space before the next section (the stock tables have a
# `margin-bottom` of 18 px, the widget used to leave none); the buttons of the page are as high as LuCI's own
# (28 px, 14 px of padding) on a wide screen and at least 44 px high at 360 px. LW_LUCI_INT_DIR points at another
# copy of the files, to see the test fail on it.
LWT_NAME=int-look
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"
# shellcheck source=tests/luci-browser/theme.bash
source "$(dirname "$0")/theme.bash"

open_page
theme_load
ab set viewport 1400 900 >/dev/null

# Overview as index.js draws it: a `cbi-section` with an h3 and a container per include; the widget stands in the
# container of Internet, and two stock tables follow, System and Memory, so that the space after the widget can be
# held against the space between two stock sections
js "window.lwOverview = function() {
  var m = document.getElementById('mount'), w = m.firstChild;
  function stock() { var t = E('table', { 'class': 'table', 'data-stock': 'x' }); [['Hostname', 'my-router'], ['Model', 'ZTE MF289F']].forEach(function(r) { t.appendChild(E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left', 'width': '33%' }, [r[0]]), E('td', { 'class': 'td left' }, [r[1]])])); }); return t; }
  function sec(name, content) { return E('div', { 'class': 'cbi-section', 'data-sec': name }, [E('div', { 'class': 'cbi-title' }, [E('h3', {}, [name])]), E('div', {}, [content])]); }
  m.textContent = '';
  m.appendChild(sec('Internet', w));
  m.appendChild(sec('System', stock()));
  m.appendChild(sec('Memory', stock()));
  return true;
};" >/dev/null

# the gap after the widget and the gap after the stock table above Memory, from the bottom of the content to the top
# of the next heading; the widget's inset, and the inset of a stock cell, from the left edge of the table
GAP_W='(document.querySelector("[data-sec=System] h3").getBoundingClientRect().top - document.querySelector("[data-lw=widget]").getBoundingClientRect().bottom)'
GAP_S='(document.querySelector("[data-sec=Memory] h3").getBoundingClientRect().top - document.querySelector("[data-sec=System] table").getBoundingClientRect().bottom)'
INSET_W='(function() { var t = document.querySelector("[data-lw=widget] table"); return t ? document.querySelector("[data-lw=verdict]").getBoundingClientRect().left - t.getBoundingClientRect().left : "no table"; })()'
INSET_S='(function() { var td = document.querySelector("[data-stock] td"), t = td.parentNode.parentNode; return td.getBoundingClientRect().left - t.getBoundingClientRect().left + parseFloat(getComputedStyle(td).paddingLeft); })()'

for mode in light dark; do
    dark=false
    [ "$mode" = dark ] && dark=true
    js "document.documentElement.setAttribute('data-darkmode', '$dark')" >/dev/null
    for row in 7 3 5; do
        mount_widget "lwiBase($row, { sim_pin: true, since: lwiSince('2027-01-15 07:43') })"
        js 'window.lwOverview()' >/dev/null
        expect "$mode, row $row: the verdict stands in a LuCI table" "$(js 'var v = document.querySelector("[data-lw=verdict]"); !!(v.closest("table.table") && v.closest("td.td"))')" true
        expect "$mode, row $row: the link to the details stands in it too" "$(js '!!document.querySelector("[data-lw=details]").closest("table.table")')" true
        expect "$mode, row $row: one row, one cell" "$(js 'document.querySelectorAll("[data-lw=widget] tr").length + "|" + document.querySelectorAll("[data-lw=widget] td").length')" "1|1"
        stock_gap=$(js "$GAP_S")
        [ "$(js "$stock_gap >= 18")" = true ] || fail "$mode, row $row: the stock sections are $stock_gap px apart, not 18 or more (does the harness load the real theme?)"
        expect "$mode, row $row: the space before System is that between two stock sections" "$(js "$GAP_W")" "$stock_gap"
        expect "$mode, row $row: the text has the inset of a stock cell" "$(js "$INSET_W")" "$(js "$INSET_S")"
    done
done
js "document.documentElement.setAttribute('data-darkmode', 'false')" >/dev/null

# at phone width: the widget stacks readably, nothing is wider than the screen, the spaces stay
WIDE='(function() { var w = window.innerWidth; var out = [].filter.call(document.querySelectorAll(".lwi *"), function(e) { return e.getBoundingClientRect().right > w + 1; }); return out.length === 0 && document.documentElement.scrollWidth <= w; })()'
for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    mount_widget "lwiBase(5, { since: lwiSince('2027-01-15 07:43') })"
    js 'window.lwOverview()' >/dev/null
    expect "$width px: the window is that wide" "$(js 'window.innerWidth')" "$width"
    expect "$width px: the widget fits" "$(js "$WIDE")" true
    expect "$width px: the sentence is whole on the page" "$(js 'document.querySelector("[data-lw=descr]").textContent.indexOf("plug it back in.") > 0')" true
    expect "$width px: the verdict, the sentence and the link are in one column, in this order" "$(js '(function() { var r = ["verdict", "descr", "details"].map(function(n) { return document.querySelector("[data-lw=" + n + "]").getBoundingClientRect(); }); return r[0].bottom <= r[1].top + 1 && r[1].bottom <= r[2].top + 1 && r[0].left === r[1].left && r[1].left === r[2].left; })()')" true
    expect "$width px: the space before System stays that of the stock sections" "$(js "$GAP_W")" "$(js "$GAP_S")"
done

STATES_B="window.lwiRep['lw-balance-action state'] = lwbBase(); window.lwiRep['lw-speedtest-action state'] = lwsBase({ result: lwsOk() })"
# the page's key and value rows at phone width, and the reading of Balance under its heading
for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    mount_page 'lwiBase(7)' "$STATES_B"
    expect_stacked_rows "$width px: Status > Internet" '.lwi'
done
ab set viewport 1400 900 >/dev/null
mount_page 'lwiBase(7)' "$STATES_B"
expect "the reading of Balance is smaller than the section's heading and not bold" "$(js '(function() { var h = getComputedStyle(document.querySelector("[data-lw=balance] h3")), r = getComputedStyle(document.querySelector("[data-lw=reading]")); return parseFloat(h.fontSize) - parseFloat(r.fontSize) >= 2 && parseInt(r.fontWeight, 10) < 700; })()')" true
expect "and it is still the main fact: larger than the 13 px text around it" "$(js 'parseFloat(getComputedStyle(document.querySelector("[data-lw=reading]")).fontSize) >= 15')" true

# the buttons of the page: LuCI's size on a wide screen, 44 px at phone width (Try again, Check balance, Run speed test)
BTN_RETRY='.lwi [data-lw=retry]'
BTN_ACT='.lwi [data-lw=balance] button, .lwi [data-lw=speedtest] button'
STATES="window.lwiRep['lw-balance-action state'] = lwbBase(); window.lwiRep['lw-speedtest-action state'] = lwsBase()"
ab set viewport 1400 900 >/dev/null
mount_page '"reject"'
expect_stock_buttons "1400 px: Try again" "$BTN_RETRY"
mount_page 'lwiBase(7)' "$STATES"
expect "1400 px: Check balance and Run speed test are there" "$(js "document.querySelectorAll('$BTN_ACT').length")" 2
expect_stock_buttons "1400 px: Check balance and the speed test" "$BTN_ACT"
for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    mount_page '"reject"'
    expect_touch_buttons "$width px: Try again is 44 pixels high" "$BTN_RETRY"
    mount_page 'lwiBase(7)' "$STATES"
    expect_touch_buttons "$width px: Check balance and the speed test are 44 pixels high" "$BTN_ACT"
done
echo ok

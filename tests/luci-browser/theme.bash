# The real stylesheet of LuCI's bootstrap theme for the browser tests of our pages (SPEC R109b, runbook 12);
# sourced after the harness has set LUCIJS, SCRATCH, js, expect and wait_for, not run. The harnesses draw with
# stand-in rules of their own so that the older tests do not depend on the theme; the button sizes and the
# spacing between sections are LuCI's own rules, so the tests that measure them load the real cascade.css of
# the rootfs (./fetch-deps.sh) next to the stand-ins. LuCI's mobile.css is not loaded: it works on
# `max-device-width`, which a narrow window does not trigger (runbook 12.2), so the phone layout under test is
# always ours.

THEME_CSS=$(dirname "$LUCIJS")/../bootstrap/cascade.css

# theme_load: adds the theme to the page; the page keeps it until it is opened again. The theme animates a border
# (`transition: border .2s`), so a button that was drawn before the theme came would be measured mid-way: the
# transitions are switched off
theme_load() {
    [ -f "$THEME_CSS" ] || fail "no bootstrap theme in the rootfs: $THEME_CSS (./fetch-deps.sh)"
    cp "$THEME_CSS" "$SCRATCH/cascade.css"
    js "window.lwThemeOn = false; var l = document.createElement('link'); l.rel = 'stylesheet'; l.href = 'cascade.css'; l.onload = function() { window.lwThemeOn = true; }; document.head.appendChild(l); var t = document.createElement('style'); t.textContent = '*, *::before, *::after { transition: none !important }'; document.head.appendChild(t); true" >/dev/null
    wait_for 'window.lwThemeOn === true' || fail "the theme did not load"
}

# expect_stock_buttons NAME SELECTOR: there are buttons, and each is as high as one of LuCI's own, 28 px with
# 14 px of padding (System > Flash: `btn cbi-button`), measured on one that sits next to the page for the
# purpose and is taken away again
expect_stock_buttons() {
    local js_check
    js_check="(function() { var s = document.createElement('button'); s.className = 'btn cbi-button cbi-button-action'; s.textContent = 'Generate archive'; document.body.appendChild(s); var cs = getComputedStyle(s), want = s.getBoundingClientRect().height + 'x' + cs.paddingLeft; s.remove(); var bs = document.querySelectorAll('$2'); if (want !== '28x14px') return 'the stock button is ' + want + ', does the harness load the real theme?'; if (bs.length === 0) return 'no button matches'; return [].map.call(bs, function(b) { return b.getBoundingClientRect().height + 'x' + getComputedStyle(b).paddingLeft; }).filter(function(g) { return g !== want; }).join('|') || 'stock'; })()"
    expect "$1" "$(js "$js_check")" stock
}

# expect_touch_buttons NAME SELECTOR: there are buttons and each is at least 44 pixels high
expect_touch_buttons() {
    [ "$(js "document.querySelectorAll('$2').length > 0")" = true ] || fail "$1: no button matches $2"
    expect "$1" "$(js "[].every.call(document.querySelectorAll('$2'), function(b) { return b.getBoundingClientRect().height >= 44; })")" true
}

# expect_stacked_rows NAME ROOT-SELECTOR: at phone width the rows of the tables under the root (our own stacking,
# runbook 12.2) have the inset of a stock cell, 10 px, and one rule between rows, on the row: a border on the
# value cell would read as an underline of its key
expect_stacked_rows() {
    local sel=$2
    [ "$(js "document.querySelectorAll('$sel .table .tr').length > 0")" = true ] || fail "$1: no table row under $sel"
    expect "$1: every cell has the inset of a stock cell and no border of its own" "$(js "[].every.call(document.querySelectorAll('$sel .table .td'), function(td) { var c = getComputedStyle(td); return parseFloat(c.paddingLeft) >= 10 && parseFloat(c.paddingRight) >= 10 && c.borderTopWidth === '0px'; })")" true
    expect "$1: every row has its own rule above it" "$(js "[].every.call(document.querySelectorAll('$sel .table .tr'), function(r) { return getComputedStyle(r).borderTopWidth === '1px'; })")" true
    expect "$1: the key is directly above its value, no gap for a line between them" "$(js "[].every.call(document.querySelectorAll('$sel .table .tr'), function(r) { return Math.abs(r.children[1].getBoundingClientRect().top - r.children[0].getBoundingClientRect().bottom) <= 1; })")" true
}

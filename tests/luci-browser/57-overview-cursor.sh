#!/usr/bin/env bash
# The hand cursor of Overview's `Hide` and `Show` labels (SPEC R110c, D429) with the stock `view/status/index.js` of the rootfs
# (not a drawing of it) and the widget Internet as its include, against the real cascade.css of each theme the image ships
# (bootstrap, bootstrap-dark, bootstrap-light): before the widget's rule the label has the theme's own cursor (not a hand); after
# the first render each `Hide` label has `cursor: pointer`, and after a click the `Show` label has it too; also when the person
# hid the Internet section (the rule does not live in its content); the rule changes no other computed property of the label, and
# no label outside a section title and no clickable indicator of the header. The stock view's own handler runs: the label really
# turns to `Show` and the section is hidden. LW_LUCI_INT_DIR points at another copy of the files, to see the test fail on it.
LWT_NAME=ov-cursor
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"
# shellcheck source=tests/luci-browser/theme.bash
source "$(dirname "$0")/theme.bash"

STOCK=$(dirname "$LUCIJS")/view/status/index.js
[ -f "$STOCK" ] || fail "no stock view/status/index.js in the rootfs: $STOCK (./fetch-deps.sh)"
[ -f "$RES/view/status/include/05_internet.js" ] || fail "no view/status/include/05_internet.js"

# The stock view with what it needs around it: the includes by name, the list of the folder, a stand-in `fs`, `network` and
# `ui.createHandlerFn` as ui.js has it (the button is off and spins while the handler's promise runs)
SETUP="window.lwStockSrc = $(jq -Rs . <"$STOCK"); window.lwOverviewMount = function() {
  document.getElementById('mount').textContent = ''; window.lwOvDone = false; window.lwiPolls = [];
  window.lwiReply = lwiBase(7); window.lwiWidget = widgetMake(baseclass, lwi, E);
  var sys = { title: 'System', render: function() { return E('table', { 'class': 'table' }, [E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td' }, ['ZTE MF289F'])])]); } };
  var fs2 = { list: function() { return Promise.resolve([{ type: 'file', name: '05_internet.js' }, { type: 'file', name: '10_system.js' }]); } };
  var network = { flushCache: function() { return Promise.resolve(); } };
  var ui2 = { createHandlerFn: function(ctx, fn) {
    var args = [].slice.call(arguments, 2);
    if (typeof fn == 'string') fn = ctx[fn];
    return L.bind(function() { var t = arguments[args.length].currentTarget; t.classList.add('spinning'); t.disabled = true; if (t.blur) t.blur();
      Promise.resolve(fn.apply(ctx, arguments)).finally(function() { t.classList.remove('spinning'); t.disabled = false; }); }, ctx, ...args); } };
  L.require = function(n) { return Promise.resolve(n.indexOf('05_internet') > 0 ? window.lwiWidget : sys); };
  var make = new Function('view', 'dom', 'poll', 'fs', 'network', 'ui', 'E', 'L', window.lwStockSrc);
  var idx = make(view, dom, poll, fs2, network, ui2, E, L);
  idx.load().then(function(inc) { return idx.render(inc); }).then(function(rv) { document.getElementById('mount').appendChild(rv); window.lwOvDone = true; });
  return true;
};
window.lwCursor = function(sel) { return [].map.call(document.querySelectorAll(sel), function(e) { return getComputedStyle(e).cursor; }).join(); };
window.lwSnap = function(e) { var cs = getComputedStyle(e), o = {}; for (var i = 0; i < cs.length; i++) { if (cs[i] !== 'cursor') o[cs[i]] = cs.getPropertyValue(cs[i]); } return JSON.stringify(o); };
true"

LABELS='.cbi-title span.label[data-clickable]'
overview() { js 'localStorage.clear(); true' >/dev/null; [ -z "${1:-}" ] || js "localStorage.setItem('Internet', 'hide'); true" >/dev/null; js 'window.lwOverviewMount()' >/dev/null; wait_for 'window.lwOvDone === true' || fail "the stock Overview did not render"; }

for theme in bootstrap bootstrap-dark bootstrap-light; do
    open_page
    THEME_CSS=$(dirname "$LUCIJS")/../$theme/cascade.css
    theme_load
    js "$SETUP" >/dev/null
    expect "$theme: the stock view is the one that is loaded (its toggle handler is there)" "$(js "window.lwStockSrc.indexOf('handleToggleSection') > 0 && window.lwStockSrc.indexOf('data-clickable') > 0")" true

    # before the widget's rule: the label of the stock markup has the theme's own cursor, which is no hand
    js "var t = E('div', { 'class': 'cbi-title' }, [E('h3', {}, ['x', E('span', { 'class': 'label', 'data-clickable': 'true' }, ['Hide'])])]); t.id = 'probe'; document.body.appendChild(t); true" >/dev/null
    expect "$theme: before the rule the theme gives the stock label no hand" "$(js "window.lwCursor('#probe span.label')")" "auto"
    js "document.getElementById('probe').remove(); true" >/dev/null

    overview
    expect "$theme: Overview drew a Hide label for each of the two sections" "$(js "[].map.call(document.querySelectorAll('$LABELS'), function(l) { return l.textContent; }).join()")" "Hide,Hide"
    expect "$theme: each Hide label has the hand" "$(js "window.lwCursor('$LABELS')")" "pointer,pointer"
    expect "$theme: the widget put its one rule into the head, once" "$(js "document.querySelectorAll('style[data-lw=overview-cursor]').length + '|' + document.querySelector('style[data-lw=overview-cursor]').textContent")" "1|.cbi-title span.label[data-clickable] { cursor: pointer }"
    # nothing else of the label changes: every other computed property is as without the rule
    SNAP_WITH=$(js "window.lwSnap(document.querySelector('$LABELS'))")
    js "document.querySelector('style[data-lw=overview-cursor]').disabled = true; true" >/dev/null
    expect "$theme: without the rule the label has no hand" "$(js "window.lwCursor('$LABELS')")" "auto,auto"
    expect "$theme: with and without the rule every other property of the label is the same" "$([ "$SNAP_WITH" = "$(js "window.lwSnap(document.querySelector('$LABELS'))")" ] && echo same || echo different)" same
    js "document.querySelector('style[data-lw=overview-cursor]').disabled = false; true" >/dev/null
    # a click: the stock handler turns the label to Show and hides the section; the hand stays
    js "document.querySelector('$LABELS').click(); true" >/dev/null
    wait_for "document.querySelector('$LABELS').textContent === 'Show'" || fail "$theme: the stock handler did not turn the label to Show"
    expect "$theme: after the click the label says Show, has the stock look classes and the hand" "$(js "var l = document.querySelector('$LABELS'); l.textContent + '|' + l.className.replace(/ ?spinning/, '') + '|' + getComputedStyle(l).cursor")" "Show|label notice|pointer"
    expect "$theme: the other Hide label still has the hand, and the section of the first is hidden" "$(js "window.lwCursor('$LABELS')")|$(js "document.querySelector('$LABELS').closest('.cbi-section').querySelector(':scope > div:not(.cbi-title)').style.display")" "pointer,pointer|none"
    js "document.querySelector('$LABELS').click(); true" >/dev/null
    wait_for "document.querySelector('$LABELS').textContent === 'Hide'" || fail "$theme: the label did not turn back to Hide"
    expect "$theme: back to Hide, the hand stays" "$(js "window.lwCursor('$LABELS')")" "pointer,pointer"

    # the person hid the Internet section earlier: its content is not drawn, and the rule still comes
    overview hidden
    expect "$theme: with the Internet section hidden from before, its label says Show and both labels have the hand" "$(js "[].map.call(document.querySelectorAll('$LABELS'), function(l) { return l.textContent; }).join()")|$(js "window.lwCursor('$LABELS')")" "Show,Hide|pointer,pointer"
    expect "$theme: the hidden widget drew none of its own content" "$(has '[data-lw=widget]')" false

    # no other label gets the hand: one outside a section title, and the clickable indicator of the header keeps the theme's
    js "document.getElementById('mount').appendChild(E('div', { 'id': 'other' }, [E('span', { 'class': 'label', 'data-clickable': 'true' }, ['Other']), E('header', {}, [E('span', { 'data-indicator': 'poll-status', 'data-clickable': 'true' }, ['Poll'])])])); true" >/dev/null
    expect "$theme: a label outside a section title keeps the theme's cursor, the header's clickable indicator keeps its hand" "$(js "window.lwCursor('#other > span.label') + '|' + window.lwCursor('#other header [data-indicator]')")" "auto|pointer"
done
echo ok

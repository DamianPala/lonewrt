#!/usr/bin/env bash
# The buttons and the switch of Status > Presence against LuCI's own stylesheet (SPEC R87, R87h; the owner's
# review of 2026-12-06), with the real cascade.css of the rootfs loaded next to the page: on a wide screen the two
# CSV buttons and Try again are as high as LuCI's own buttons (28 px, 14 px of padding, like Generate archive in
# System > Flash) and the switch is a plain row, and at 360 and 320 px the buttons and the switch are at least 44 px
# high. The test runs the real view file (LW_LUCI_VIEW, to see it fail on an old copy) with the real luci.js and
# cbi.js in a headless browser and a stub `fs`. Prints SKIP without agent-browser or the rootfs luci.js
# (./fetch-deps.sh). All names are made up.
# shellcheck source=tests/build/lib.bash
source "$(dirname "$0")/../build/lib.bash"

AB_BIN=$(command -v agent-browser || true)
[ -n "$AB_BIN" ] || AB_BIN=$HOME/.local/bin/agent-browser
if [ ! -x "$AB_BIN" ] || ! command -v jq >/dev/null; then
    echo "SKIP: agent-browser or jq not found"
    exit 0
fi
LUCIJS=${LW_LUCIJS:-$LW_WORK/dl/x86/rootfs/www/luci-static/resources/luci.js}
if [ ! -f "$LUCIJS" ]; then
    echo "SKIP: no luci.js in the rootfs (./fetch-deps.sh)"
    exit 0
fi
VIEW=${LW_LUCI_VIEW:-$FW/src/files/www/luci-static/resources/view/status/presence.js}

scratch luci-look
SESSION=lwlook-$$
export AGENT_BROWSER_DEFAULT_TIMEOUT=20000
trap '"$AB_BIN" --session "$SESSION" close >/dev/null 2>&1 || true; rm -rf -- "$SCRATCH"' EXIT
ab() { "$AB_BIN" --session "$SESSION" --allow-file-access "$@"; }
js() {
    local out
    out=$(ab --json eval "$1") || fail "eval failed: $1"
    jq -ej '.data.result | if type == "string" then . else tojson end' <<<"$out" || fail "eval gave no result: $1"
}
expect() { [ "$2" = "$3" ] || fail "$1: expected '$3', got '$2'"; }
wait_for() { # JS-EXPRESSION: true within 10 s
    for _ in $(seq 40); do
        [ "$(js "$1")" = true ] && return 0
        sleep 0.25
    done
    return 1
}
# shellcheck source=tests/luci-browser/theme.bash
source "$(dirname "$0")/theme.bash"

cp "$LUCIJS" "$SCRATCH/luci.js"
cp "$(dirname "$LUCIJS")/cbi.js" "$SCRATCH/cbi.js"
{
    cat <<'EOF'
<!doctype html><meta charset="utf-8"><title>look</title>
<style>
:root { --background-color-medium: rgb(255, 255, 255); --border-color-medium: rgb(200, 200, 200);
  --border-color-low: rgb(230, 230, 230); --text-color-highest: rgb(0, 0, 0); --text-color-high: rgb(60, 60, 60) }
body { background: var(--background-color-medium) }
</style>
<body><div id="mount"></div>
<script src="cbi.js"></script>
<script src="luci.js"></script>
<script>L = new LuCI({ base_url: '.', resource: '.', scriptname: '/cgi-bin/luci', pollinterval: 5 });</script>
<script type="text/plain" id="view-src">
EOF
    cat "$VIEW"
    cat <<'EOF'
</script>
<script>
/* ?fail: the summary cannot be read, so the page offers Try again */
var FAIL = location.search === '?fail';
var days = ['stay', 'visit', 'empty', 'nodata', 'future'];
while (days.length < 30) days.push('empty');
function summary() {
  return {
    presence: 'on', ready: true, today: '2026-11-26',
    now: { state: 'someone', since: '2026-11-24 11:00', phones: 2, active: ['Ann phone'] },
    nights: { total: 7, current: { month: '2026-11', nights: 7, stays: 2 }, busiest: '2026-11', busiest_nights: 7 },
    stays: [{ start: '2026-11-24 11:00', end: '', nights: 2, phones: 2, ongoing: true }],
    months: [{ month: '2026-11', nights: 7, stays: 2, data: true, days: days }],
    hours: { first: '2026-11-25', last: '2026-11-26', days: [
      { date: '2026-11-25', levels: 'nnnneeeeeeqq123411111111' },
      { date: '2026-11-26', levels: 'eeeeeeeeee11111111111111' }] },
    gaps: [],
    devices: [{ mac: 'AA:BB:CC:00:00:01', name: 'Ann phone', link: 'wifi', setting: 'auto', class: 'guest', now: true,
      always: false, first: '2026-11-24 11:00', last: '2026-11-26 10:00' }],
    alerts: { arrived: false, empty: false, telegram: true }
  };
}
var fs = { exec_direct: function(p, args) {
  if (args[0] === 'summary')
    return FAIL ? Promise.reject(new Error('read')) : Promise.resolve(summary());
  return Promise.resolve({ ok: true });
} };
var ui = { showModal: function() {}, hideModal: function() {}, addNotification: function() {} };
var make = new Function('view', 'fs', 'ui', 'dom', 'E', document.getElementById('view-src').textContent);
var page = make({ extend: function(o) { return o; } }, fs, ui, L.dom, E);
page.load().then(function(d) { document.getElementById('mount').appendChild(page.render(d)); window.lwpDone = true; });
</script>
EOF
} >"$SCRATCH/page.html"

# open_look [QUERY]: the page, with the theme
open_look() {
    js 'window.lwpDone = false' >/dev/null 2>&1 || true # the page that is there must not pass for the new one
    ab open "file://$SCRATCH/page.html${1:-}" >/dev/null
    wait_for 'window.lwpDone === true' || fail "the page did not render"
    theme_load
}
CSV='.lwp [data-lw^=csv-]'
TRY='.lwp .lwp-btn:not([data-lw])'
# on a wide screen the switch has no height of its own: it is the row of its checkbox and text
SWITCH_H='document.querySelector(".lwp .lwp-switch").getBoundingClientRect().height'

# a checkbox sits on the middle of its label's text: the centre of the drawn box (the 14 px square of the theme at
# the top of the input) against the centre of the text
CHECK_OFF='(function() { return [].map.call(document.querySelectorAll(".lwp label"), function(l) { var i = l.querySelector("input[type=checkbox]"); if (!i) return 0; var w = document.createTreeWalker(l, NodeFilter.SHOW_TEXT), t, top = 1e9, bottom = -1e9; while ((t = w.nextNode())) { if (!t.textContent.trim()) continue; var r = document.createRange(); r.selectNodeContents(t); var b = r.getBoundingClientRect(); top = Math.min(top, b.top); bottom = Math.max(bottom, b.bottom); } var box = i.getBoundingClientRect(), bs = parseFloat(getComputedStyle(i, "::before").height) || box.height; return Math.abs((box.top + bs / 2) - (top + bottom) / 2); }); })()'
expect_centred() { # NAME
    expect "$1: there are checkboxes with labels" "$(js "$CHECK_OFF.length >= 3")" true
    expect "$1: every box is centred on its text, within 1 px" "$(js "$CHECK_OFF.every(function(d) { return d <= 1; })")" true
}

ab set viewport 1400 900 >/dev/null
open_look
expect_centred "1400 px"
expect "1400 px: both CSV buttons are there" "$(js "document.querySelectorAll('$CSV').length")" 2
expect_stock_buttons "1400 px: the CSV buttons" "$CSV"
expect "1400 px: the switch row is not forced to 44 pixels" "$(js "$SWITCH_H < 44")" true
open_look '?fail'
expect "1400 px: Try again is there" "$(js "document.querySelectorAll('$TRY').length")" 1
expect_stock_buttons "1400 px: Try again" "$TRY"
for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    open_look
    expect "$width px: the window is that wide" "$(js 'window.innerWidth')" "$width"
    expect_touch_buttons "$width px: the CSV buttons are 44 pixels high" "$CSV"
    expect "$width px: the switch row is 44 pixels high" "$(js "$SWITCH_H >= 44")" true
    expect_centred "$width px"
    expect "$width px: the CSV buttons fill the width like the buttons of the other pages" "$(js '(function() { var w = document.querySelector(".lwp .lwp-btns").getBoundingClientRect().width; return [].every.call(document.querySelectorAll(".lwp [data-lw^=csv-]"), function(b) { return Math.abs(b.getBoundingClientRect().width - w) <= 1; }); })()')" true
    open_look '?fail'
    expect_touch_buttons "$width px: Try again is 44 pixels high" "$TRY"
done
echo ok

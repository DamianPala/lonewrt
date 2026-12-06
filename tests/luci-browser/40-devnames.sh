#!/usr/bin/env bash
# The name fields of the device list of Status > Presence (R117, R109a, R89a, R87h, R87i; D397, D404).
# The test runs the real view file (LW_LUCI_VIEW, to see it fail on an old copy) with the real luci.js and
# cbi.js in a headless browser and a stub `fs` that keeps the names like the router does (the text cleaned
# by trimming, collapsing spaces and cutting at 24 characters, the one stored name per MAC, the summary
# returning it as `owner` with the name without it as `base`). It checks that
#   - every device has a field with an accessible name, the owner's name as value and `base` as placeholder;
#     with presence off the page has no field
#   - hostile names (a tag that would run a script, markup, quotes) stay literal in the field, the
#     placeholder, the router's answer and the notification
#   - Enter and then leaving the field send one save; leaving alone sends one; a field left as it was
#     sends nothing; an emptied field sends the call without a text
#   - while a save is out the field is disabled with the asked-for text, also on the page a repaint made;
#     on success the field shows the router's answer and `✓ Saved` (role=status) stands beside it
#   - a refusal puts the stored name back, raises a notification with the spec's words and shows no sign
#   - a text being typed survives a repaint (a class change elsewhere) and the blur of its removal saves nothing
#   - the name the bot stored meanwhile shows at the next read, and the last write wins
#   - at 360 pixels, in light and dark mode, nothing is wider than the screen, the field is full width and
#     no element has a style attribute
# Prints SKIP without agent-browser or the rootfs luci.js (./fetch-deps.sh). All names are made up.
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

scratch luci-devnames
SESSION=lwnames-$$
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

cp "$LUCIJS" "$SCRATCH/luci.js"
cp "$(dirname "$LUCIJS")/cbi.js" "$SCRATCH/cbi.js"
{
    cat <<'EOF'
<!doctype html><meta charset="utf-8"><title>names</title>
<style>
/* what the bootstrap theme defines for its two modes (made-up values) */
:root { --background-color-medium: rgb(255, 255, 255); --border-color-medium: rgb(200, 200, 200);
  --border-color-low: rgb(230, 230, 230); --text-color-highest: rgb(0, 0, 0); --text-color-high: rgb(60, 60, 60) }
:root[data-darkmode="true"] { --background-color-medium: rgb(43, 43, 43); --border-color-medium: rgb(70, 70, 70);
  --border-color-low: rgb(55, 55, 55); --text-color-highest: rgb(250, 250, 250); --text-color-high: rgb(200, 200, 200) }
body { margin: 0; background: var(--background-color-medium) }
/* LuCI's own rule for every input: 210 pixels wide and 30 high */
input, select { display: inline-block; width: 210px; height: 30px }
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
/* ?hostile: names a guest or the owner controls; ?off: presence is off; ?old: a summary of a router without
   `owner` and `base` (the field is then empty, with the name as its placeholder) */
var MODE = location.search.slice(1);
var EVIL = '<img src=x onerror=window.lwpXss=1>';
var ODD = 'a<b>bold</b>&amp; "q"';
var MACS = ['AA:BB:CC:00:00:01', 'AA:BB:CC:00:00:02'];
var BASE = MODE === 'hostile' ? { 'AA:BB:CC:00:00:01': ODD, 'AA:BB:CC:00:00:02': 'Unknown device (…00:02)' }
  : { 'AA:BB:CC:00:00:01': 'Pixel-7', 'AA:BB:CC:00:00:02': 'Unknown device (…00:02)' };
/* what the router has stored: the bot may change it between two reads (window.lwpBot) */
var OWNER = MODE === 'hostile' ? { 'AA:BB:CC:00:00:01': EVIL } : { 'AA:BB:CC:00:00:01': 'Kitchen TV' };
var CLASSES = {};
var days = ['stay', 'visit', 'empty', 'nodata', 'future'];
while (days.length < 30) days.push('empty');
function summary() {
  if (MODE === 'off') return { presence: 'off' };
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
    devices: MACS.map(function(m) {
      var d = { mac: m, name: OWNER[m] || BASE[m], link: 'wifi', setting: CLASSES[m] || 'auto', class: 'guest', now: true,
        always: false, first: '2026-11-24 11:00', last: '2026-11-26 10:00' };
      if (MODE !== 'old') { d.base = BASE[m]; d.owner = OWNER[m] || ''; }
      return d;
    }),
    alerts: { arrived: false, empty: false, telegram: true }
  };
}
var view = { extend: function(o) { return o; } };
/* window.lwpCalls: the changes that reached the router, arguments joined with "|"; window.lwpHold = 'name':
   the answer to the next name call waits for window.lwpRelease(); window.lwpRefuseNext: the router refuses the
   next change; window.lwpBot(mac, text): the bot stores a name meanwhile */
window.lwpCalls = [];
function clean(t) { return Array.from(t.replace(/[\u0000-\u001f\u007f]/g, '').replace(/ +/g, ' ').trim()).slice(0, 24).join(''); }
window.lwpBot = function(mac, text) { OWNER[mac] = clean(text); return true; };
var fs = { exec_direct: function(p, args) {
  if (args[0] === 'summary')
    return Promise.resolve(summary());
  window.lwpCalls.push(args.join('|'));
  var refuse = window.lwpRefuseNext === true;
  window.lwpRefuseNext = false;
  var res = { ok: !refuse };
  if (args[0] === 'class' && !refuse)
    CLASSES[args[1]] = args[2];
  if (args[0] === 'name') {
    if (refuse) res.error = 'busy';
    else { OWNER[args[1]] = clean(args[2] || ''); res.name = OWNER[args[1]]; }
  }
  if (window.lwpHold === args[0]) {
    window.lwpHold = false;
    return new Promise(function(done) { window.lwpRelease = function() { done(res); }; });
  }
  return Promise.resolve(res);
} };
window.addEventListener('unhandledrejection', function(e) {
  var why = String(e.reason && e.reason.stack || e.reason);
  if (why.indexOf('luci.js') < 0)
    window.lwpUnhandled = why;
});
window.lwpNotes = [];
var ui = { showModal: function() {}, hideModal: function() {}, addNotification: function(t, node) {
  window.lwpNotes.push({ text: node.textContent, elements: node.querySelectorAll('*').length });
} };
var make = new Function('view', 'fs', 'ui', 'dom', 'E', document.getElementById('view-src').textContent);
var page = make(view, fs, ui, L.dom, E);
page.load().then(function(d) { document.getElementById('mount').appendChild(page.render(d)); window.lwpDone = true; });
window.lwpMode = function(dark) { document.documentElement.setAttribute('data-darkmode', dark ? 'true' : 'false'); return true; };
/* what a person does: type into the field (and leave it, or press Enter) */
window.lwpField = function(n) { return document.querySelector('.lwp-dev[data-mac="AA:BB:CC:00:00:0' + n + '"] input[data-lw=name]'); };
window.lwpType = function(n, text) {
  var f = window.lwpField(n); f.focus(); f.value = text; f.dispatchEvent(new Event('input', { bubbles: true })); return true;
};
window.lwpEnter = function(n) {
  window.lwpField(n).dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true })); return true;
};
window.lwpLeave = function(n) { window.lwpField(n).blur(); return true; };
</script>
EOF
} >"$SCRATCH/page.html"

F1='window.lwpField(1)'
F2='window.lwpField(2)'
SAVED='document.querySelectorAll(".lwp-dev[data-mac] .lwp-namew .lwp-saved")'
NAMECALLS='window.lwpCalls.filter(function(c) { return c.indexOf("name|") === 0; })'
open_page() { # [QUERY]
    ab open "file://$SCRATCH/page.html${1:+?$1}" >/dev/null
    wait_for 'window.lwpDone === true' || fail "the page did not render ($1)"
}

# --- the fields: one per device, an accessible name, the owner's name as value, the other as placeholder ----
open_page
expect "a field per device" "$(js 'document.querySelectorAll(".lwp-dev[data-mac] input[data-lw=name]").length')" 2
expect "the column heading" "$(js 'document.querySelector(".lwp-dev.lwp-dh span").textContent')" "Device name"
expect "the owner's name is the value" "$(js "$F1.value")" "Kitchen TV"
expect "its placeholder is the name without it" "$(js "$F1.placeholder")" "Pixel-7"
expect "a device without an owner's name: empty" "$(js "$F2.value")" ""
expect "and the end of its MAC address as the placeholder" "$(js "$F2.placeholder")" "Unknown device (…00:02)"
expect "an accessible name with the MAC address" "$(js "$F1.getAttribute('aria-label')")" "Device name for AA:BB:CC:00:00:01"
expect "a text field the theme styles" "$(js "$F1.type + ' ' + $F1.classList.contains('cbi-input-text')")" "text true"
expect "the note below the list" \
    "$(js 'document.querySelector("[data-lw=names-note]").textContent')" \
    "Names save automatically, up to 24 characters. Clear the field to use the device's original name. Telegram uses the same names."
expect "no inline style on the page" "$(js 'document.querySelectorAll(".lwp [style]").length')" 0

# --- presence off: no field, and the names stay (the router keeps them, D404): they are back when it is on ---
open_page off
expect "presence off: no device list and no field" "$(js 'document.querySelectorAll(".lwp-dev, input[data-lw=name]").length')" 0
open_page old
expect "a summary without owner and base: an empty field, the name as the placeholder" \
    "$(js "$F1.value + '/' + $F1.placeholder")" "/Kitchen TV"

# --- hostile names stay text (R89a, R109a) -------------------------------------------------------------------
open_page hostile
sleep 1 # an <img src=x onerror=...> fires on the failed load, a moment after it is inserted
expect "the owner's name is the value, as typed" "$(js "$F1.value === EVIL")" true
expect "the placeholder is the other name, as it is" "$(js "$F1.placeholder === ODD")" true
expect "no script ran and no element came out" \
    "$(js 'window.lwpXss === undefined && document.querySelectorAll(".lwp img, .lwp b").length === 0')" true
js "window.lwpType(2, EVIL + ' ' + ODD)" >/dev/null
js 'window.lwpEnter(2)' >/dev/null
wait_for "!$F2.disabled && $F2.value !== ''" || fail "the hostile name was not saved"
expect "the router's answer, saved as 24 characters, is text in the field" "$(js "$F2.value === (EVIL + ' ' + ODD).slice(0, 24)")" true
sleep 0.5
expect "nothing came out of the saved name either" \
    "$(js 'window.lwpXss === undefined && document.querySelectorAll(".lwp img, .lwp b").length === 0')" true
js 'window.lwpRefuseNext = true; true' >/dev/null
js 'window.lwpType(1, ODD); window.lwpEnter(1)' >/dev/null
wait_for 'window.lwpNotes.length === 1' || fail "a refused hostile save raised no notification"
expect "the notification is text, no element in it" "$(js 'window.lwpNotes[0].elements')" 0
expect "and the spec's words" "$(js 'window.lwpNotes[0].text')" "The name could not be saved."

# --- one save: Enter and then leaving the field -------------------------------------------------------------
open_page
js "window.lwpHold = 'name'; window.lwpType(2, '  Hall   TV  ')" >/dev/null
js 'window.lwpEnter(2)' >/dev/null
expect "while the save is out the field is off" "$(js "$F2.disabled")" true
js 'window.lwpLeave(2); window.lwpRelease(); true' >/dev/null
wait_for "!$F2.disabled && !!document.querySelector('.lwp-saved')" || fail "no ✓ Saved after Enter"
js 'window.lwpLeave(2)' >/dev/null
sleep 0.5
expect "Enter and then leaving the field: one save" "$(js "$NAMECALLS.join(';')")" "name|AA:BB:CC:00:00:02|  Hall   TV  "
expect "the field shows what the router stored" "$(js "$F2.value")" "Hall TV"
expect "the sign is a status beside the field" \
    "$(js "(function() { var s = document.querySelector('.lwp-saved'); return s.textContent + '/' + s.getAttribute('role') + '/' + (s.parentNode === $F2.parentNode); })()")" "✓ Saved/status/true"
expect "one sign only" "$(js "$SAVED.length")" 1
# a repeat of the same text, by leaving the field again: nothing is sent
js "$F2.focus(); window.lwpLeave(2)" >/dev/null
sleep 0.3
expect "a field left as it was sends nothing" "$(js "$NAMECALLS.length")" 1

# --- leaving alone saves once; an emptied field sends no text --------------------------------------------
js "window.lwpType(1, 'TV')" >/dev/null
js 'window.lwpLeave(1)' >/dev/null
wait_for "$NAMECALLS.length === 2 && !$F1.disabled" || fail "leaving the field did not save"
expect "the second save" "$(js "${NAMECALLS}[1]")" "name|AA:BB:CC:00:00:01|TV"
js 'window.lwpLeave(1); true' >/dev/null
sleep 0.3
expect "and only one" "$(js "$NAMECALLS.length")" 2
js "window.lwpType(1, ''); window.lwpEnter(1)" >/dev/null
wait_for "$NAMECALLS.length === 3 && !$F1.disabled" || fail "an emptied field did not save"
expect "the call of a removal has no text" "$(js "${NAMECALLS}[2]")" "name|AA:BB:CC:00:00:01"
expect "the field is empty, the placeholder is the name without the owner's" "$(js "$F1.value + '/' + $F1.placeholder")" "/Pixel-7"

# --- a name that is longer than 24 characters comes back cut (the router cuts) -----------------------------
js "window.lwpType(1, 'abcdefghijklmnopqrstuvwxyz'); window.lwpEnter(1)" >/dev/null
wait_for "!$F1.disabled && $F1.value !== ''" || fail "the long name was not saved"
expect "the field shows the first 24 characters" "$(js "$F1.value")" "abcdefghijklmnopqrstuvwx"

# --- a save that is out: the field is off with the asked-for text, also after a repaint -----------------
open_page
js "window.lwpHold = 'name'; window.lwpType(1, 'Held'); window.lwpEnter(1)" >/dev/null
expect "held: the field is off" "$(js "$F1.disabled")" true
js "window.lwpOld = $F1; var s = document.querySelector('.lwp-dev[data-mac=\"AA:BB:CC:00:00:02\"] select'); s.value = 'home'; s.dispatchEvent(new Event('change', { bubbles: true })); true" >/dev/null
wait_for "window.lwpOld !== $F1" || fail "the page was not repainted by the class change"
expect "the new field is off too" "$(js "$F1.disabled")" true
expect "and shows the text asked for" "$(js "$F1.value")" Held
js "$F1.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true })); true" >/dev/null
expect "a second Enter on it sends nothing" "$(js "$NAMECALLS.length")" 1
js 'window.lwpRelease(); true' >/dev/null
wait_for "!$F1.disabled && $F1.value === 'Held'" || fail "the late answer did not free the field"
wait_for "!!document.querySelector('.lwp-dev[data-mac=\"AA:BB:CC:00:00:01\"] .lwp-saved')" || fail "no ✓ Saved on the field of the page that is there"
expect "no unhandled promise" "$(js 'window.lwpUnhandled || "none"')" none
# typing in another field while a save is out: its answer takes no focus from it, so nothing saves that one
open_page
js "window.lwpHold = 'name'; window.lwpType(1, 'First'); window.lwpEnter(1); window.lwpType(2, 'Typing'); true" >/dev/null
js 'window.lwpRelease(); true' >/dev/null
wait_for "!$F1.disabled && $F1.value === 'First'" || fail "the held save did not end"
sleep 0.3
expect "the other field keeps the focus" "$(js "document.activeElement === $F2")" true
expect "and was not saved" "$(js "$NAMECALLS.join(';')")" "name|AA:BB:CC:00:00:01|First"

# --- a refusal: the stored name is back, a notification, no sign -------------------------------------------
open_page
js "window.lwpRefuseNext = true; window.lwpType(1, 'Refused'); window.lwpEnter(1)" >/dev/null
wait_for "window.lwpNotes.length === 1 && !$F1.disabled" || fail "a refusal raised no notification or left the field off"
expect "the stored name is back" "$(js "$F1.value")" "Kitchen TV"
expect "the notification has the spec's words" "$(js 'window.lwpNotes[0].text')" "The name could not be saved."
sleep 0.3
expect "no ✓ Saved after a refusal" "$(js "$SAVED.length")" 0
expect "the draft is gone: a repaint shows the stored name too" \
    "$(js "(function() { var s = document.querySelector('.lwp-dev[data-mac=\"AA:BB:CC:00:00:02\"] select'); s.value = 'guest'; s.dispatchEvent(new Event('change', { bubbles: true })); return true; })()")" true
wait_for "$F1.value === 'Kitchen TV' && !$F1.disabled" || fail "the repaint after a refusal shows another text"
# a refusal right after a success: the sign of the success is gone
open_page
js "window.lwpType(1, 'One'); window.lwpEnter(1)" >/dev/null
wait_for "!!document.querySelector('.lwp-saved')" || fail "no sign after the first save"
js "window.lwpRefuseNext = true; window.lwpType(1, 'Two'); window.lwpEnter(1)" >/dev/null
wait_for 'window.lwpNotes.length === 1' || fail "the second save was not refused"
sleep 0.3
expect "the refusal shows no sign, the old one went when the new save began" "$(js "$SAVED.length")" 0
expect "and the field has the first name" "$(js "$F1.value")" One

# --- a text being typed survives a repaint, and the blur of its removal saves nothing ---------------------
open_page
js "window.lwpType(1, 'Half typed'); window.lwpOld = $F1; true" >/dev/null
js "var s = document.querySelector('.lwp-dev[data-mac=\"AA:BB:CC:00:00:02\"] select'); s.value = 'home'; s.dispatchEvent(new Event('change', { bubbles: true })); true" >/dev/null
wait_for "window.lwpOld !== $F1 && !!document.querySelector('.lwp-dev[data-mac=\"AA:BB:CC:00:00:02\"] .lwp-saved')" || fail "no repaint"
expect "the text is still in the field" "$(js "$F1.value")" "Half typed"
expect "no name save went out" "$(js "$NAMECALLS.length")" 0
expect "the cursor is still in it" "$(js "document.activeElement === $F1")" true
js 'window.lwpLeave(1)' >/dev/null
wait_for "$NAMECALLS.length === 1 && !$F1.disabled" || fail "leaving the field after the repaint did not save"
expect "what is saved is what was typed" "$(js "${NAMECALLS}[0]")" "name|AA:BB:CC:00:00:01|Half typed"

# --- the bot names the device meanwhile: the page shows it at the next read, and the last write wins ---------
open_page
js "window.lwpBot('AA:BB:CC:00:00:01', 'Bot name')" >/dev/null
expect "the field keeps what the page has until the next read" "$(js "$F1.value")" "Kitchen TV"
js "var s = document.querySelector('.lwp-dev[data-mac=\"AA:BB:CC:00:00:02\"] select'); s.value = 'home'; s.dispatchEvent(new Event('change', { bubbles: true })); true" >/dev/null
wait_for "$F1.value === 'Bot name'" || fail "the next read did not show the bot's name"
js "window.lwpType(1, 'TV'); window.lwpEnter(1)" >/dev/null
wait_for "!$F1.disabled && $F1.value === 'TV'" || fail "the page's name was not saved after the bot's"
js "window.lwpBot('AA:BB:CC:00:00:01', 'Bot again')" >/dev/null
js "var s = document.querySelector('.lwp-dev[data-mac=\"AA:BB:CC:00:00:02\"] select'); s.value = 'guest'; s.dispatchEvent(new Event('change', { bubbles: true })); true" >/dev/null
wait_for "$F1.value === 'Bot again'" || fail "the last write (the bot's) is not what the page shows"

# --- 360 pixels, light and dark: nothing wider than the screen, the field full width, no inline style ---------
open_page
ab set viewport 360 800 >/dev/null
for mode in light dark; do
    dark=false
    [ "$mode" = dark ] && dark=true
    js "window.lwpMode($dark)" >/dev/null
    expect "$mode: nothing wider than the screen" "$(js 'document.documentElement.scrollWidth <= 360')" true
    expect "$mode: the rows are stacked (one column)" \
        "$(js "getComputedStyle(document.querySelector('.lwp-dev[data-mac]')).gridTemplateColumns.split(' ').length")" 1
    expect "$mode: the field is as wide as its row, inside the screen" \
        "$(js "(function() { var f = $F1.getBoundingClientRect(), r = document.querySelector('.lwp-dev[data-mac]').getBoundingClientRect(); return f.right <= 360 && f.width > 200 && f.width >= r.width - 40; })()")" true
    expect "$mode: the field is tall enough to touch" "$(js "$F1.getBoundingClientRect().height >= 30")" true
    expect "$mode: no element has a style attribute" "$(js 'document.querySelectorAll(".lwp [style]").length')" 0
done
# a long name wraps or scrolls inside the field, and the sign beside it stays inside the screen
js "window.lwpType(1, 'abcdefghijklmnopqrstuvwx'); window.lwpEnter(1)" >/dev/null
wait_for "!!document.querySelector('.lwp-saved')" || fail "no sign at 360 pixels"
expect "dark: the sign is inside the screen and beside the field" \
    "$(js "(function() { var s = document.querySelector('.lwp-saved').getBoundingClientRect(); return s.right <= 360 && document.documentElement.scrollWidth <= 360; })()")" true
expect "no promise was left unhandled" "$(js 'window.lwpUnhandled || "none"')" none
echo ok

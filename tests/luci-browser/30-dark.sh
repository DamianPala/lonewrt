#!/usr/bin/env bash
# The view of Status > Presence in LuCI's light and dark mode (R87, R87c, R87i; D324 to D326). The colours
# come from CSS classes, never from a style attribute, so the bootstrap theme's `data-darkmode` can swap
# them: in both modes no element of the page has an inline `background`; a card is white in light mode and
# the theme's own colour in dark mode; a no-data day, a day to come and a no-data hour are holes (a
# transparent background and a visible frame, D325) while an empty day is filled; and a tick of an alert
# box or a change of a device's class that the router accepts shows `✓ Saved` (role=status) next to it,
# a refused one does not. The test runs the real view file (LW_LUCI_VIEW, to see it fail on an old copy)
# with the real luci.js and cbi.js in a headless browser and a stub `fs` that answers `{ok:true}` to every
# change; the theme's colour variables are given the values below. Prints SKIP without agent-browser or
# the rootfs luci.js (./fetch-deps.sh). All names are made up.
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

scratch luci-dark
SESSION=lwdark-$$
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
<!doctype html><meta charset="utf-8"><title>dark</title>
<style>
/* what the bootstrap theme defines for its two modes (the values are made up, one step apart) */
:root { --background-color-medium: rgb(255, 255, 255); --border-color-medium: rgb(200, 200, 200);
  --border-color-low: rgb(230, 230, 230); --text-color-highest: rgb(0, 0, 0); --text-color-high: rgb(60, 60, 60) }
:root[data-darkmode="true"] { --background-color-medium: rgb(43, 43, 43); --border-color-medium: rgb(70, 70, 70);
  --border-color-low: rgb(55, 55, 55); --text-color-highest: rgb(250, 250, 250); --text-color-high: rgb(200, 200, 200) }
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
/* ?refuse: the router answers {ok:false} to every change */
var REFUSE = location.search === '?refuse';
/* what the router has stored: the summary after a change returns it, as the real one does */
var CLASSES = {}, ALERTS = { arrived: false, empty: false };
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
    devices: [['AA:BB:CC:00:00:01', 'Ann phone'], ['AA:BB:CC:00:00:02', 'Ben laptop']].map(function(d) {
      return { mac: d[0], name: d[1], link: 'wifi', setting: CLASSES[d[0]] || 'auto', class: 'guest', now: true,
        always: false, first: '2026-11-24 11:00', last: '2026-11-26 10:00' };
    }),
    alerts: { arrived: ALERTS.arrived, empty: ALERTS.empty, telegram: true }
  };
}
var view = { extend: function(o) { return o; } };
/* window.lwpHold = 'alert' or 'class': the answer to the next change of that kind waits for
   window.lwpRelease(); window.lwpFailSummary: the summary call fails (the page gets loadSummary()'s error
   shape, which has no alerts and no devices); window.lwpAllowClass: a class change is accepted even with
   ?refuse; window.lwpCalls: the changes that reached the router */
window.lwpCalls = [];
var fs = { exec_direct: function(p, args) {
  if (args[0] === 'summary')
    return window.lwpFailSummary ? Promise.reject(new Error('read')) : Promise.resolve(summary());
  window.lwpCalls.push(args.join(' '));
  var ok = (!REFUSE || (args[0] === 'class' && window.lwpAllowClass === true)) && !window.lwpRefuseNext;
  window.lwpRefuseNext = false;
  if (ok && args[0] === 'class')
    CLASSES[args[1]] = args[2];
  if (ok && args[0] === 'alert')
    ALERTS[args[1]] = args[2] === 'on';
  if (window.lwpHold === args[0]) {
    window.lwpHold = false;
    return new Promise(function(res) { window.lwpRelease = function() { res({ ok: ok }); }; });
  }
  return Promise.resolve({ ok: ok });
} };
/* luci.js loads its own classes over XHR here and fails with errors of its own (a rejection raised in luci.js); those are not the view's */
window.addEventListener('unhandledrejection', function(e) {
  var why = String(e.reason && e.reason.stack || e.reason);
  if (why.indexOf('luci.js') < 0)
    window.lwpUnhandled = why;
});
var ui = { showModal: function() {}, hideModal: function() {}, addNotification: function() { window.lwpNotified = true; } };
var make = new Function('view', 'fs', 'ui', 'dom', 'E', document.getElementById('view-src').textContent);
var page = make(view, fs, ui, L.dom, E);
page.load().then(function(d) { document.getElementById('mount').appendChild(page.render(d)); window.lwpDone = true; });
window.lwpMode = function(dark) { document.documentElement.setAttribute('data-darkmode', dark ? 'true' : 'false'); return true; };
window.lwpCss = function(sel, prop) { var e = document.querySelector(sel); return e ? getComputedStyle(e)[prop] : null; };
</script>
EOF
} >"$SCRATCH/page.html"

day() { printf ".lwp-day[data-state='%s']" "$1"; }
cell() { printf ".lwp-cell[data-level='%s']" "$1"; }
css() { js "window.lwpCss(\"$1\", \"$2\")"; }

ab open "file://$SCRATCH/page.html" >/dev/null
wait_for 'window.lwpDone === true' || fail "the page did not render"

# check_mode light|dark CARD NODATA-FRAME EMPTY-DAY EMPTY-HOUR: the colours of one mode
check_mode() {
    local mode=$1 dark=false
    [ "$mode" = dark ] && dark=true
    js "window.lwpMode($dark)" >/dev/null
    expect "$mode: no element of the page has an inline background" \
        "$(js 'document.querySelectorAll(".lwp [style*=background], .lwp [style*=gradient]").length')" 0
    expect "$mode: the day cells, hour cells and swatches are there" \
        "$(js 'document.querySelectorAll(".lwp-day").length >= 30 && document.querySelectorAll(".lwp-cell").length === 48 && document.querySelectorAll(".lwp-sw").length >= 9')" true
    expect "$mode: a card" "$(css '.lwp-card' backgroundColor)" "$2"
    for s in nodata future; do
        expect "$mode: a $s day has no fill" "$(css "$(day $s)" backgroundColor)" "rgba(0, 0, 0, 0)"
        expect "$mode: and no image" "$(css "$(day $s)" backgroundImage)" none
        expect "$mode: its frame is $3" "$(css "$(day $s)" borderTopColor)" "$3"
        expect "$mode: 1 pixel wide" "$(css "$(day $s)" borderTopWidth)" 1px
    done
    expect "$mode: an empty day is filled" "$(css "$(day empty)" backgroundColor)" "$4"
    expect "$mode: a no-data hour has no fill" "$(css "$(cell n)" backgroundColor)" "rgba(0, 0, 0, 0)"
    expect "$mode: and a visible frame" "$(css "$(cell n)" borderTopColor)" "$3"
    expect "$mode: an empty hour" "$(css "$(cell e)" backgroundColor)" "$5"
    expect "$mode: an hour cell is 30 x 11 pixels, frame included" \
        "$(js 'var r = document.querySelector(".lwp-cell[data-level='n']").getBoundingClientRect(); r.width + "x" + r.height')" 30x11
    expect "$mode: the no-data swatch of the legend is a hole too" \
        "$(js '[...document.querySelectorAll(".lwp-sw")].some(function(s) { var c = getComputedStyle(s); return c.backgroundColor === "rgba(0, 0, 0, 0)" && c.backgroundImage === "none"; })')" true
}
# a card is white in light mode and the theme's dark colour in dark mode, not white
check_mode light "rgb(255, 255, 255)" "rgb(202, 210, 218)" "rgb(232, 236, 240)" "rgb(241, 243, 245)"
check_mode dark "rgb(43, 43, 43)" "rgb(62, 62, 62)" "rgb(58, 58, 58)" "rgb(58, 58, 58)"
expect "dark: the table is not white either" "$(css '.lwp table' backgroundColor)" "rgb(43, 43, 43)"
expect "dark: a stay day is the bright blue" "$(css "$(day stay)" backgroundColor)" "rgb(74, 144, 208)"
expect "dark: the strongest hour is the brightest" "$(css "$(cell 4)" backgroundColor)" "rgb(176, 214, 245)"

# the hour legend's text, which no longer says darker (the ramp runs the other way in dark mode)
expect "the hour legend" \
    "$(js 'document.querySelector("[data-lw=hours]").closest("section").innerText.includes("busy (stronger colour = longer activity, the TV counts too)")')" true
expect "the alerts note" \
    "$(js 'document.querySelector("[data-lw=alerts]").innerText.includes("Off by default. Saved as soon as you tick a box; the bot has the same switches in ⚙️ Settings.")')" true

# --- ✓ Saved: an alert box and device classes, in both modes. The sign belongs to the alert or the device, so
# it stays through the repaints that a class change brings (the figures are made again) and one change after
# another shows several signs at once
SAVED_ALERT='document.querySelector("[data-lw=alerts] .lwp-saved")'
SAVED_DEVS='document.querySelectorAll(".lwp-dev[data-mac] .lwp-selw .lwp-saved").length'
DEV1='document.querySelector(".lwp-dev[data-mac=\"AA:BB:CC:00:00:01\"] select")'
DEV2='document.querySelector(".lwp-dev[data-mac=\"AA:BB:CC:00:00:02\"] select")'
setclass() { # setclass NUMBER VALUE: the select of device NUMBER gets VALUE, as a person does
    js "var s = document.querySelector('.lwp-dev[data-mac=\"AA:BB:CC:00:00:0$1\"] select'); s.value = '$2'; s.dispatchEvent(new Event('change', { bubbles: true })); true" >/dev/null
}
for mode in light dark; do
    dark=false
    want=guest
    key=arrived
    if [ "$mode" = dark ]; then
        dark=true
        want=home
        key=empty
    fi
    js "window.lwpMode($dark)" >/dev/null
    expect "$mode: no sign before a change" "$(js "!$SAVED_ALERT && $SAVED_DEVS === 0")" true
    js "window.lwpT0 = Date.now(); document.querySelector('[data-lw=alert-$key]').click()" >/dev/null
    wait_for "!!$SAVED_ALERT" || fail "$mode: no ✓ Saved after a tick of the $key box"
    expect "$mode: the sign's text" "$(js "$SAVED_ALERT.textContent")" "✓ Saved"
    expect "$mode: it is a status" "$(js "$SAVED_ALERT.getAttribute('role')")" status
    expect "$mode: it sits with the box it belongs to" \
        "$(js "$SAVED_ALERT.parentNode === document.querySelector('[data-lw=alert-$key]').parentNode")" true
    expect "$mode: it is green, the dark one lighter" \
        "$(js "getComputedStyle($SAVED_ALERT).color")" "$([ "$mode" = dark ] && echo 'rgb(111, 208, 140)' || echo 'rgb(30, 123, 52)')"
    # two class changes in a row repaint the page twice during the 2.5 s of the alert's sign
    js "window.lwpBox = document.querySelector('[data-lw=alert-$key]'); true" >/dev/null
    setclass 1 "$want"
    setclass 2 "$want"
    wait_for "$SAVED_DEVS === 2" || fail "$mode: no ✓ Saved under both selects after two changes of the class ($(js "$SAVED_DEVS") signs)"
    expect "$mode: the page was repainted (new elements)" "$(js "window.lwpBox !== document.querySelector('[data-lw=alert-$key]')")" true
    expect "$mode: the alert's sign survived the repaints, on the new box" \
        "$(js "!!$SAVED_ALERT && $SAVED_ALERT.parentNode === document.querySelector('[data-lw=alert-$key]').parentNode")" true
    expect "$mode: and there is only one of it" "$(js 'document.querySelectorAll("[data-lw=alerts] .lwp-saved").length')" 1
    expect "$mode: the box is as ticked" "$(js "document.querySelector('[data-lw=alert-$key]').checked")" true
    wait_for "$DEV1.value === '$want' && $DEV2.value === '$want'" || fail "$mode: the selects do not show the class the router holds"
    wait_for "!$SAVED_ALERT && $SAVED_DEVS === 0" || fail "$mode: the signs stayed on the page"
    elapsed=$(js 'Date.now() - window.lwpT0')
    [ "$elapsed" -lt 5000 ] || fail "$mode: the alert's sign lasted ${elapsed} ms, not about 2500: a repaint gave it a new time"
    [ "$elapsed" -ge 2300 ] || fail "$mode: the sign went after ${elapsed} ms, before its 2.5 s"
    js "document.querySelector('[data-lw=alert-$key]').click()" >/dev/null # back to off, for the next mode
    wait_for "!!$SAVED_ALERT" || fail "$mode: no sign for the switch back"
    wait_for "!$SAVED_ALERT" || fail "$mode: the sign of the switch back stayed"
done

# --- an alert whose answer comes after a class change has repainted the page: the sign is on the box of the
# page that is there then, and the box is as ticked
ab open "file://$SCRATCH/page.html" >/dev/null
wait_for 'window.lwpDone === true' || fail "the page did not render again"
js "window.lwpHold = 'alert'; window.lwpBox = document.querySelector('[data-lw=alert-arrived]'); window.lwpBox.click(); true" >/dev/null
expect "a held alert: the box waits, disabled" "$(js 'window.lwpBox.disabled')" true
setclass 1 guest
wait_for "$SAVED_DEVS === 1" || fail "no sign after the class change while the alert waits"
expect "the page was repainted while the alert waits" "$(js "window.lwpBox !== document.querySelector('[data-lw=alert-arrived]')")" true
expect "no alert sign yet" "$(js "!$SAVED_ALERT")" true
# the replacement box is drawn off, ticked as asked, until the answer comes: a second tick cannot start
expect "the replacement box waits too: disabled before the release" \
    "$(js "document.querySelector('[data-lw=alert-arrived]').disabled")" true
expect "and shows the value that was asked for" "$(js "document.querySelector('[data-lw=alert-arrived]').checked")" true
js "document.querySelector('[data-lw=alert-arrived]').click(); true" >/dev/null
expect "a click on it sends nothing" "$(js 'window.lwpCalls.filter(function(c) { return c.indexOf("alert") === 0; }).length')" 1
js 'window.lwpRelease(); true' >/dev/null
wait_for "!!$SAVED_ALERT" || fail "the late answer of the alert showed no ✓ Saved on the page that is there"
expect "on the box of the current page" \
    "$(js "$SAVED_ALERT.parentNode === document.querySelector('[data-lw=alert-arrived]').parentNode")" true
expect "which is ticked and free" \
    "$(js "document.querySelector('[data-lw=alert-arrived]').checked && !document.querySelector('[data-lw=alert-arrived]').disabled")" true

# --- a class change whose answer is late: another change repaints the page meanwhile, and the replacement
# select is off, with the value asked for, until its own answer comes
ab open "file://$SCRATCH/page.html" >/dev/null
wait_for 'window.lwpDone === true' || fail "the page did not render for the held class change"
js "window.lwpHold = 'class'; true" >/dev/null
setclass 2 home
expect "a held class change: the select waits, disabled" "$(js "$DEV2.disabled")" true
js "window.lwpSel2 = $DEV2; true" >/dev/null
setclass 1 guest
wait_for "$SAVED_DEVS === 1" || fail "no sign under the other select"
expect "the page was repainted while the class change waits" "$(js "window.lwpSel2 !== $DEV2")" true
expect "the replacement select is disabled before the release" "$(js "$DEV2.disabled")" true
expect "and shows the class asked for" "$(js "$DEV2.value")" home
js 'window.lwpRelease(); true' >/dev/null
wait_for "!$DEV2.disabled && $DEV2.value === 'home'" || fail "the late answer did not free the select"
wait_for "$SAVED_DEVS === 2" || fail "the late answer showed no sign under its select"
expect "no promise was left unhandled" "$(js 'window.lwpUnhandled || "none"')" none

# --- an answer that comes to a page with no alerts (the summary failed meanwhile): nothing breaks, on a
# success and on a refusal
ab open "file://$SCRATCH/page.html" >/dev/null
wait_for 'window.lwpDone === true' || fail "the page did not render for the answer without alerts"
js "window.lwpHold = 'alert'; document.querySelector('[data-lw=alert-arrived]').click(); window.lwpFailSummary = true; true" >/dev/null
setclass 1 home
wait_for "!!document.querySelector('[data-lw=error]')" || fail "the page did not take the error summary"
expect "the alerts are gone from the page" "$(js "!document.querySelector('[data-lw=alerts]')")" true
js 'window.lwpNotified = false; window.lwpRelease(); true' >/dev/null
sleep 0.5
expect "a late success without alerts: no error notification" "$(js '!window.lwpNotified')" true
expect "a late success without alerts: nothing unhandled" "$(js '!window.lwpUnhandled')" true
ab open "file://$SCRATCH/page.html?refuse" >/dev/null
wait_for 'window.lwpDone === true' || fail "the refusing page did not render for the answer without alerts"
js "window.lwpHold = 'alert'; document.querySelector('[data-lw=alert-arrived]').click(); window.lwpFailSummary = true; window.lwpAllowClass = true; true" >/dev/null
setclass 1 home
wait_for "!!document.querySelector('[data-lw=error]')" || fail "the refusing page did not take the error summary"
js 'window.lwpNotified = false; window.lwpRelease(); true' >/dev/null
wait_for 'window.lwpNotified === true' || fail "a late refusal without alerts raised no notification"
sleep 0.3
expect "a late refusal without alerts: nothing unhandled" "$(js '!window.lwpUnhandled')" true

# --- a new save takes the sign of the one before it away: a success and at once a refusal of the same
# control shows no sign, while another control's sign stays
ab open "file://$SCRATCH/page.html" >/dev/null
wait_for 'window.lwpDone === true' || fail "the page did not render for the refusal after a success"
js "document.querySelector('[data-lw=alert-arrived]').click(); true" >/dev/null
wait_for "!!$SAVED_ALERT" || fail "no sign after the first tick"
setclass 1 home
wait_for "$SAVED_DEVS === 1" || fail "no sign under the select"
js "window.lwpRefuseNext = true; document.querySelector('[data-lw=alert-arrived]').click(); true" >/dev/null
wait_for 'window.lwpNotified === true' || fail "the refused second tick raised no notification"
sleep 0.3
expect "a refusal right after a success: the alert's sign is gone" "$(js "!$SAVED_ALERT")" true
expect "the other control's sign stays" "$(js "$SAVED_DEVS")" 1
js 'window.lwpNotified = false; true' >/dev/null
wait_for "$SAVED_DEVS === 0" || fail "the sign under the select did not end"
setclass 1 guest
wait_for "$SAVED_DEVS === 1" || fail "no sign under the select again"
js "window.lwpRefuseNext = true; true" >/dev/null
setclass 1 auto
wait_for 'window.lwpNotified === true' || fail "the refused second class change raised no notification"
sleep 0.3
expect "a refused class change right after a success: no sign under it" "$(js "$SAVED_DEVS")" 0

# --- changes the router refuses: a notification, the value is put back on the page that is there, no sign
ab open "file://$SCRATCH/page.html?refuse" >/dev/null
wait_for 'window.lwpDone === true' || fail "the second page did not render"
js 'document.querySelector("[data-lw=alert-arrived]").click()' >/dev/null
wait_for 'window.lwpNotified === true' || fail "a refused change raised no notification"
sleep 0.3
expect "a refused change: the box is back" "$(js 'document.querySelector("[data-lw=alert-arrived]").checked')" false
expect "and no sign" "$(js "!document.querySelector('.lwp-saved')")" true
js 'window.lwpNotified = false; true' >/dev/null
setclass 1 home
wait_for 'window.lwpNotified === true' || fail "a refused class change raised no notification"
sleep 0.3
expect "a refused class change: the select is back at Auto" "$(js "$DEV1.value")" auto
expect "and free" "$(js "!$DEV1.disabled")" true
expect "and no sign" "$(js "!document.querySelector('.lwp-saved')")" true
echo ok

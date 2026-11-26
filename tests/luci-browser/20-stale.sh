#!/usr/bin/env bash
# The view of Status > Presence while the router answers from the previous cache after a class change
# (R83j, R87i): the summary then carries "stale":true. The page must show those figures with the note
# "Updating the figures…", keep asking every RETRY_MS (10 s) until a summary without `stale` comes, and
# stop at RETRY_MAX tries with the "still being updated" note. The test runs the real view file
# (LW_LUCI_VIEW, to see it fail on an old copy) with the real luci.js and cbi.js in a headless browser, a stub
# `fs` that answers stale summaries and a stub `window.setTimeout` that records the delay it was given and
# runs the callback only when the test fires it (lwpFire), so each step is checked before the next. Prints SKIP without agent-browser or the rootfs luci.js (./fetch-deps.sh).
# All names are made up.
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

scratch luci-stale
SESSION=lwstale-$$
export AGENT_BROWSER_DEFAULT_TIMEOUT=20000
trap '"$AB_BIN" --session "$SESSION" close >/dev/null 2>&1 || true; rm -rf -- "$SCRATCH"' EXIT
ab() { "$AB_BIN" --session "$SESSION" --allow-file-access "$@"; }
js() {
    local out
    out=$(ab --json eval "$1") || fail "eval failed: $1"
    jq -ej '.data.result | if type == "string" then . else tojson end' <<<"$out" || fail "eval gave no result: $1"
}
expect() { [ "$2" = "$3" ] || fail "$1: expected '$3', got '$2'"; }

cp "$LUCIJS" "$SCRATCH/luci.js"
cp "$(dirname "$LUCIJS")/cbi.js" "$SCRATCH/cbi.js"
{
    cat <<'EOF'
<!doctype html><meta charset="utf-8"><title>stale</title>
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
/* ?final: the third answer has no `stale`; ?always: every answer is stale */
var MODE = location.search.slice(1);
var days = []; for (var i = 0; i < 30; i++) days.push(i < 5 ? 'stay' : 'empty');
function summary(stale) {
  var s = {
    presence: 'on', ready: true, today: '2026-11-26',
    now: { state: 'someone', since: '2026-11-24 11:00', phones: 2, active: ['Ann phone'] },
    nights: { total: 7, current: { month: '2026-11', nights: 7, stays: 2 }, busiest: '2026-11', busiest_nights: 7 },
    stays: [{ start: '2026-11-24 11:00', end: '', nights: 2, phones: 2, ongoing: true }],
    months: [{ month: '2026-11', nights: 7, stays: 2, data: true, days: days }],
    hours: { first: '2026-11-25', last: '2026-11-26', days: [
      { date: '2026-11-25', levels: '111111111111111111111111' }, { date: '2026-11-26', levels: 'eeeeeeeeee11111111111111' }] },
    gaps: [],
    devices: [{ mac: 'AA:BB:CC:00:00:01', name: 'Ann phone', link: 'wifi', setting: 'guest', class: 'guest', now: true,
      always: false, first: '2026-11-24 11:00', last: '2026-11-26 10:00' }],
    alerts: { arrived: false, empty: false, telegram: false }
  };
  if (stale) s.stale = true;
  return s;
}
window.lwpCalls = 0;
window.lwpDelays = [];
window.lwpPending = null;
window.setTimeout = function(f, ms) { window.lwpDelays.push(ms); window.lwpPending = f; return 1; };
window.lwpFire = function() { var f = window.lwpPending; window.lwpPending = null; if (f) f(); return !!f; };
var view = { extend: function(o) { return o; } };
var fs = { exec_direct: function() {
  window.lwpCalls++;
  return Promise.resolve(summary(MODE === 'always' || window.lwpCalls < 3));
} };
var ui = { showModal: function() {}, hideModal: function() {}, addNotification: function() {} };
var make = new Function('view', 'fs', 'ui', 'dom', 'E', document.getElementById('view-src').textContent);
var page = make(view, fs, ui, L.dom, E);
page.load().then(function(d) { document.getElementById('mount').appendChild(page.render(d)); window.lwpDone = true; });
</script>
EOF
} >"$SCRATCH/page.html"

NOTE='document.querySelector("[data-lw=updating]")'
FIGURES='document.querySelectorAll(".lwp-month").length === 1 && document.querySelectorAll(".lwp-dev[data-mac]").length === 1'
wait_for() { # JS-EXPRESSION: true within 10 s
    for _ in $(seq 40); do
        [ "$(js "$1")" = true ] && return 0
        sleep 0.25
    done
    return 1
}

# --- two stale answers, then a final one: the page polls until the figures are final ---------------------
ab open "file://$SCRATCH/page.html?final" >/dev/null
wait_for 'window.lwpDone === true' || fail "the page did not render"
expect "the first, stale, summary shows the figures" "$(js "$FIGURES")" true
expect "and the updating note, not the preparing one" \
    "$(js "!!$NOTE && !document.querySelector('[data-lw=preparing]') && $NOTE.textContent === 'Updating the figures…'")" true
expect "a retry is waiting, after RETRY_MS" "$(js 'window.lwpPending !== null && window.lwpDelays.join() === "10000"')" true
js 'window.lwpFire()' >/dev/null
wait_for 'window.lwpCalls === 2' || fail "the page did not ask again after a stale summary (calls: $(js 'window.lwpCalls'))"
sleep 0.3
expect "a second stale summary: the note and the figures stay" "$(js "!!$NOTE && $FIGURES")" true
expect "and another retry is waiting" "$(js 'window.lwpPending !== null')" true
js 'window.lwpFire()' >/dev/null
wait_for 'window.lwpCalls === 3' || fail "the page did not ask a third time"
wait_for "!$NOTE" || fail "the updating note stayed after a summary without stale"
sleep 0.3
expect "a final summary ends the polling" "$(js 'window.lwpPending === null && window.lwpCalls === 3')" true
expect "every wait was RETRY_MS" "$(js 'window.lwpDelays.every(function(d) { return d === 10000; })')" true
expect "the figures are still shown" "$(js "$FIGURES")" true

# --- every answer stale: it stops at the cap and says so ---------------------------------------------------
ab open "file://$SCRATCH/page.html?always" >/dev/null
wait_for 'window.lwpDone === true' || fail "the second page did not render"
for want in 2 3 4 5 6 7; do
    expect "a retry is waiting before call $want" "$(js 'window.lwpPending !== null')" true
    expect "the note is the plain one before call $want" "$(js "$NOTE.textContent === 'Updating the figures…'")" true
    js 'window.lwpFire()' >/dev/null
    wait_for "window.lwpCalls === $want" || fail "no call $want (calls: $(js 'window.lwpCalls'))"
    sleep 0.3
done
expect "RETRY_MAX retries, then no more waiting" "$(js 'window.lwpPending === null')" true
expect "the note says to reload" "$(js "$NOTE.textContent.indexOf('still being updated') >= 0")" true
expect "the figures stay on the page" "$(js "$FIGURES")" true
echo ok

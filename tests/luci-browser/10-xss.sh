#!/usr/bin/env bash
# The view of Status > Presence against names that a guest controls (R89, D255). A device name comes from
# DHCP, so it can be `<img src=x onerror=...>`; LuCI's E(tag, attrs, children) makes a lone string child
# with innerHTML and only the items of an array text nodes, so the view must hand every child that holds
# data in an array. The test runs the real view file (LW_LUCI_VIEW, to see it fail on an old copy) with
# the real luci.js and cbi.js of the rootfs (dom.create, E) in a headless browser, a stub `fs` answering a summary with
# the hostile names in the device list (as the owner's name in a field, the other name as its placeholder, R117),
# the Now card and nothing else changed, and asserts that the names show as literal text, no element came out of them and no script ran. Prints SKIP without agent-browser
# or the rootfs luci.js (./fetch-deps.sh). All names are made up.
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

scratch luci-xss
SESSION=lwxss-$$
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
cp "$(dirname "$LUCIJS")/cbi.js" "$SCRATCH/cbi.js" # String.prototype.format and E(), which luci.js and the views use
{
    cat <<'EOF'
<!doctype html><meta charset="utf-8"><title>xss</title>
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
var EVIL = '<img src=x onerror=window.lwpXss=1>';
var ODD = 'a<b>bold</b>&amp; "q"';
var days = []; for (var i = 0; i < 30; i++) days.push(i < 5 ? 'stay' : 'empty');
var SUMMARY = {
  presence: 'on', ready: true, today: '2026-11-26',
  now: { state: 'someone', since: '2026-11-24 11:00', phones: 2, active: [EVIL, ODD] },
  nights: { total: 7, current: { month: '2026-11', nights: 7, stays: 2 }, busiest: '2026-11', busiest_nights: 7 },
  stays: [{ start: '2026-11-24 11:00', end: '', nights: 2, phones: 2, ongoing: true }],
  months: [{ month: '2026-11', nights: 7, stays: 2, data: true, days: days }],
  hours: { first: '2026-11-25', last: '2026-11-26', days: [
    { date: '2026-11-25', levels: '111111111111111111111111' }, { date: '2026-11-26', levels: 'eeeeeeeeee11111111111111' }] },
  gaps: [],
  devices: [
    { mac: 'AA:BB:CC:00:00:01', name: EVIL, owner: EVIL, base: ODD, link: 'wifi', setting: 'auto', class: 'guest', now: true, always: false,
      first: '2026-11-24 11:00', last: '2026-11-26 10:00' },
    { mac: 'AA:BB:CC:00:00:02', name: ODD, owner: ODD, base: EVIL, link: 'cable', setting: 'home', class: 'home', now: false, always: true,
      first: '2026-10-28 00:00', last: '2026-11-26 10:00' }],
  alerts: { arrived: false, empty: false, telegram: false }
};
var view = { extend: function(o) { return o; } };
var fs = { exec_direct: function() { return Promise.resolve(SUMMARY); } };
var ui = { showModal: function() {}, hideModal: function() {}, addNotification: function() {} };
var make = new Function('view', 'fs', 'ui', 'dom', 'E', document.getElementById('view-src').textContent);
var page = make(view, fs, ui, L.dom, E);
page.load().then(function(d) { document.getElementById('mount').appendChild(page.render(d)); window.lwpDone = true; });
</script>
EOF
} >"$SCRATCH/page.html"

ab open "file://$SCRATCH/page.html" >/dev/null
for _ in $(seq 40); do
    [ "$(js 'window.lwpDone === true')" = true ] && break
    sleep 0.25
done
expect "the page rendered" "$(js 'window.lwpDone === true')" true
sleep 1 # an <img src=x onerror=...> fires on the failed load, a moment after it is inserted

expect "no script of a name ran" "$(js 'window.lwpXss === undefined')" true
expect "no element came out of a name" "$(js 'document.querySelectorAll(".lwp img, .lwp b").length === 0')" true
# R117: the owner's name is the value of the field of the device, the other name its placeholder
expect "the name field holds the hostile name as text" \
    "$(js 'document.querySelector(".lwp-dev[data-mac=\"AA:BB:CC:00:00:01\"] input[data-lw=name]").value === EVIL')" true
expect "and the name with tags, an entity and quotes as text" \
    "$(js 'document.querySelector(".lwp-dev[data-mac=\"AA:BB:CC:00:00:02\"] input[data-lw=name]").value === ODD')" true
expect "the placeholders are text too" \
    "$(js 'document.querySelector(".lwp-dev[data-mac=\"AA:BB:CC:00:00:01\"] input[data-lw=name]").placeholder === ODD && document.querySelector(".lwp-dev[data-mac=\"AA:BB:CC:00:00:02\"] input[data-lw=name]").placeholder === EVIL')" true
expect "the class selects name the devices as text" \
    "$(js 'document.querySelector(".lwp-dev[data-mac=\"AA:BB:CC:00:00:01\"] select").getAttribute("aria-label") === "Class of " + EVIL')" true
expect "the Now card names the devices as text" \
    "$(js 'document.querySelector("[data-lw=card-now] .lwp-s").textContent.includes(EVIL + ", " + ODD)')" true
expect "the figures are there (the page did not fail on the way)" \
    "$(js 'document.querySelectorAll(".lwp-dev[data-mac]").length === 2 && document.querySelectorAll(".lwp-month").length === 1')" true
echo ok

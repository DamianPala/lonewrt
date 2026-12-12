#!/usr/bin/env bash
# The LuCI pictures of the README (not a test: it asserts nothing and is not in run.sh, which runs only
# [0-9][0-9]-*.sh): Status > Presence and Status > Internet, LuCI's dark mode (LW_SHOT_MODE=light for the light one),
# wide screen, with the real cascade.css of the rootfs in the harness of the look tests and with made-up data.
# Each picture is cropped to the page.
# Usage: shots-readme.sh OUTDIR     (writes luci-presence.png and luci-internet.png)
DARK=true
[ "${LW_SHOT_MODE:-dark}" != light ] || DARK=false
LWT_NAME=readme-shots
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"
# shellcheck source=tests/luci-browser/theme.bash
source "$(dirname "$0")/theme.bash"
OUT=${1:?usage: shots-readme.sh OUTDIR}
mkdir -p "$OUT"
OUT=$(cd "$OUT" && pwd)

# ---- Status > Internet: the page of internet.bash, 4G on, a balance and a speed test
open_page
theme_load
ab set viewport 820 900 >/dev/null
STATES="window.lwiRep['lw-balance-action state'] = lwbBase({ amount: '4.20', checked_at: '2027-02-24 07:00' }); window.lwiRep['lw-speedtest-action state'] = lwsBase()"
# the clock is 25 Feb 2027 08:00 (epoch 1803542400); the last restart was on 19 Feb at 20:41
mount_page "lwiBase(7, { now: 1803542400, now_local: '2027-02-25 08:00', check: { at: 1803542160, local: '2027-02-25 07:56', approx: false }, restart: { start: { at: 1803069660, local: '2027-02-19 20:41', approx: false }, uptime: 472740, cause: 'power', who: '' } })" "$STATES"
# the picture shows the link, the history and the balance; the speed test and the firmware text follow on the real page
js "document.documentElement.setAttribute('data-darkmode', '$DARK')" >/dev/null
js 'document.body.style.margin = "0"; document.getElementById("mount").style.padding = "12px 16px"; [].forEach.call(document.querySelectorAll("[data-lw=speedtest], [data-lw=firmware]"), function(e) { e.style.display = "none"; }); true' >/dev/null
ab screenshot '#mount' "$OUT/luci-internet.png" >/dev/null

# ---- Status > Presence: the real view with a made-up summary (the harness of 31-presence-look.sh)
VIEW=$FW/src/files/www/luci-static/resources/view/status/presence.js
{
    cat <<'EOF'
<!doctype html><meta charset="utf-8"><title>presence</title>
<style>
:root { --background-color-medium: rgb(255, 255, 255); --border-color-medium: rgb(200, 200, 200);
  --border-color-low: rgb(230, 230, 230); --text-color-highest: rgb(0, 0, 0); --text-color-high: rgb(60, 60, 60) }
body { background: var(--background-color-medium); margin: 0 }
#mount { padding: 12px 16px }
/* the picture shows the cards, the stays and the calendar; the hours, alerts, devices and CSV follow on the real page */
.lwp .lwp-sec:not([data-lw=stays]):not([data-lw=months]) { display: none }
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
/* a month: its length, the day ranges of stays and the single days of short visits; the days before FIRST have no
   data and the days after TODAY have not come */
var TODAY = '2027-02-25', FIRST = '2026-09-10';
function month(ym, len, stays, visits) {
  var days = [], nights = 0, n = stays.length + visits.length;
  for (var d = 1; d <= len; d++) {
    var key = ym + '-' + (d < 10 ? '0' : '') + d, s = 'empty';
    if (key < FIRST) s = 'nodata';
    else if (key > TODAY) s = 'future';
    stays.forEach(function(r) { if (d >= r[0] && d <= r[1]) s = 'stay'; });
    visits.forEach(function(v) { if (d === v) s = 'visit'; });
    days.push(s);
  }
  stays.forEach(function(r) { nights += r[1] - r[0]; });
  return { month: ym, nights: nights, stays: n, data: true, days: days };
}
function summary() {
  var months = [
    month('2026-09', 30, [[12, 15]], [28]),
    month('2026-10', 31, [[3, 6], [17, 20]], [31]),
    month('2026-11', 30, [[7, 9], [21, 24]], []),
    month('2026-12', 31, [[19, 27]], [5]),
    month('2027-01', 31, [[2, 4], [28, 30]], []),
    month('2027-02', 28, [[5, 8], [19, 23]], [2, 12])
  ];
  return {
    presence: 'on', ready: true, today: TODAY,
    now: { state: 'empty', since: '2027-02-23 10:00', phones: 0, active: [] },
    nights: { total: 33, current: { month: '2027-02', nights: 7, stays: 4 }, busiest: '2026-12', busiest_nights: 8 },
    stays: [
      { start: '2027-02-19 20:00', end: '2027-02-23 10:00', nights: 4, phones: 2, ongoing: false },
      { start: '2027-02-05 20:00', end: '2027-02-08 10:00', nights: 3, phones: 3, ongoing: false },
      { start: '2027-01-28 17:00', end: '2027-01-30 11:00', nights: 2, phones: 2, ongoing: false }],
    months: months,
    hours: { first: '', last: '', days: [] }, gaps: [], devices: [],
    alerts: { arrived: false, empty: false, telegram: true }
  };
}
var fs = { exec_direct: function(p, args) { return Promise.resolve(args[0] === 'summary' ? summary() : { ok: true }); } };
var ui = { showModal: function() {}, hideModal: function() {}, addNotification: function() {} };
var make = new Function('view', 'fs', 'ui', 'dom', 'E', document.getElementById('view-src').textContent);
var page = make({ extend: function(o) { return o; } }, fs, ui, L.dom, E);
page.load().then(function(d) { document.getElementById('mount').appendChild(page.render(d)); window.lwpDone = true; });
</script>
EOF
} >"$SCRATCH/presence.html"
ab open "file://$SCRATCH/presence.html" >/dev/null
wait_for 'window.lwpDone === true' || fail "the Presence page did not render"
theme_load
js "document.documentElement.setAttribute('data-darkmode', '$DARK')" >/dev/null
ab screenshot '#mount' "$OUT/luci-presence.png" >/dev/null
echo "ok: $OUT"

# Shared by the browser tests of the Overview widget Internet, Status > Internet and Network > Backup Wi-Fi
# (50-internet-widget.sh, 51-internet-page.sh, 52-internet-layout.sh, 60-backup-page.sh, 61-backup-click.sh,
# 62-backup-look.sh); sourced, not run. Builds one page that holds the real files
# (LW_LUCI_INT_DIR, to see a test fail on an old copy: lw/internet.js, lw/backup.js, view/status/internet.js,
# view/status/include/05_internet.js and view/network/backup-wifi.js), the real luci.js and cbi.js of the rootfs
# (dom.create, E, L.url), a stand-in `fs` whose answers the test sets, a stand-in `poll` that the test ticks, a
# stand-in `rpc` whose calls of the group `lw-wifi-backup` the test answers (lwbRep), and a stand-in `ui` that
# shows a dialog as ui.js does (the same `#modal_overlay`, the same Escape). Prints SKIP without agent-browser or
# the rootfs files (./fetch-deps.sh). All names, numbers and times are made up.
# shellcheck source=tests/build/lib.bash
source "$(dirname "${BASH_SOURCE[0]}")/../build/lib.bash"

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
RES=${LW_LUCI_INT_DIR:-$FW/src/files/www/luci-static/resources}

scratch "${LWT_NAME:-luci-int}"
SESSION=lwint-${LWT_NAME:-x}-$$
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
# q SELECTOR: the text of the first match; has SELECTOR: whether there is one
q() { js "(function(){ var e = document.querySelector('$1'); return e ? e.textContent : null; })()"; }
has() { js "document.querySelector('$1') !== null"; }

cp "$LUCIJS" "$SCRATCH/luci.js"
cp "$(dirname "$LUCIJS")/cbi.js" "$SCRATCH/cbi.js"
{
    cat <<'EOF'
<!doctype html><meta charset="utf-8"><title>internet</title>
<style>
/* what the bootstrap theme defines for its two modes (made-up values) */
:root { --background-color-medium: rgb(255, 255, 255); --border-color-medium: rgb(200, 200, 200);
  --text-color-highest: rgb(0, 0, 0); --text-color-high: rgb(60, 60, 60) }
:root[data-darkmode="true"] { --background-color-medium: rgb(43, 43, 43); --border-color-medium: rgb(70, 70, 70);
  --text-color-highest: rgb(250, 250, 250); --text-color-high: rgb(200, 200, 200) }
body { background: var(--background-color-medium); color: var(--text-color-highest); margin: 8px }
.table { display: table } .tr { display: table-row } .td { display: table-cell }
</style>
<body><div id="notes"></div><div id="mount"></div>
<script src="cbi.js"></script>
<script src="luci.js"></script>
<script>L = new LuCI({ base_url: '.', resource: '.', scriptname: '/cgi-bin/luci', pollinterval: 5 });</script>
<script type="text/plain" id="lib-src">
EOF
    cat "$RES/lw/internet.js"
    echo '</script><script type="text/plain" id="bal-src">'
    cat "$RES/lw/balance.js"
    echo '</script><script type="text/plain" id="spd-src">'
    cat "$RES/lw/speedtest.js"
    echo '</script><script type="text/plain" id="view-src">'
    cat "$RES/view/status/internet.js"
    echo '</script><script type="text/plain" id="widget-src">'
    cat "$RES/view/status/include/05_internet.js"
    echo '</script><script type="text/plain" id="bk-src">'
    if [ -f "$RES/lw/backup.js" ]; then cat "$RES/lw/backup.js"; else echo "return baseclass.extend({});"; fi
    echo '</script><script type="text/plain" id="bkpage-src">'
    if [ -f "$RES/view/network/backup-wifi.js" ]; then cat "$RES/view/network/backup-wifi.js"; else echo "var view = null; return view;"; fi
    cat <<'EOF'
</script>
<script>
var dom = L.dom;
/* ---- what the test sets ----
   lwiReply: an object (the answer of `state`), a function (returns a promise) or 'reject';
   lwiHold: true makes the next answer wait for lwiRelease() */
window.lwiReply = null; window.lwiCalls = []; window.lwiPolls = []; window.lwiRemoved = 0; window.lwiHold = false;
/* the other two programs, by "<program> <call>": lwiRep['lw-balance-action state'] and so on, each an object, a
   function (returns a promise) or 'reject'; a call nobody set up is refused. lwiRepHold: the key of a call
   whose answer waits for lwiRepRelease() */
window.lwiRep = {}; window.lwiRepHold = null; window.lwiReadOnly = false;
/* `session access` of the two sections: lwiAccess['<group>'] is true, false or 'reject' (the call fails); a group
   nobody set is allowed, and lwiReadOnly says no to every group. Every call is in lwiAccessCalls */
window.lwiAccess = {}; window.lwiAccessCalls = [];
/* the calls of the group lw-wifi-backup: lwbRep['read'] and so on, each an object, a function (gets the arguments,
   returns a promise or a value) or 'reject'; a call nobody set up is refused, as a session without the group is.
   lwbHold: the method whose next answer waits for lwbRelease(). Every call is in lwbCalls as "method [args]" */
window.lwbRep = {}; window.lwbCalls = []; window.lwbHold = null;
var rpc = { declare: function(spec) {
  if (spec.object === 'lw-wifi-backup') return function() {
    var args = [].slice.call(arguments), r = window.lwbRep[spec.method];
    window.lwbCalls.push(spec.method + ' ' + JSON.stringify(args));
    /* rpc.js takes LuCI's limit for a call when the call is made: lwbLimits has it, as "method limit" */
    (window.lwbLimits = window.lwbLimits || []).push(spec.method + ' ' + L.env.rpctimeout);
    function answer() {
      if (r === undefined || r === 'reject') return Promise.reject(new Error('refused'));
      if (typeof r === 'function') return Promise.resolve(r.apply(null, args));
      return Promise.resolve(JSON.parse(JSON.stringify(r)));
    }
    if (window.lwbHold === spec.method) {
      window.lwbHold = null;
      return new Promise(function(res, rej) { window.lwbRelease = function() { answer().then(res, rej); }; });
    }
    return answer();
  };
  return function(scope, object, fn) {
  window.lwiAccessCalls.push([spec.object, spec.method, scope, object, fn].join(' '));
  var v = window.lwiReadOnly ? false : window.lwiAccess[object];
  if (v === 'reject') return Promise.reject(new Error('refused'));
  return Promise.resolve(v === undefined ? true : v);
}; } };
/* ui.js: showModal(title, children, ...classes) fills the one dialog of the overlay, hideModal takes it away,
   and Escape on the overlay clicks the first `.right > button` (cancelModal). The overlay is made at the first
   dialog, so that the pages that never show one have no `.modal` in them */
window.lwNotes = [];
function lwOverlay() {
  var ov = document.getElementById('modal_overlay');
  if (ov) return ov;
  ov = E('div', { 'id': 'modal_overlay', 'tabindex': '-1' }, [E('div', { 'class': 'modal', 'role': 'dialog', 'aria-modal': 'true' })]);
  ov.addEventListener('keydown', function(ev) {
    if (ev.key === 'Escape') { var b = this.querySelector('.right > button, .right > .btn, .button-row > .btn'); if (b) b.click(); }
  });
  document.body.appendChild(ov);
  return ov;
}
var ui = {
  showModal: function(title, children) {
    var ov = lwOverlay(), dlg = ov.firstElementChild;
    dlg.setAttribute('class', 'modal');
    for (var i = 2; i < arguments.length; i++) dlg.classList.add(arguments[i]);
    L.dom.content(dlg, L.dom.create('h4', {}, title));
    L.dom.append(dlg, children);
    document.body.classList.add('modal-overlay-active');
    ov.scrollTop = 0; ov.focus();
    return dlg;
  },
  hideModal: function() { document.body.classList.remove('modal-overlay-active'); lwOverlay().blur(); },
  addNotification: function(title, msg) { window.lwNotes.push(msg.textContent); document.getElementById('notes').appendChild(E('div', { 'class': 'alert-message danger' }, [msg])); return msg; }
};

var fs = { exec_direct: function(prog, args, type) {
  window.lwiCalls.push(prog + ' ' + args.join(' ') + ' ' + type);
  var key = prog.split('/').pop() + ' ' + args[0], other = (prog.indexOf('lw-internet-action') < 0);
  var r = other ? window.lwiRep[key] : window.lwiReply;
  if (other && r === undefined) r = 'reject';
  function answer() {
    if (r === 'reject') return Promise.reject(new Error('refused'));
    if (typeof r === 'function') return r();
    return Promise.resolve(JSON.parse(JSON.stringify(r === undefined ? null : r)));
  }
  if (other && window.lwiRepHold === key) {
    window.lwiRepHold = null;
    return new Promise(function(res, rej) { window.lwiRepRelease = function() { answer().then(res, rej); }; });
  }
  if (!other && window.lwiHold) {
    window.lwiHold = false;
    return new Promise(function(res, rej) { window.lwiRelease = function() { answer().then(res, rej); }; });
  }
  return answer();
} };
var poll = {
  add: function(fn, s) { window.lwiPolls.push({ fn: fn, s: s }); },
  remove: function(fn) { window.lwiRemoved++; window.lwiPolls = window.lwiPolls.filter(function(p) { return p.fn !== fn; }); }
};
window.lwiTick = function() { var ps = window.lwiPolls.slice(); window.lwiTicked = false; Promise.all(ps.map(function(p) { return p.fn(); })).then(function() { window.lwiTicked = true; }); return ps.length; };
window.addEventListener('unhandledrejection', function(e) {
  var why = String(e.reason && e.reason.stack || e.reason);
  if (why.indexOf('luci.js') < 0) window.lwiUnhandled = why;
});
var baseclass = { extend: function(o) { return o; } };
var view = baseclass;
var lwi = new Function('baseclass', 'fs', 'E', document.getElementById('lib-src').textContent)(baseclass, fs, E);
var lwb = new Function('baseclass', 'fs', 'rpc', 'lwi', 'E', document.getElementById('bal-src').textContent)(baseclass, fs, rpc, lwi, E);
var lws = new Function('baseclass', 'fs', 'rpc', 'lwi', 'E', document.getElementById('spd-src').textContent)(baseclass, fs, rpc, lwi, E);
var lwbk = new Function('baseclass', 'rpc', 'ui', 'E', document.getElementById('bk-src').textContent)(baseclass, rpc, ui, E);
var viewMake = new Function('view', 'dom', 'poll', 'lwi', 'lwb', 'lws', 'lwbk', 'E', document.getElementById('view-src').textContent);
var bkViewMake = new Function('view', 'dom', 'poll', 'ui', 'lwi', 'lwbk', 'E', document.getElementById('bkpage-src').textContent);
var widgetMake = new Function('baseclass', 'lwi', 'E', document.getElementById('widget-src').textContent);

/* the page: a new view with the reply as it is now */
window.lwiMountPage = function() {
  document.getElementById('mount').textContent = '';
  window.lwiPolls = []; window.lwiCalls = []; window.lwbCalls = []; window.lwiAccessCalls = []; window.lwiDone = false;
  var page = viewMake(view, dom, poll, lwi, lwb, lws, lwbk, E);
  page.load().then(function(d) { window.lwiPage = page; document.getElementById('mount').appendChild(page.render(d)); window.lwiDone = true; });
  return true;
};
/* the page Network > Backup Wi-Fi: a new view with the replies as they are now; the dialog and the notes are cleared */
window.lwbMountPage = function() {
  document.getElementById('mount').textContent = ''; document.getElementById('notes').textContent = ''; window.lwNotes = [];
  document.body.classList.remove('modal-overlay-active'); var ov = document.getElementById('modal_overlay'); if (ov) ov.remove();
  window.lwiPolls = []; window.lwiCalls = []; window.lwbCalls = []; window.lwiAccessCalls = []; window.lwiDone = false;
  var page = bkViewMake(view, dom, poll, ui, lwi, lwbk, E);
  page.load().then(function(d) { window.lwiPage = page; document.getElementById('mount').appendChild(page.render(d)); window.lwiDone = true; });
  return true;
};
/* the widget: a new one; lwiWidgetTick() is one 5-second cycle of Overview (load, then render in place) */
window.lwiMountWidget = function() {
  document.getElementById('mount').textContent = '';
  window.lwiCalls = []; window.lwiDone = false; window.lwiWidgetLoad = 'pending';
  window.lwiWidget = widgetMake(baseclass, lwi, E);
  window.lwiWidgetTick();
  return true;
};
window.lwiWidgetTick = function() {
  window.lwiDone = false;
  var w = window.lwiWidget, p;
  try { p = w.load(); } catch (e) { window.lwiWidgetLoad = 'threw'; return; }
  p.then(function(d) {
    window.lwiWidgetLoad = 'resolved';
    var node = w.render(d);
    var mount = document.getElementById('mount');
    mount.textContent = '';
    if (node) mount.appendChild(node);
    window.lwiDone = true;
  }, function() { window.lwiWidgetLoad = 'rejected'; });
};
/* a state reply as the program gives it (row 1 to 7 of R110); `o` overrides top-level keys */
window.lwiBase = function(row, o) {
  /* R148: `data_off` is the program's flag, false unless a test says data is off by SMS */
  var r = Object.assign({ ok: true, code: 'state', row: row, now: 1800000000, now_local: '2027-01-15 08:00', clock: true, data_off: false,
    network: 'LTE', since: { at: 0, local: '', approx: false }, sim_pin: false,
    check: { at: 1799999800, local: '2027-01-15 07:56', approx: false },
    net: '4G+', bands: 'B3+B1', signal: 'good', rsrp: '-95', sinr: '12', ping: '41',
    repair: { active: false }, slow_cell: { active: false, band: 0, until: { at: 0, local: '', approx: false } },
    outage: { state: 'none', start: { at: 0, local: '', approx: false }, dur: 0, dur_approx: false, restarts: null },
    restart: { start: { at: 1799990000, local: '2027-01-15 05:13', approx: false }, uptime: 9999, cause: 'power', who: '' },
    firmware: { version: '0.10.0', profile: 'mine', built: '2026-12-04', openwrt: '25.12.6', tailscale_image: false, tailscale: '' }
  }, o || {});
  /* R126, R131g: cellular online on LTE (the program's `lte_online`): row 7, or the EDGE row with radio lte; the test sets it otherwise */
  if (r.lte_online === undefined) r.lte_online = (row === 7 || (row === 4 && r.radio === 'lte'));
  return r;
};
/* the state of lw-balance-action (L2): `o` overrides keys */
window.lwbBase = function(o) {
  return Object.assign({ ok: true, code: 'ok', retry_after: 0, preset: 'available', mccmnc: '29702', amount: '12.38', currency: 'EUR',
    checked_at: '2027-01-15 07:00', channel: '', active: false, answered: false, chat_requested: false, remaining: 0, weekly: false }, o || {});
};
/* the state of lw-speedtest-action: `o` overrides keys; lwsOk is a good result of today */
window.lwsBase = function(o) {
  return Object.assign({ ok: true, code: 'state', available: true, reason: '', running: false, by: '' }, o || {});
};
window.lwsOk = function(o) {
  return Object.assign({ status: 'ok', at: '2027-01-15 07:30', today: true, download: 62, upload: 18, ping: 38, jitter: 4, distance: 12,
    used_mb: 320, server: 'Example ISP, Exampletown', reason: '', net_ping: '' }, o || {});
};
/* how many calls (of the log) name this text */
window.lwiCount = function(sub) { return window.lwiCalls.filter(function(c) { return c.indexOf(sub) >= 0; }).length; };
window.lwiSince = function(local, approx) { return { at: 1799999000, local: local, approx: !!approx }; };

/* ---- the router of the group lw-wifi-backup, as far as the page can tell ----
   lwbHex(name): the hex of a name's UTF-8 bytes; lwbN(name, kind, outcome): a network of the list ('psk' or 'open');
   lwbFake({list, ...}) installs answers for read, add, remove, move, scan, now, back and test that keep a list as the
   router does (up to 5, no repeated name, the order of move), and returns the state `R`, which the test changes:
   R.click (the click's file), R.trying, R.scanReply (an object or 'reject'), R.nowReply (a click) and
   R.nowConfirmReply (a click with `confirm`), R.backReply, R.testReply, R.manual, R.leaving, R.back and R.testJob (the
   records of `read`), R.failWrites (the next n writes answer write-failed), R.unreadable (read answers
   list-unreadable), R.log (every write, by name and fields), R.editError (the word the next `edit` refuses with) */
window.lwbHex = function(s) { return [].map.call(new TextEncoder().encode(s), function(b) { return (b < 16 ? '0' : '') + b.toString(16); }).join(''); };
window.lwbName = function(h) { var b = new Uint8Array(h.length / 2); for (var i = 0; i < b.length; i++) b[i] = parseInt(h.substr(i * 2, 2), 16); return new TextDecoder().decode(b); };
window.lwbN = function(name, kind, outcome) {
  return { name: name, ssid_hex: window.lwbHex(name), security: kind === 'open' ? 'open' : 'psk', password: kind === 'open' ? 'none' : 'saved', outcome: outcome || 'Not tried yet' };
};
window.lwbFake = function(init) {
  var R = Object.assign({ list: [], click: { state: 'none', result: '', at: 0 }, trying: false, scanReply: 'reject', nowReply: { ok: true, result: 'started' },
    nowConfirmReply: { ok: true, result: 'started' }, backReply: { ok: true, result: 'left' }, testReply: { ok: true, result: 'started' },
    manual: false, leaving: false, back: { state: 'none', result: '', ssid_hex: '', at: 0 }, testJob: { state: 'none', result: '', ssid_hex: '', at: 0 },
    failWrites: 0, unreadable: false, log: [] }, init || {});
  function wfail() { if (R.failWrites > 0) { R.failWrites--; return true; } return false; }
  window.lwbRep.read = function() {
    if (R.unreadable) return { ok: false, error: 'list-unreadable' };
    return { ok: true, readable: true, trying: R.trying, click: R.click, networks: JSON.parse(JSON.stringify(R.list)),
      manual: R.manual, leaving: R.leaving, back: R.back, test: R.testJob };
  };
  window.lwbRep.add = function(h, sec, pwh) {
    R.log.push('add ' + h + ' ' + sec + ' ' + pwh);
    if (wfail()) return { ok: false, error: 'write-failed' };
    if (R.list.length >= 5) return { ok: false, error: 'list-full' };
    if (R.list.some(function(n) { return n.ssid_hex === h; })) return { ok: false, error: 'duplicate-name' };
    R.list.push({ name: window.lwbName(h), ssid_hex: h, security: sec, password: sec === 'open' ? 'none' : 'saved', outcome: 'Not tried yet' });
    return { ok: true };
  };
  /* R118f: the password of a network with a password changes in its place and its outcome goes back to Not tried yet; the
     refusals are the router's words: R.editError makes the next edit answer that word, as does a name that is gone
     (not-found) or an open network (open-network) */
  window.lwbRep.edit = function(h, pwh) {
    R.log.push('edit ' + h + ' ' + pwh);
    if (wfail()) return { ok: false, error: 'write-failed' };
    if (R.editError) { var w = R.editError; R.editError = null; return { ok: false, error: w }; }
    var n = R.list.filter(function(x) { return x.ssid_hex === h; })[0];
    if (!n) return { ok: false, error: 'not-found' };
    if (n.password === 'none') return { ok: false, error: 'open-network' };
    n.outcome = 'Not tried yet';
    return { ok: true };
  };
  window.lwbRep.remove = function(h) {
    R.log.push('remove ' + h);
    if (wfail()) return { ok: false, error: 'write-failed' };
    R.list = R.list.filter(function(n) { return n.ssid_hex !== h; });
    return { ok: true };
  };
  window.lwbRep.move = function(h, dir) {
    R.log.push('move ' + h + ' ' + dir);
    if (wfail()) return { ok: false, error: 'write-failed' };
    var i = R.list.findIndex(function(n) { return n.ssid_hex === h; }), j = dir === 'up' ? i - 1 : i + 1;
    if (i >= 0 && j >= 0 && j < R.list.length) { var t = R.list[i]; R.list[i] = R.list[j]; R.list[j] = t; }
    return { ok: true };
  };
  window.lwbRep.scan = function() { R.log.push('scan'); if (R.scanReply === 'reject') return Promise.reject(new Error('refused')); return JSON.parse(JSON.stringify(R.scanReply)); };
  window.lwbRep.now = function(confirm) { R.log.push(confirm ? 'now confirm' : 'now'); return JSON.parse(JSON.stringify(confirm ? R.nowConfirmReply : R.nowReply)); };
  window.lwbRep.back = function() { R.log.push('back'); return JSON.parse(JSON.stringify(R.backReply)); };
  window.lwbRep.test = function(h) { R.log.push('test ' + h); return JSON.parse(JSON.stringify(R.testReply)); };
  window.lwbR = R;
  return true;
};
/* a network of a scan's reply: SIGNAL is the dBm, or one of the words the router still sends beside it (Good -55,
   Fair -72, Weak -85); the quality is iwinfo's dBm + 110 held between 0 and 70 */
window.lwbS = function(name, signal, security) {
  var dbm = typeof signal === 'number' ? signal : ({ Good: -55, Fair: -72, Weak: -85 })[signal];
  return { ssid_hex: window.lwbHex(name), name: name, dbm: dbm, quality: Math.max(0, Math.min(70, dbm + 110)),
    signal: dbm >= -65 ? 'Good' : dbm >= -80 ? 'Fair' : 'Weak', security: security, saved: false };
};
</script>
EOF
} >"$SCRATCH/page.html"

open_page() {
    ab open "file://$SCRATCH/page.html" >/dev/null
    wait_for 'typeof window.lwiMountPage === "function"' || fail "the harness did not load"
}
# mount_page REPLY-JS [EXTRA-JS]: the page with this answer to `state`
mount_page() {
    js "window.lwiReply = $1; ${2:-}; window.lwiMountPage()" >/dev/null
    wait_for 'window.lwiDone === true' || fail "the page did not render with $1"
}
mount_widget() {
    js "window.lwiReply = $1; ${2:-}; window.lwiMountWidget()" >/dev/null
    wait_for 'window.lwiDone === true' || fail "the widget did not render with $1"
}
# widget_tick REPLY-JS: one cycle of Overview with this answer
widget_tick() {
    js "window.lwiReply = $1; window.lwiWidgetTick()" >/dev/null
    wait_for 'window.lwiDone === true || window.lwiWidgetLoad === "rejected"' || fail "the widget did not finish a cycle with $1"
}
# mount_backup REPLY-JS [EXTRA-JS]: the page Network > Backup Wi-Fi with this answer to `state` of lw-internet-action
# (lwbRep has the answers of the plugin, set by EXTRA-JS)
mount_backup() {
    js "window.lwiReply = $1; ${2:-}; window.lwbMountPage()" >/dev/null
    wait_for 'window.lwiDone === true' || fail "the backup page did not render with $1"
}
# tick_page: one poll of the page, finished
tick_page() {
    js 'window.lwiTick()' >/dev/null
    wait_for 'window.lwiTicked === true' || fail "the poll did not finish"
}

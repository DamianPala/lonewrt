# Shared by the browser tests of Status > Tailscale (40-tailscale.sh, 45-tailscale-layout.sh); sourced, not run.
# Builds one page that holds the real view file (LW_LUCI_TS_VIEW, to see a test fail on an old copy), the
# real luci.js and cbi.js of the rootfs (dom.create, E, hasViewPermission), a stand-in `fs` whose answers the
# test sets, a stand-in `poll` that the test ticks, and the dialog code of LuCI's own ui.js (showModal,
# hideModal, cancelModal: copied as they are, and checked against the rootfs's ui.js below, so Escape and focus
# are what LuCI does). Prints SKIP without agent-browser or the rootfs files (./fetch-deps.sh).
# All names, addresses and links are made up.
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
UIJS=$(dirname "$LUCIJS")/ui.js
VIEW=${LW_LUCI_TS_VIEW:-$FW/src/files-tailscale/www/luci-static/resources/view/status/tailscale.js}

# the dialog code the harness copies from LuCI: it must be in the rootfs's ui.js exactly (minified, so the one
# line break after `if(btn)` is taken out first)
ui_flat=$(tr -d '\n' <"$UIJS")
for code in \
    "showModal(title,children,...classes){const dlg=modalDiv.firstElementChild;dlg.setAttribute('class','modal');dlg.classList.add(...classes);dom.content(dlg,dom.create('h4',{},title));dom.append(dlg,children);document.body.classList.add('modal-overlay-active');modalDiv.scrollTop=0;modalDiv.focus();return dlg;}" \
    "hideModal(){document.body.classList.remove('modal-overlay-active');modalDiv.blur();}" \
    "cancelModal(ev){if(ev.key=='Escape'){const btn=modalDiv.querySelector('.right > button, .right > .btn, .button-row > .btn');if(btn)btn.click();}}" \
    "modalDiv=document.body.appendChild(dom.create('div',{id:'modal_overlay',tabindex:-1,keydown:this.cancelModal},[dom.create('div',{class:'modal',role:'dialog','aria-modal':true})]));"; do
    case $ui_flat in
        *"$code"*) ;;
        *) fail "the dialog code the harness copies is not in $UIJS any more: $code" ;;
    esac
done

scratch "${LWT_NAME:-luci-ts}"
SESSION=lwts-${LWT_NAME:-x}-$$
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
<!doctype html><meta charset="utf-8"><title>tailscale</title>
<style>
/* what the bootstrap theme defines for its two modes (made-up values) and the dialog's overlay */
:root { --background-color-medium: rgb(255, 255, 255); --border-color-medium: rgb(200, 200, 200);
  --text-color-highest: rgb(0, 0, 0); --text-color-high: rgb(60, 60, 60) }
:root[data-darkmode="true"] { --background-color-medium: rgb(43, 43, 43); --border-color-medium: rgb(70, 70, 70);
  --text-color-highest: rgb(250, 250, 250); --text-color-high: rgb(200, 200, 200) }
body { background: var(--background-color-medium); color: var(--text-color-highest); margin: 8px }
#modal_overlay { display: none; position: fixed; left: 0; top: 0; right: 0; bottom: 0; background: rgba(0, 0, 0, .4); z-index: 10 }
body.modal-overlay-active #modal_overlay { display: block }
#modal_overlay .modal { background: var(--background-color-medium); margin: 40px auto; max-width: 420px; padding: 12px }
.table { display: table } .tr { display: table-row } .td { display: table-cell }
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
/* ---- the dialog: LuCI's own code (checked against ui.js by the test) ---- */
var dom = L.dom;
var ui = {
  cancelModal: function(ev) { if (ev.key == 'Escape') { var btn = modalDiv.querySelector('.right > button, .right > .btn, .button-row > .btn'); if (btn) btn.click(); } },
  showModal: function(title, children, ...classes) { const dlg = modalDiv.firstElementChild; dlg.setAttribute('class', 'modal'); dlg.classList.add(...classes); dom.content(dlg, dom.create('h4', {}, title)); dom.append(dlg, children); document.body.classList.add('modal-overlay-active'); modalDiv.scrollTop = 0; modalDiv.focus(); return dlg; },
  hideModal: function() { document.body.classList.remove('modal-overlay-active'); modalDiv.blur(); },
  addNotification: function(title, children, cls) { window.lwtNotes.push({ title: title, text: children.textContent, kids: children.children.length, cls: cls }); }
};
var modalDiv = document.body.appendChild(dom.create('div', { id: 'modal_overlay', tabindex: -1, keydown: ui.cancelModal }, [dom.create('div', { class: 'modal', role: 'dialog', 'aria-modal': true })]));

/* ---- what the test sets ----
   lwtReplies.state / link / signout: an object (the answer), a function (returns a promise), or 'reject';
   lwtHold: the name of a call whose answer waits for lwtRelease(value) */
window.lwtReplies = {}; window.lwtCalls = []; window.lwtNotes = []; window.lwtPolls = []; window.lwtRemoved = 0; window.lwtHold = null;
var fs = { exec_direct: function(prog, args, type) {
  var name = args[0];
  window.lwtCalls.push(prog + ' ' + args.join(' ') + ' ' + type);
  var r = window.lwtReplies[name];
  function answer() {
    if (r === 'reject') return Promise.reject(new Error('refused'));
    if (typeof r === 'function') return r();
    return Promise.resolve(JSON.parse(JSON.stringify(r === undefined ? null : r)));
  }
  if (window.lwtHold === name) {
    window.lwtHold = null;
    return new Promise(function(res, rej) { window.lwtRelease = function() { answer().then(res, rej); }; });
  }
  return answer();
} };
var poll = {
  add: function(fn, s) { window.lwtPolls.push({ fn: fn, s: s }); },
  remove: function(fn) { window.lwtRemoved++; window.lwtPolls = window.lwtPolls.filter(function(p) { return p.fn !== fn; }); }
};
window.lwtTick = function() { var ps = window.lwtPolls.slice(); window.lwtTicked = false; Promise.all(ps.map(function(p) { return p.fn(); })).then(function() { window.lwtTicked = true; }); return ps.length; };
window.lwtCopied = null;
Object.defineProperty(navigator, 'clipboard', { configurable: true, value: { writeText: function(t) {
  if (window.lwtCopyFails) return Promise.reject(new Error('denied'));
  window.lwtCopied = t; return Promise.resolve();
} } });
L.hasViewPermission = function() { return window.lwtReadOnly ? false : null; };
window.addEventListener('unhandledrejection', function(e) {
  var why = String(e.reason && e.reason.stack || e.reason);
  if (why.indexOf('luci.js') < 0) window.lwtUnhandled = why;
});

/* lwtMount(): a new view with the replies as they are now; the page's state is that of the view alone */
var make = new Function('view', 'fs', 'ui', 'dom', 'E', 'poll', document.getElementById('view-src').textContent);
window.lwtMount = function() {
  document.getElementById('mount').textContent = '';
  window.lwtPolls = []; window.lwtCalls = []; window.lwtNotes = []; window.lwtDone = false;
  var page = make({ extend: function(o) { return o; } }, fs, ui, dom, E, poll);
  page.load().then(function(d) { window.lwtPage = page; document.getElementById('mount').appendChild(page.render(d)); window.lwtDone = true; });
  return true;
};
/* a state reply as the program gives it */
window.lwtAdded = function(o) {
  return Object.assign({ ok: true, code: 'added', name: 'rtr', ip: '100.64.0.5', account: 'owner@example.com', expiry: '2027-05-21T12:00:00Z',
    expiry_off: false, now: 1800000000, path: 'lan', lan_ip: '192.168.5.1' }, o || {});
};
</script>
EOF
} >"$SCRATCH/page.html"

# mount STATE-JSON [EXTRA-JS]: the page with this answer to `state` (and the other replies as they were)
open_page() {
    ab open "file://$SCRATCH/page.html" >/dev/null
    wait_for 'typeof window.lwtMount === "function"' || fail "the harness did not load"
}
mount() {
    js "window.lwtReplies.state = $1; ${2:-}; window.lwtMount()" >/dev/null
    wait_for 'window.lwtDone === true' || fail "the page did not render with $1"
}

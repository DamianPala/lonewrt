# Shared by the browser tests of the Log History tab (50-loghistory.sh, 55-loghistory-layout.sh); sourced, not run. It uses
# the page of tailscale.bash (the real luci.js and cbi.js of the rootfs, a stand-in `fs` whose answers the test sets, the
# dialog code of ui.js, and a view file that LW_LUCI_LH_VIEW can point at another copy of) and adds what the downloads need:
# real gzip and tar.gz bytes made by the host, a recorder of the link that the page clicks, and `lhServe`, which makes the
# program answer a download with a file and the next `info` with the size the router announced.
# shellcheck shell=bash disable=SC2034  # the files are read by the tests that source this file
LW_LUCI_TS_VIEW=${LW_LUCI_LH_VIEW:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/src/files/www/luci-static/resources/view/status/loghistory.js}
# shellcheck source=tests/luci-browser/tailscale.bash
source "$(dirname "${BASH_SOURCE[0]}")/tailscale.bash"

# the files of the router, made by the host: a log history (gzip), a bundle and an SMS archive (tar.gz), a gzip that is no tar
LHB64_LOG=$(printf 'Sat Dec  5 10:00:00 2026 daemon.notice lw-x: line 1\n' | gzip -c | base64 -w0)
mkdir -p "$SCRATCH/tarsrc/bundle"
head -c 3000 /dev/zero | tr '\0' 'a' >"$SCRATCH/tarsrc/bundle/CONTENTS.txt"
LHB64_TAR=$(tar -cf - -C "$SCRATCH/tarsrc" bundle | gzip -c | base64 -w0)
LHB64_NOTAR=$(head -c 3000 /dev/zero | tr '\0' 'b' | gzip -c | base64 -w0)

# open_lh: the page, and then the helpers of the downloads in it
open_lh() {
    open_page
    js "window.lhBlob = function(b64, type) { var s = atob(b64), a = new Uint8Array(s.length); for (var i = 0; i < s.length; i++) a[i] = s.charCodeAt(i); return new Blob([a], { type: type || 'application/octet-stream' }); };
window.lhClicks = []; window.lhUrls = [];
HTMLAnchorElement.prototype.click = function() { window.lhClicks.push({ name: this.getAttribute('download'), hidden: this.hasAttribute('hidden'), style: this.getAttribute('style'), blob: /^blob:/.test(this.href), inbody: document.body.contains(this) }); };
var _cou = window.URL.createObjectURL; window.URL.createObjectURL = function(b) { window.lhUrls.push({ size: b.size, type: b.type }); return _cou.call(window.URL, b); };
window.lhInfo = function(o) {
  return Object.assign({ ok: true, host: 'My-Router-1', date: '20261205',
    logs: { pieces: 3, bytes: 2726297, damaged: 0, oldest: '2026-11-03 08:10' }, sms: { files: 3, last: '2026-12-05 04:10' },
    last: { kind: '', bytes: 0, damaged: 0, error: '' } }, o || {});
};
/* lhServe(kind, blob, last, base): the program answers the download KIND with BLOB; the next info call (the one after the
   download) says what the router announced: the size of BLOB, unless LAST says otherwise */
window.lhServe = function(kind, blob, last, base) {
  var served = false, info = window.lhInfo(base);
  window.lwtReplies.info = function() {
    var o = JSON.parse(JSON.stringify(info));
    if (served) o.last = Object.assign({ kind: kind, bytes: blob ? blob.size : 0, damaged: 0, error: '' }, last || {});
    return Promise.resolve(o);
  };
  window.lwtReplies[kind] = function() { served = true; return Promise.resolve(blob); };
};
true" >/dev/null || fail "the helpers of the downloads did not load"
}

# mountlh INFO-JS [EXTRA-JS]: the page with this answer to `info`
mountlh() {
    js "window.lwtReplies.info = $1; ${2:-}; window.lwtMount()" >/dev/null
    wait_for 'window.lwtDone === true' || fail "the page did not render with $1"
}

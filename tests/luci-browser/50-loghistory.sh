#!/usr/bin/env bash
# The view of the tab Log History (SPEC R116 to R116c, R109a, R109c, R89a, D396, D401) in a headless browser, with the real
# luci.js and cbi.js, a stand-in `fs` and real gzip and tar.gz files made by the host: the three sections with the texts of the
# spec, the empty states, the damaged-pieces line; a download says `Download started` only for a non-empty file of the size the
# router announced and in the format of its name (gzip magic; a tar header in the bundle and the SMS archive), and
# `The download failed. Try again.` for an empty reply, a short one, a wrong format, an announcement that does not match, a
# refusal by the router and an info that cannot be read; the link is hidden, clicked once, with the file name of R116 made from
# the sanitised HOSTNAME; a hostile answer stays text; a read-only session cannot start a download. LW_LUCI_LH_VIEW points at
# another copy of the view, to see the test fail on it.
LWT_NAME=lh-states
# shellcheck source=tests/luci-browser/loghistory.bash
source "$(dirname "$0")/loghistory.bash"

open_lh

# --- the page with everything there (R116, R116a to R116c) -----------------------------------------------------------------
mountlh 'lhInfo()'
expect "the title" "$(q '.lwh h2')" "Log History"
expect "the sentence under it" "$(q '[data-lw=lede]')" "Download system logs, a support bundle or an SMS archive."
expect "three sections in order" "$(js '[].map.call(document.querySelectorAll(".lwh h3"), function(h) { return h.textContent; }).join("|")')" "System logs|Support bundle|SMS archive"
expect "the warning of the logs" "$(q '[data-lw=logs-warn]')" "May contain device names and network addresses. Don't post this file publicly."
expect "the oldest entry, a day in the past" "$(js 'document.querySelector("[data-lw=logs] .table .tr").textContent')" "Oldest saved entry3 Nov at 08:10"
expect "the button with the size" "$(q '[data-lw=dl-logs]')" "Download log history (2.6 MB)"
expect "what the bundle holds" "$(js 'document.querySelector("[data-lw=bundle] .lwh-lede").textContent')" "Firmware version, connection history and logs, for whoever helps you with a problem."
expect "who must not see the bundle" "$(q '[data-lw=bundle-warn]')" "Includes system logs that may identify devices. Share privately with support."
expect "the bundle button" "$(q '[data-lw=dl-bundle]')" "Download support bundle"
expect "the last SMS dump, today" "$(js 'document.querySelector("[data-lw=sms] .table .tr").textContent')" "Last savedtoday at 04:10"
expect "who must not see the SMS archive" "$(q '[data-lw=sms-warn]')" "Contains private messages and sender numbers. Don't post this file publicly."
expect "the SMS button" "$(q '[data-lw=dl-sms]')" "Download SMS archive"
expect "all three are neutral buttons, 44 pixels high, enabled" "$(js '[].every.call(document.querySelectorAll("[data-lw^=dl-]"), function(b) { return b.className === "btn cbi-button cbi-button-neutral" && !b.disabled && b.getBoundingClientRect().height >= 44; })')" true
expect "no damaged line, no status text" "$(js 'document.querySelectorAll("[data-lw=damaged]").length + "|" + [].map.call(document.querySelectorAll(".lwh-status"), function(s) { return s.textContent; }).join("")')" "0|"
expect "the status regions are live" "$(js '[].every.call(document.querySelectorAll(".lwh-status"), function(s) { return s.getAttribute("role") === "status"; })')" true
expect "no footer of a form" "$(js 'document.querySelectorAll(".cbi-page-actions, .cbi-button-save").length')" 0
expect "no inline style" "$(js 'document.querySelectorAll(".lwh [style]").length')" 0
expect "nothing but the state was asked for" "$(js 'window.lwtCalls.join()')" "/usr/libexec/lw-loghistory-action info json"
expect "no download before the click" "$(js 'window.lhClicks.length')" 0
# the dates: yesterday, an older year, a time in another form
mountlh 'lhInfo({ logs: { pieces: 1, bytes: 900, damaged: 0, oldest: "2026-12-04 23:59" }, sms: { files: 1, last: "2025-12-31 04:10" } })'
expect "yesterday" "$(js 'document.querySelector("[data-lw=logs] .table .tr").textContent')" "Oldest saved entryyesterday at 23:59"
expect "an older year carries the year" "$(js 'document.querySelector("[data-lw=sms] .table .tr").textContent')" "Last saved31 Dec 2025 at 04:10"
expect "a small size" "$(q '[data-lw=dl-logs]')" "Download log history (900 B)"
mountlh 'lhInfo({ logs: { pieces: 1, bytes: 51200, damaged: 0, oldest: "" } })'
expect "no time: no row" "$(js 'document.querySelectorAll("[data-lw=logs] .table").length')" 0
expect "a size in KB" "$(q '[data-lw=dl-logs]')" "Download log history (50 KB)"

# --- the empty states (R116a, R116c) ----------------------------------------------------------------------------------------------
mountlh 'lhInfo({ logs: { pieces: 0, bytes: 4000, damaged: 0, oldest: "2026-12-05 09:00" }, sms: { files: 0, last: "" } })'
expect "no pieces: the sentence" "$(q '[data-lw=no-older]')" "No older logs yet. You can download the current log."
expect "no pieces: the button" "$(q '[data-lw=dl-logs]')" "Download current log"
expect "no pieces: no oldest entry" "$(js 'document.body.innerText.indexOf("Oldest saved entry") < 0')" true
expect "no archive: the sentence" "$(q '[data-lw=no-sms]')" "No SMS archive yet."
expect "no archive: no button, no warning" "$(js 'document.querySelectorAll("[data-lw=dl-sms], [data-lw=sms-warn]").length')" 0
expect "the bundle is there all the same" "$(has '[data-lw=dl-bundle]')" true

# --- the damaged pieces (R116a) -------------------------------------------------------------------------------------------------------
mountlh 'lhInfo({ logs: { pieces: 3, bytes: 5000, damaged: 2, oldest: "2026-12-05 09:00" } })'
expect "the metadata count is said" "$(q '[data-lw=damaged]')" "2 damaged pieces left out."
mountlh 'lhInfo({ logs: { pieces: 3, bytes: 5000, damaged: 1, oldest: "2026-12-05 09:00" } })'
expect "one piece" "$(q '[data-lw=damaged]')" "1 damaged piece left out."

# --- the answer of the program that is no answer: the tab says so and offers nothing ---------------------------------------------------------
for bad in "'reject'" '"a string"' '[1]' 'null' '{ ok: false }' '{ ok: true }' '{ ok: true, logs: {}, sms: {} }'; do
    mountlh "$bad"
    expect "no answer or a bad one ($bad): the sentence" "$(q '[data-lw=unavailable]')" "Log History is unavailable. Reload this page in a minute."
    expect "and no button" "$(js 'document.querySelectorAll(".lwh button").length')" 0
done

# --- a download that works: Preparing, then the file handed over, then Download started (R116) ---------------------------------------------------
mountlh 'lhInfo()' "lhServe('logs', lhBlob('$LHB64_LOG')); window.lwtHold = 'logs'"
js 'document.querySelector("[data-lw=dl-logs]").click()' >/dev/null
wait_for 'window.lwtCalls.length === 2' || fail "the click made no call"
expect "the click asks the program for the logs, as a blob" "$(js 'window.lwtCalls[1]')" "/usr/libexec/lw-loghistory-action logs blob"
expect "while it is made: Preparing…" "$(q '[data-lw=status-logs]')" "Preparing…"
expect "every button is disabled meanwhile" "$(js '[].every.call(document.querySelectorAll("[data-lw^=dl-]"), function(b) { return b.disabled; })')" true
js 'document.querySelector("[data-lw=dl-bundle]").click(); true' >/dev/null
expect "a click on another button sends nothing" "$(js 'window.lwtCalls.length')" 2
js 'window.lwtRelease()' >/dev/null
wait_for 'document.querySelector("[data-lw=status-logs]").textContent === "Download started"' || fail "no Download started: $(q '[data-lw=status-logs]')"
expect "the calls: the state, the download, the state again for the announcement" "$(js 'window.lwtCalls.join("|")')" "/usr/libexec/lw-loghistory-action info json|/usr/libexec/lw-loghistory-action logs blob|/usr/libexec/lw-loghistory-action info json"
expect "one hidden link was clicked, with the name of R116 and a blob" "$(js 'JSON.stringify(window.lhClicks)')" '[{"name":"My-Router-1-logs-20261205.log.gz","hidden":true,"style":null,"blob":true,"inbody":true}]'
expect "the link is gone again" "$(js 'document.querySelectorAll("a[download]").length')" 0
expect "the hand-over holds the file" "$(js 'window.lhUrls.length + "|" + window.lhUrls[0].type')" "1|application/gzip"
expect "the status is in the live region, green" "$(js 'document.querySelector("[data-lw=status-logs]").className')" "lwh-status lwh-ok"
expect "the buttons are back" "$(js '[].every.call(document.querySelectorAll("[data-lw^=dl-]"), function(b) { return !b.disabled; })')" true
expect "the other sections have no status" "$(js 'document.querySelector("[data-lw=status-bundle]").textContent + document.querySelector("[data-lw=status-sms]").textContent')" ""

# --- the bundle and the SMS archive: a tar archive in a gzip, the names of R116 -----------------------------------------------------------------------
for kind in bundle sms; do
    case $kind in bundle) part=support ;; sms) part=sms ;; esac
    mountlh 'lhInfo()' "lhServe('$kind', lhBlob('$LHB64_TAR')); window.lhClicks = []"
    js "document.querySelector('[data-lw=dl-$kind]').click()" >/dev/null
    wait_for "document.querySelector('[data-lw=status-$kind]').textContent === 'Download started'" || fail "$kind: no Download started: $(q "[data-lw=status-$kind]")"
    expect "$kind: the name" "$(js 'window.lhClicks[0].name')" "My-Router-1-$part-20261205.tar.gz"
done

# --- every way a download can fail: the failure text, no file handed over, the buttons back ----------------------------------------------------
fails() { # LABEL KIND SERVE-JS
    mountlh 'lhInfo()' "$3; window.lhClicks = []"
    js "document.querySelector('[data-lw=dl-$2]').click()" >/dev/null
    wait_for "document.querySelector('[data-lw=status-$2]').textContent !== 'Preparing…'" || fail "$1: the page stayed preparing"
    expect "$1: the text" "$(q "[data-lw=status-$2]")" "The download failed. Try again."
    expect "$1: red" "$(js "document.querySelector('[data-lw=status-$2]').className")" "lwh-status lwh-bad"
    expect "$1: nothing was handed over" "$(js 'window.lhClicks.length')" 0
    expect "$1: the buttons are back" "$(js '[].every.call(document.querySelectorAll("[data-lw^=dl-]"), function(b) { return !b.disabled; })')" true
    expect "$1: no script ran, no unhandled rejection" "$(js '!window.lwtUnhandled')" true
}
fails "an empty reply" logs "lhServe('logs', new Blob([]))"
fails "a missing reply" logs "lhServe('logs', null)"
fails "plain text, no gzip" logs "lhServe('logs', new Blob(['not a gzip file at all']))"
fails "one byte of the magic" logs "lhServe('logs', new Blob([new Uint8Array([31])]))"
fails "a gzip bundle that is no tar" bundle "lhServe('bundle', lhBlob('$LHB64_NOTAR'))"
fails "a gzip archive that is no tar" sms "lhServe('sms', lhBlob('$LHB64_NOTAR'))"
fails "a short file: the router announced more" logs "lhServe('logs', lhBlob('$LHB64_LOG'), { bytes: 9999 })"
fails "a long file: the router announced less" logs "lhServe('logs', lhBlob('$LHB64_LOG'), { bytes: 3 })"
fails "an announcement of another download" logs "lhServe('logs', lhBlob('$LHB64_LOG'), { kind: 'sms' })"
fails "an announced refusal" logs "lhServe('logs', lhBlob('$LHB64_LOG'), { error: 'ram' })"
fails "an announcement of nothing" logs "lhServe('logs', lhBlob('$LHB64_LOG'), { kind: '', bytes: 0 })"
fails "a refusal by the router (no access)" logs "window.lwtReplies.logs = 'reject'"
fails "a refusal of the bundle" bundle "window.lwtReplies.bundle = 'reject'"
fails "a refusal of the archive" sms "window.lwtReplies.sms = 'reject'"
fails "no announcement: the state cannot be read after" logs "lhServe('logs', lhBlob('$LHB64_LOG')); var infoReply = window.lwtReplies.info; window.lwtReplies.info = function() { return window.lwtCalls.length > 2 ? Promise.reject(new Error('x')) : infoReply(); }"
# a retry after a failure works
mountlh 'lhInfo()' "lhServe('logs', new Blob([])); window.lhClicks = []"
js 'document.querySelector("[data-lw=dl-logs]").click()' >/dev/null
wait_for 'document.querySelector("[data-lw=status-logs]").textContent === "The download failed. Try again."' || fail "no failure to retry"
js "lhServe('logs', lhBlob('$LHB64_LOG')); true" >/dev/null
js 'document.querySelector("[data-lw=dl-logs]").click()' >/dev/null
wait_for 'document.querySelector("[data-lw=status-logs]").textContent === "Download started"' || fail "the retry did not start a download: $(q '[data-lw=status-logs]')"
expect "the retry handed over one file" "$(js 'window.lhClicks.length')" 1

# --- the damaged pieces the download left out (R116a) --------------------------------------------------------------------------------------------------
mountlh 'lhInfo()' "lhServe('logs', lhBlob('$LHB64_LOG'), { damaged: 2 })"
js 'document.querySelector("[data-lw=dl-logs]").click()' >/dev/null
wait_for 'document.querySelector("[data-lw=status-logs]").textContent === "Download started"' || fail "no download"
expect "the page says how many pieces were left out" "$(q '[data-lw=damaged]')" "2 damaged pieces left out."
mountlh 'lhInfo({ logs: { pieces: 3, bytes: 5000, damaged: 3, oldest: "2026-12-05 09:00" } })' "lhServe('bundle', lhBlob('$LHB64_TAR'), {}, { logs: { pieces: 3, bytes: 5000, damaged: 3, oldest: '2026-12-05 09:00' } })"
js 'document.querySelector("[data-lw=dl-bundle]").click()' >/dev/null
wait_for 'document.querySelector("[data-lw=status-bundle]").textContent === "Download started"' || fail "no download"
expect "another download keeps the count it knows" "$(q '[data-lw=damaged]')" "3 damaged pieces left out."

# --- hostile values stay text; a name and a date that are no name and date are not used (R89a, R109a) ----------------------------------------------------
EVIL='<img src=x onerror=window.lwtXss=1>'
mountlh "lhInfo({ host: '$EVIL', date: '$EVIL', logs: { pieces: 3, bytes: 5000, damaged: 0, oldest: '$EVIL' }, sms: { files: 2, last: '<b>soon</b>' } })" "lhServe('logs', lhBlob('$LHB64_LOG'), {}, { host: '$EVIL', date: '$EVIL', logs: { pieces: 3, bytes: 5000, damaged: 0, oldest: '$EVIL' }, sms: { files: 2, last: '<b>soon</b>' } }); window.lhClicks = []"
sleep 1
expect "no script ran" "$(js 'window.lwtXss === undefined')" true
expect "no element came out of a value" "$(js 'document.querySelectorAll(".lwh img, .lwh b, .lwh u, .lwh i").length')" 0
expect "the oldest entry is shown as text" "$(js 'document.querySelector("[data-lw=logs] .table .tr").children[1].textContent')" "$EVIL"
expect "the SMS time is shown as text" "$(js 'document.querySelector("[data-lw=sms] .table .tr").children[1].textContent')" "<b>soon</b>"
js 'document.querySelector("[data-lw=dl-logs]").click()' >/dev/null
wait_for 'document.querySelector("[data-lw=status-logs]").textContent === "Download started"' || fail "no download with hostile values"
expect "a host name that is no host name, a date that is no date: safe parts of the name" "$(js 'window.lhClicks[0].name')" "router-logs-00000000.log.gz"
for host in 'a b' 'a/b' '../x' '-x' '.x' 'a"b' ''; do
    mountlh 'lhInfo()' "lhServe('logs', lhBlob('$LHB64_LOG'), {}, { host: '$host' }); window.lhClicks = []"
    js 'document.querySelector("[data-lw=dl-logs]").click()' >/dev/null
    wait_for 'document.querySelector("[data-lw=status-logs]").textContent === "Download started"' || fail "no download with host '$host'"
    expect "the host name '$host' is not used in a file name" "$(js 'window.lhClicks[0].name')" "router-logs-20261205.log.gz"
done
expect "no script ran at all" "$(js 'window.lwtXss === undefined && !window.lwtUnhandled')" true

# --- a session with read access only (R109c, D401) --------------------------------------------------------------------------------------------------------
mountlh 'lhInfo()' "window.lwtReadOnly = true"
expect "read only: every button is disabled" "$(js '[].every.call(document.querySelectorAll("[data-lw^=dl-]"), function(b) { return b.disabled; })')" true
expect "read only: the sections are still shown" "$(js 'document.querySelectorAll(".lwh h3").length')" 3
expect "read only: the note says why, in each section" "$(js '[].map.call(document.querySelectorAll("[data-lw=readonly]"), function(n) { return n.textContent; }).join("|")')" "This account can only look at this page. Downloads need write access.|This account can only look at this page. Downloads need write access.|This account can only look at this page. Downloads need write access."
js 'document.querySelector("[data-lw=dl-logs]").click(); document.querySelector("[data-lw=dl-bundle]").click(); true' >/dev/null
sleep 1
expect "read only: a click makes no call" "$(js 'window.lwtCalls.length')" 1
js 'window.lwtReadOnly = false' >/dev/null
# the router refuses a session with no write access although the page offered the button: the same failure text
mountlh 'lhInfo()' "window.lwtReplies.logs = 'reject'"
js 'document.querySelector("[data-lw=dl-logs]").click()' >/dev/null
wait_for 'document.querySelector("[data-lw=status-logs]").textContent === "The download failed. Try again."' || fail "a refusal gave no failure text"
echo ok

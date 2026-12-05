#!/usr/bin/env bash
# The view of Status > Tailscale (SPEC R115 to R115f, R109a, R89a, D392, D405) in a headless browser, with the
# real luci.js and cbi.js, the dialog code of LuCI's ui.js and stand-ins for the answers of its program: each
# state shows the texts of R115a to R115c; a name, account, date or link that holds markup stays text and no
# link is built from it; a sign-in link only reaches an href when it is https on a host under tailscale.com;
# the sign-out button is enabled only for a way the router has confirmed; the dialog has Cancel first and
# focused, Escape and Cancel change nothing and give the focus back, Tab stays inside; every answer of the
# sign-out has its text; the page reads again from its poll and leaves its buttons alone while nothing changed.
# LW_LUCI_TS_VIEW points at another copy of the view, to see the test fail on it.
LWT_NAME=ts-states
# shellcheck source=tests/luci-browser/tailscale.bash
source "$(dirname "$0")/tailscale.bash"

open_page

# --- an added router over the LAN (R115a, R115d) ---------------------------------------------------------------
mount 'lwtAdded()'
expect "the page title" "$(q '.lwt h2')" Tailscale
expect "the verdict" "$(q '[data-lw=verdict]')" Connected
expect "the sentence about the name and the account" "$(q '[data-lw=lede]')" "As rtr in the account owner@example.com."
expect "Open router goes to the router's name" "$(js 'var a = document.querySelector("[data-lw=open-router]"); a.getAttribute("href") + " " + a.getAttribute("target") + " " + a.textContent')" "https://rtr _blank Open router"
expect "the link opens without opener" "$(js 'document.querySelector("[data-lw=open-router]").getAttribute("rel")')" "noopener noreferrer"
expect "and says from where" "$(js 'document.querySelector("[data-lw=state]").textContent.indexOf("from any device in your Tailscale account") > 0')" true
expect "the rows, in the order of R115a" "$(js '[].map.call(document.querySelectorAll(".lwt .table .tr"), function(r) { return r.children[0].textContent; }).join("|")')" "Address|Web|SSH|Access ends|Last checked"
expect "the values of the rows" "$(js '[].map.call(document.querySelectorAll(".lwt .table .tr"), function(r) { return r.children[1].textContent; }).slice(0, 3).join("|")')" "100.64.0.5|https://rtr|ssh root@rtr"
expect "the date the sign-in ends" "$(js '/^2[12] May 2027$/.test(document.querySelectorAll(".lwt .table .tr")[3].children[1].textContent)')" true
expect "Last checked is a time" "$(js '/^\d\d:\d\d$/.test(document.querySelectorAll(".lwt .table .tr")[4].children[1].textContent)')" true
expect "no warning of the end" "$(has '[data-lw=warn]')" false
expect "the sign-out section" "$(q '[data-lw=signout] h3')" "Sign out"
expect "the button is enabled over the LAN" "$(js 'document.querySelector("[data-lw=signout-open]").disabled')" false
expect "its text and class" "$(js 'var b = document.querySelector("[data-lw=signout-open]"); b.textContent + "|" + b.className')" "Sign out of Tailscale…|btn cbi-button cbi-button-negative"
expect "no reason under an enabled button" "$(has '[data-lw=signout-why]')" false
expect "no footer of a form" "$(js 'document.querySelectorAll(".cbi-page-actions, .cbi-button-save").length')" 0
expect "nothing but the program was called, once, for the state" "$(js 'window.lwtCalls.join()')" "/usr/libexec/lw-tailscale-action state json"
expect "no inline style" "$(js 'document.querySelectorAll(".lwt [style]").length')" 0
mount 'lwtAdded({ path: "wg" })'
expect "over WireGuard the button is enabled too" "$(js 'document.querySelector("[data-lw=signout-open]").disabled')" false

# --- key expiry: off, near, far, no clock, no date ------------------------------------------------------------
mount 'lwtAdded({ expiry: "", expiry_off: true })'
expect "key expiry off" "$(js 'document.querySelectorAll(".lwt .table .tr")[3].children[1].textContent')" "never (key expiry is off)"
expect "no warning with key expiry off" "$(has '[data-lw=warn]')" false
mount 'lwtAdded({ now: 1810900800 - 13 * 86400 })'
expect "13 days before the end: the warning, with the date" "$(js 'document.querySelector("[data-lw=warn]").textContent.replace(/[0-9]{1,2} May\./, "D May.")')" "Tailscale access ends on D May. To keep it, manage this router in Tailscale and choose Disable Key Expiry."
expect "its link goes to the admin page of machines" "$(js 'var a = document.querySelector("[data-lw=warn] a"); a.textContent + " " + a.getAttribute("href")')" "manage this router in Tailscale https://login.tailscale.com/admin/machines"
mount 'lwtAdded({ expiry: "2027-05-21T12:00:00Z", now: 1810900800 - 20 * 86400 })'
expect "20 days before: no warning" "$(has '[data-lw=warn]')" false
mount 'lwtAdded({ expiry: "2027-05-21T12:00:00Z", now: 0 })'
expect "no NTP-set clock (now 0): no warning" "$(has '[data-lw=warn]')" false
mount 'lwtAdded({ expiry: "" })'
expect "a date Tailscale does not give" "$(js 'document.querySelectorAll(".lwt .table .tr")[3].children[1].textContent')" unknown

# --- values Tailscale does not give (R115a) -----------------------------------------------------------------------
mount 'lwtAdded({ name: "" })'
expect "no name: no Open router link" "$(has '[data-lw=open-router]')" false
expect "no name: the sentence says unknown" "$(q '[data-lw=lede]')" "As unknown in the account owner@example.com."
expect "no name: Web and SSH say unknown" "$(js '[].map.call(document.querySelectorAll(".lwt .table .tr"), function(r) { return r.children[1].textContent; }).slice(1, 3).join("|")')" "unknown|unknown"
mount 'lwtAdded({ account: "", ip: "" })'
expect "no account: the sentence ends after the name" "$(q '[data-lw=lede]')" "As rtr."
expect "no address: unknown" "$(js 'document.querySelectorAll(".lwt .table .tr")[0].children[1].textContent')" unknown
expect "the name is still there: the link too" "$(has '[data-lw=open-router]')" true

# --- the way of the request enables or disables the sign-out (R115d) -------------------------------------------------
mount 'lwtAdded({ path: "tailscale" })'
expect "over Tailscale: the button is disabled" "$(js 'document.querySelector("[data-lw=signout-open]").disabled')" true
expect "and says why" "$(q '[data-lw=signout-why]')" "You're connected through Tailscale. To sign out, open LuCI on the router's local network or through WireGuard."
mount 'lwtAdded({ path: "unknown" })'
expect "an unknown way: disabled" "$(js 'document.querySelector("[data-lw=signout-open]").disabled')" true
expect "and says so, with the LAN address" "$(q '[data-lw=signout-why]')" "The router could not confirm how you are connected. To sign out, open LuCI on the router's local network at https://192.168.5.1 or through WireGuard."
mount 'lwtAdded({ path: "unknown", lan_ip: "" })'
expect "no LAN address: the same without the address" "$(q '[data-lw=signout-why]')" "The router could not confirm how you are connected. To sign out, open LuCI on the router's local network or through WireGuard."
mount 'lwtAdded({ path: "<b>lan</b>" })'
expect "a way the page does not know: disabled" "$(js 'document.querySelector("[data-lw=signout-open]").disabled')" true
mount 'lwtAdded()' 'window.lwtReadOnly = true'
expect "a read-only session: the button is disabled over the LAN" "$(js 'document.querySelector("[data-lw=signout-open]").disabled')" true
expect "and says why" "$(q '[data-lw=signout] [data-lw=readonly]')" "This account can only look at this page. Getting a link and signing out need write access."
mount '{ ok: true, code: "not_added" }'
expect "a read-only session: no link request" "$(js 'document.querySelector("[data-lw=link-get]").disabled')" true
js 'window.lwtReadOnly = false' >/dev/null

# --- not added (R115b) -------------------------------------------------------------------------------------------------
mount '{ ok: true, code: "not_added" }'
expect "not added: the verdict" "$(q '[data-lw=verdict]')" "Not connected"
expect "and the sentence" "$(js 'document.querySelector("[data-lw=state] .lwt-lede").textContent')" "Sign the router in to reach it from your own devices."
expect "and the button" "$(js 'var b = document.querySelector("[data-lw=link-get]"); b.textContent + "|" + b.className + "|" + b.disabled')" "Get sign-in link|btn cbi-button cbi-button-action important|false"
expect "no sign-out section and no Open router" "$(js 'document.querySelectorAll("[data-lw=signout], [data-lw=open-router]").length')" 0
expect "no link before the click" "$(has '[data-lw=link-open]')" false
expect "Last checked, as a note" "$(js '/^Last checked \d\d:\d\d$/.test(document.querySelector("[data-lw=state] .lwt-note").textContent)')" true
expect "the state call carried no link and no secret" "$(js 'window.lwtCalls.join()')" "/usr/libexec/lw-tailscale-action state json"

# --- unavailable (R115c), also when the answer is no answer ------------------------------------------------------------
mount '{ ok: true, code: "unavailable" }'
expect "unavailable: the verdict" "$(q '[data-lw=verdict]')" "Tailscale is unavailable"
expect "and the sentence" "$(js 'document.querySelector("[data-lw=state] .lwt-lede").textContent')" "Check again in a few minutes."
for bad in "'reject'" '"a string"' '[1]' 'null' '{ ok: false, code: "unavailable" }' '{ ok: true, code: "weird" }' '{ ok: true }' '{ ok: true, code: "<img src=x>" }'; do
    mount "$bad"
    expect "no answer or a bad one ($bad): unavailable" "$(q '[data-lw=verdict]')" "Tailscale is unavailable"
done

# --- hostile values stay text, and no link is built from them (R89a, R109a) ----------------------------------------------
EVIL='<img src=x onerror=window.lwtXss=1>'
mount "lwtAdded({ name: '$EVIL', ip: '<b>1</b>', account: '<i>acct</i>', expiry: '<u>soon</u>' })"
sleep 0.5
expect "no script ran" "$(js 'window.lwtXss === undefined')" true
expect "no element came out of a value" "$(js 'document.querySelectorAll(".lwt img, .lwt i, .lwt u, .lwt .table b, .lwt a[href*=onerror]").length')" 0
expect "the sentence shows them as text" "$(q '[data-lw=lede]')" "As $EVIL in the account <i>acct</i>."
expect "the rows too" "$(js '[].map.call(document.querySelectorAll(".lwt .table .tr"), function(r) { return r.children[1].textContent; }).slice(0, 4).join("|")')" "<b>1</b>|https://$EVIL|ssh root@$EVIL|unknown"
expect "a name that is no host name gets no link" "$(has '[data-lw=open-router]')" false
mount "lwtAdded({ account: '<i>acct</i>', name: 'ok-name' })"
expect "a good name and a hostile account: the link stays right" "$(js 'document.querySelector("[data-lw=open-router]").getAttribute("href")')" "https://ok-name"
for name in 'a b' 'a.b' 'a/b' 'a@b' '-x"y' 'a_b' ''; do
    mount "lwtAdded({ name: '$name' })"
    expect "no link from the name '$name'" "$(has '[data-lw=open-router]')" false
done
mount 'lwtAdded({ path: "lan" })'
mount '{ ok: true, code: "not_added" }' "window.lwtReplies.link = { ok: true, code: 'link', url: 'https://login.tailscale.com/a/x\"onmouseover=\"window.lwtXss=2' }"
js 'document.querySelector("[data-lw=link-get]").click()' >/dev/null
wait_for 'window.lwtNotes.length === 1' || fail "a link with a quote in it raised no notification"
expect "a link with a quote: refused, the text of R115b" "$(js 'window.lwtNotes[0].text')" "Tailscale did not give a sign-in link. Try again in a minute."
expect "and no anchor" "$(has '[data-lw=link-open]')" false
for url in 'javascript:alert(1)' 'https://evil.example/a/x' 'https://login.tailscale.com.evil.example/a/x' 'http://login.tailscale.com/a/x' \
    'https://login.tailscale.com@evil.example/a/x' 'https://evil-tailscale.com/a/x' 'data:text/html,<b>x</b>' '//login.tailscale.com/a/x' 'https://login.tailscale.com/a/<x>'; do
    mount '{ ok: true, code: "not_added" }' "window.lwtReplies.link = { ok: true, code: 'link', url: '$url' }"
    js 'document.querySelector("[data-lw=link-get]").click()' >/dev/null
    wait_for 'window.lwtNotes.length === 1' || fail "the link $url raised no notification"
    expect "refused link $url: no anchor, no javascript: href anywhere" "$(js 'document.querySelectorAll("[data-lw=link-open], a[href^=javascript], a[href*=evil]").length')" 0
    expect "refused link $url: its text is not on the page" "$(js 'document.body.innerText.indexOf("evil") < 0 && document.body.innerText.indexOf("javascript") < 0')" true
done
expect "no script ran at all" "$(js 'window.lwtXss === undefined && !window.lwtUnhandled')" true

# --- getting a link (R115b) -------------------------------------------------------------------------------------------------
LINK='https://login.tailscale.com/a/ABCDEF0123456789'
mount '{ ok: true, code: "not_added" }' "window.lwtReplies.link = { ok: true, code: 'link', url: '$LINK' }; window.lwtHold = 'link'"
js 'document.querySelector("[data-lw=link-get]").click()' >/dev/null
wait_for 'window.lwtCalls.length === 2' || fail "the click made no call"
expect "a click asks the program for a link" "$(js 'window.lwtCalls[1]')" "/usr/libexec/lw-tailscale-action link json"
expect "while it waits: the button is disabled" "$(js 'document.querySelector("[data-lw=link-get]").disabled')" true
expect "and the wait is said in a status region" "$(js 'var l = document.querySelector("[data-lw=live]"); l.textContent + "|" + l.getAttribute("role")')" "Asking Tailscale… up to 30 s|status"
js 'document.querySelector("[data-lw=link-get]").click(); true' >/dev/null
expect "a second click sends nothing" "$(js 'window.lwtCalls.length')" 2
js 'window.lwtRelease()' >/dev/null
wait_for 'document.querySelector("[data-lw=link-open]") !== null' || fail "no link after the answer"
expect "the link opens in a new tab" "$(js 'var a = document.querySelector("[data-lw=link-open]"); a.getAttribute("href") + "|" + a.getAttribute("target") + "|" + a.getAttribute("rel") + "|" + a.textContent + "|" + a.className')" "$LINK|_blank|noopener noreferrer|Open Tailscale sign-in|btn cbi-button cbi-button-action important"
expect "Copy link is there" "$(js 'document.querySelector("[data-lw=link-copy]").textContent')" "Copy link"
expect "and the advice" "$(js 'document.querySelector("[data-lw=state]").textContent.indexOf("Use the same Tailscale account as on your phone or computer. Keep this link private.") > 0')" true
expect "the wait text is gone" "$(js 'document.querySelector("[data-lw=live]").textContent')" ""
expect "the link is not shown as text anywhere" "$(js 'document.body.innerText.indexOf("ABCDEF") < 0')" true
js 'document.querySelector("[data-lw=link-copy]").click()' >/dev/null
wait_for 'window.lwtCopied !== null' || fail "Copy link copied nothing"
expect "Copy link copies the link" "$(js 'window.lwtCopied')" "$LINK"
expect "and says so" "$(js 'document.querySelector("[data-lw=live]").textContent')" "Link copied."
js 'window.lwtCopied = null; window.lwtCopyFails = true; window.lwtNotes = []; document.querySelector("[data-lw=link-copy]").click()' >/dev/null
wait_for 'window.lwtNotes.length === 1' || fail "a refused copy raised no notification"
expect "a clipboard that refuses: the text says to open the link" "$(js 'window.lwtNotes[0].text + "|" + window.lwtNotes[0].cls')" "The link could not be copied. Open the sign-in link instead.|danger"
js 'window.lwtCopyFails = false' >/dev/null
# the poll keeps the link while the router is still not added, and drops it when it is added
js 'window.lwtTick()' >/dev/null
wait_for 'window.lwtTicked === true' || fail "the poll did not finish"
expect "a poll that finds the same state keeps the link" "$(has '[data-lw=link-open]')" true
js 'window.lwtReplies.state = lwtAdded(); window.lwtTick()' >/dev/null
wait_for 'document.querySelector("[data-lw=verdict]").textContent === "Connected"' || fail "the poll did not show the added router"
expect "an added router: no link on the page" "$(js 'document.querySelectorAll("[data-lw=link-open], [data-lw=link-copy]").length')" 0
# the link fails: the text of R115b, the button comes back
for code in timeout no_link refused_link busy 'weird'; do
    mount '{ ok: true, code: "not_added" }' "window.lwtReplies.link = { ok: false, code: '$code' }"
    js 'document.querySelector("[data-lw=link-get]").click()' >/dev/null
    wait_for 'window.lwtNotes.length === 1' || fail "link answer $code: no notification"
    expect "link answer $code: its text" "$(js 'window.lwtNotes[0].text + "|" + window.lwtNotes[0].kids + "|" + window.lwtNotes[0].cls')" "Tailscale did not give a sign-in link. Try again in a minute.|0|danger"
    expect "link answer $code: the button is back" "$(js 'document.querySelector("[data-lw=link-get]").disabled')" false
done
mount '{ ok: true, code: "not_added" }' "window.lwtReplies.link = 'reject'"
js 'document.querySelector("[data-lw=link-get]").click()' >/dev/null
wait_for 'window.lwtNotes.length === 1' || fail "a failed call raised no notification"
expect "a call that fails: the same text" "$(js 'window.lwtNotes[0].text')" "Tailscale did not give a sign-in link. Try again in a minute."
# the router was added meanwhile, or is unavailable: the page reads the state again instead of an error
mount '{ ok: true, code: "not_added" }' "window.lwtReplies.link = { ok: false, code: 'added' }"
js 'window.lwtReplies.state = lwtAdded(); document.querySelector("[data-lw=link-get]").click()' >/dev/null
wait_for 'document.querySelector("[data-lw=verdict]").textContent === "Connected"' || fail "answer added: the page did not read the state again"
expect "answer added: no error notification" "$(js 'window.lwtNotes.length')" 0
mount '{ ok: true, code: "not_added" }' "window.lwtReplies.link = { ok: false, code: 'unavailable' }"
js 'window.lwtReplies.state = { ok: true, code: "unavailable" }; document.querySelector("[data-lw=link-get]").click()' >/dev/null
wait_for 'document.querySelector("[data-lw=verdict]").textContent === "Tailscale is unavailable"' || fail "answer unavailable: the page did not show it"

# --- the dialog of the sign-out (R115e) ---------------------------------------------------------------------------------------
mount 'lwtAdded()' 'window.lwtReplies.signout = { ok: true, code: "signed_out" }'
OPEN='document.body.classList.contains("modal-overlay-active")'
js 'document.querySelector("[data-lw=signout-open]").focus(); document.querySelector("[data-lw=signout-open]").click()' >/dev/null
expect "the dialog is open" "$(js "$OPEN")" true
expect "its title is a question" "$(js 'document.querySelector("#modal_overlay .modal h4").textContent')" "Sign out of Tailscale?"
expect "the dialog is named by it" "$(js 'var d = document.querySelector("#modal_overlay .modal"); document.getElementById(d.getAttribute("aria-labelledby")).textContent + "|" + d.getAttribute("role") + "|" + d.getAttribute("aria-modal")')" "Sign out of Tailscale?|dialog|true"
expect "what is lost and how to get back" "$(js 'document.querySelector("#modal_overlay .modal p").textContent')" "You'll lose Tailscale access to this router. To reconnect it, get a new sign-in link from the bot, by SMS, over SSH or on this page."
expect "Cancel is the first button, then Sign out" "$(js '[].map.call(document.querySelectorAll("#modal_overlay .right > button"), function(b) { return b.textContent + ":" + b.className; }).join("|")')" "Cancel:btn cbi-button|Sign out:btn cbi-button cbi-button-negative important"
expect "Cancel has the focus" "$(js 'document.activeElement === document.querySelector("[data-lw=signout-cancel]")')" true
expect "nothing was sent" "$(js 'window.lwtCalls.length')" 1
# Tab stays inside: Cancel, Sign out, then Cancel again; Shift+Tab from Cancel goes to Sign out
ab press Tab >/dev/null
expect "Tab: Sign out" "$(js 'document.activeElement === document.querySelector("[data-lw=signout-confirm]")')" true
ab press Tab >/dev/null
expect "Tab at the end: back to Cancel" "$(js 'document.activeElement === document.querySelector("[data-lw=signout-cancel]")')" true
ab press Shift+Tab >/dev/null
expect "Shift+Tab at the start: Sign out" "$(js 'document.activeElement === document.querySelector("[data-lw=signout-confirm]")')" true
ab press Shift+Tab >/dev/null
expect "Shift+Tab: Cancel again" "$(js 'document.activeElement === document.querySelector("[data-lw=signout-cancel]")')" true
# Escape cancels (LuCI's own handler clicks the first button) and the focus goes back to the trigger
ab press Escape >/dev/null
expect "Escape closes the dialog" "$(js "$OPEN")" false
expect "and changes nothing: no call, still added" "$(js 'window.lwtCalls.length + document.querySelector("[data-lw=verdict]").textContent')" "1Connected"
expect "the focus is back on the button that opened it" "$(js 'document.activeElement === document.querySelector("[data-lw=signout-open]")')" true
expect "the dialog has no name left" "$(js 'document.querySelector("#modal_overlay .modal").hasAttribute("aria-labelledby")')" false
# Cancel does the same
js 'document.querySelector("[data-lw=signout-open]").click()' >/dev/null
expect "the dialog opens again" "$(js "$OPEN")" true
expect "with Cancel focused again" "$(js 'document.activeElement === document.querySelector("[data-lw=signout-cancel]")')" true
js 'document.querySelector("[data-lw=signout-open]").click(); document.querySelectorAll("#modal_overlay .right").length' >/dev/null
expect "a second click on the trigger opens no second dialog" "$(js 'document.querySelectorAll("#modal_overlay .right").length')" 1
js 'document.querySelector("[data-lw=signout-cancel]").click()' >/dev/null
expect "Cancel closes it" "$(js "$OPEN")" false
expect "the focus is back on the trigger" "$(js 'document.activeElement === document.querySelector("[data-lw=signout-open]")')" true
expect "still no sign-out call" "$(js 'window.lwtCalls.length')" 1
# the state changes under the dialog: the focus goes to the button of the page that is there
js 'document.querySelector("[data-lw=signout-open]").click(); window.lwtReplies.state = lwtAdded({ path: "wg" }); window.lwtTick()' >/dev/null
wait_for 'window.lwtTicked === true' || fail "the poll did not finish"
js 'document.querySelector("[data-lw=signout-cancel]").click()' >/dev/null
expect "after a repaint under the dialog the focus still goes back to the button" "$(js 'document.activeElement === document.querySelector("[data-lw=signout-open]")')" true

# --- the sign-out, every answer (R115e) ---------------------------------------------------------------------------------------
signout() { # ANSWER-JS: the sign-out with this answer from the program, the dialog confirmed
    mount 'lwtAdded({ lan_ip: "192.168.5.1" })' "window.lwtReplies.signout = $1; window.lwtHold = 'signout'"
    js 'window.lwtReplies.state = lwtAdded({ lan_ip: "192.168.5.1" }); document.querySelector("[data-lw=signout-open]").click(); document.querySelector("[data-lw=signout-confirm]").click()' >/dev/null
}
signout '{ ok: true, code: "signed_out" }'
expect "the dialog closed on confirm" "$(js "$OPEN")" false
expect "the program was asked for the sign-out, once" "$(js 'window.lwtCalls.filter(function(c) { return /signout/.test(c); }).length')" 1
expect "while it runs: the button is disabled and the wait is said" "$(js 'document.querySelector("[data-lw=signout-open]").disabled + "|" + document.querySelector("[data-lw=live]").textContent')" "true|Signing out…"
js 'window.lwtTick()' >/dev/null
wait_for 'window.lwtTicked === true' || fail "the poll did not finish"
expect "a poll during the sign-out reads nothing" "$(js 'window.lwtCalls.filter(function(c) { return /state/.test(c); }).length')" 1
js 'window.lwtReplies.state = { ok: true, code: "not_added" }; window.lwtRelease()' >/dev/null
wait_for 'document.querySelector("[data-lw=verdict]").textContent === "Not connected"' || fail "no state of R115b after the sign-out"
expect "success: the text of R115e" "$(js 'document.querySelector("[data-lw=live]").textContent')" "Signed out of Tailscale."
expect "and the state is read again" "$(js 'window.lwtCalls.filter(function(c) { return /state/.test(c); }).length')" 2
expect "the sign-out section and the old link are gone, the button for a link is there" "$(js 'document.querySelectorAll("[data-lw=signout], [data-lw=open-router]").length + "|" + document.querySelectorAll("[data-lw=link-get]").length')" "0|1"
signout '{ ok: true, code: "already" }'
js 'window.lwtReplies.state = { ok: true, code: "not_added" }; window.lwtRelease()' >/dev/null
wait_for 'document.querySelector("[data-lw=live]").textContent === "Signed out of Tailscale."' || fail "an already signed-out router: no success text"
signout '{ ok: false, code: "still_added" }'
js 'window.lwtRelease()' >/dev/null
wait_for 'window.lwtNotes.length === 1' || fail "still_added: no notification"
expect "the router is still added: its text" "$(js 'window.lwtNotes[0].text + "|" + window.lwtNotes[0].cls + "|" + window.lwtNotes[0].kids')" "The router could not sign out of Tailscale. Try again.|danger|0"
expect "and the page still shows it added, the button back" "$(js 'document.querySelector("[data-lw=verdict]").textContent + "|" + document.querySelector("[data-lw=signout-open]").disabled')" "Connected|false"
signout '{ ok: false, code: "unconfirmed" }'
js 'window.lwtReplies.state = { ok: true, code: "unavailable" }; window.lwtRelease()' >/dev/null
wait_for 'window.lwtNotes.length === 1' || fail "unconfirmed: no notification"
expect "not confirmed: its text" "$(js 'window.lwtNotes[0].text')" "The sign-out could not be confirmed."
expect "and the state of R115c" "$(q '[data-lw=verdict]')" "Tailscale is unavailable"
signout '{ ok: false, code: "path_tailscale" }'
js 'window.lwtRelease()' >/dev/null
wait_for 'window.lwtNotes.length === 1' || fail "path_tailscale: no notification"
expect "refused over Tailscale: the reason of R115d" "$(js 'window.lwtNotes[0].text')" "You're connected through Tailscale. To sign out, open LuCI on the router's local network or through WireGuard."
signout '{ ok: false, code: "path_unknown" }'
js 'window.lwtRelease()' >/dev/null
wait_for 'window.lwtNotes.length === 1' || fail "path_unknown: no notification"
expect "refused for an unknown way: the reason of R115d" "$(js 'window.lwtNotes[0].text')" "The router could not confirm how you are connected. To sign out, open LuCI on the router's local network at https://192.168.5.1 or through WireGuard."
for code in busy '<img src=x onerror=window.lwtXss=3>'; do
    signout "{ ok: false, code: '$code' }"
    js 'window.lwtRelease()' >/dev/null
    wait_for 'window.lwtNotes.length === 1' || fail "sign-out answer $code: no notification"
    expect "sign-out answer $code: the general text, as text" "$(js 'window.lwtNotes[0].text + "|" + window.lwtNotes[0].kids')" "The router could not sign out of Tailscale. Try again.|0"
done
signout "'reject'"
js 'window.lwtRelease()' >/dev/null
wait_for 'window.lwtNotes.length === 1' || fail "a failed sign-out call: no notification"
expect "a sign-out call that fails: the general text" "$(js 'window.lwtNotes[0].text')" "The router could not sign out of Tailscale. Try again."
expect "nothing ran from an answer" "$(js 'window.lwtXss === undefined && !window.lwtUnhandled')" true

# --- the poll (R115): read again, once a minute at most half of it; only a change repaints; it goes with the view -------------------------
mount 'lwtAdded()'
expect "one poll, every 30 s" "$(js 'window.lwtPolls.length + ":" + window.lwtPolls[0].s')" "1:30"
js 'window.lwtBtn = document.querySelector("[data-lw=signout-open]"); window.lwtBtn.focus(); window.lwtReplies.state = lwtAdded({ now: 1800000060 }); window.lwtTick()' >/dev/null
wait_for 'window.lwtTicked === true' || fail "the poll did not finish"
expect "a poll that finds the same state reads once more" "$(js 'window.lwtCalls.length')" 2
expect "and keeps the button, with its focus" "$(js 'window.lwtBtn === document.querySelector("[data-lw=signout-open]") && document.activeElement === window.lwtBtn')" true
js 'window.lwtReplies.state = lwtAdded({ path: "tailscale" }); window.lwtTick()' >/dev/null
wait_for 'document.querySelector("[data-lw=signout-open]").disabled === true' || fail "a poll that finds another way did not repaint"
js 'window.lwtReplies.state = "reject"; window.lwtTick()' >/dev/null
wait_for 'document.querySelector("[data-lw=verdict]").textContent === "Tailscale is unavailable"' || fail "a read without an answer: not the state of R115c"
js 'window.lwtReplies.state = lwtAdded(); window.lwtTick()' >/dev/null
wait_for 'document.querySelector("[data-lw=verdict]").textContent === "Connected"' || fail "the poll did not bring the state back"
js 'document.getElementById("mount").textContent = ""; window.lwtTick()' >/dev/null
wait_for 'window.lwtTicked === true' || fail "the poll after the view went did not finish"
expect "the view is gone: the poll takes itself away" "$(js 'window.lwtRemoved + ":" + window.lwtPolls.length')" "1:0"
expect "no promise was left unhandled" "$(js 'window.lwtUnhandled || "none"')" none
echo ok

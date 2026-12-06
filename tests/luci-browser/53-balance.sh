#!/usr/bin/env bash
# The Balance section of Status > Internet (SPEC R113 to R113d, R27, R109c, R89a, D394, D398, D401) in a headless
# browser, with the real luci.js and cbi.js and stand-ins for the answers of lw-balance-action: the reading or
# `Not checked yet`; `Not available for this operator (<MCC-MNC>)` with no button, also from a click; the click
# with its two notes (the second only when no weekly query is scheduled) and `Waiting for your operator's SMS…`;
# the send failure text; the polls of the wait, with `busy`, `modem_busy` and `poll_interval` meaning wait, the
# reply that ends the wait and `No reply yet. Look in Modem › SMS Messages.` when the window ends with nothing; a page
# opened in a window that keeps waiting for the rest of it; no second click while it waits or a click is out; a
# read-only session with the state, no button and no polls; hostile values as text. LW_LUCI_INT_DIR points at
# another copy of the files, to see the test fail on it.
LWT_NAME=int-balance
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"

open_page
SEC='[data-lw=balance]'
STATE="window.lwiRep['lw-balance-action state']"
QUERY="window.lwiRep['lw-balance-action query']"
POLL="window.lwiRep['lw-balance-action poll']"
# mount STATE-JS [EXTRA]: the page with this answer of `state` of the balance program
mount() { mount_page 'lwiBase(7)' "$STATE = $1; ${2:-}"; }
count() { js "lwiCount('$1')"; }
btn() { js "var b = document.querySelector('$SEC [data-lw=check]'); b ? (b.disabled ? 'disabled' : 'enabled') : 'none'"; }
fast() { js 'window.lwiPolls.length'; }
# the polls of the page: the page's own, and the one of the wait while there is one
settle() { sleep 0.3; }

SMS_NOTE="Sends an SMS to your mobile operator. No internet needed. If no reply comes, look in Modem › SMS Messages."
ONLY_OPEN="Only while this page is open: this image does not check the balance on its own."

# --- the reading (R113) ------------------------------------------------------------------------------------------
mount 'lwbBase()'
expect "the section is the third, after History" "$(js '[].map.call(document.querySelectorAll(".lwi .cbi-section"), function(s) { return s.firstElementChild.textContent; }).join("|")')" "Connection|History|Balance|Speed test|Firmware information"
expect "the reading and when" "$(q "$SEC [data-lw=reading]")" "12.38 EUR · checked today at 07:00"
expect "the button" "$(q "$SEC [data-lw=check]")|$(btn)" "Check balance|enabled"
expect "its classes: the one primary action of the section" "$(js "document.querySelector('$SEC [data-lw=check]').className")" "btn cbi-button cbi-button-action important"
expect "the cost note, with the link to Modem › SMS Messages" "$(q "$SEC [data-lw=cost]")|$(js "document.querySelector('$SEC [data-lw=cost] a').getAttribute('href')")" "$SMS_NOTE|/cgi-bin/luci/admin/modem/luci-app-sms-tool-js"
expect "no weekly query: the second note" "$(q "$SEC [data-lw=onlyopen]")" "$ONLY_OPEN"
expect "no waiting text, no notice" "$(q "$SEC [data-lw=waiting]")|$(has "$SEC [data-lw=failed]")|$(has "$SEC [data-lw=noreply]")" "|false|false"
expect "nothing but a read at the start, no dialog" "$(js 'window.lwiCalls.filter(function(c) { return c.indexOf("balance") > 0; }).join()')" "/usr/libexec/lw-balance-action state json"
expect "only the page's own poll while nothing waits" "$(fast)" 1
mount 'lwbBase({ weekly: true })'
expect "a weekly query is scheduled: no second note" "$(has "$SEC [data-lw=onlyopen]")" false
expect "the first note stays" "$(q "$SEC [data-lw=cost]")" "$SMS_NOTE"
mount "lwbBase({ amount: '', currency: '', checked_at: '' })"
expect "never checked" "$(q "$SEC [data-lw=reading]")" "Not checked yet"
mount "lwbBase({ checked_at: '2027-01-14 18:40' })"
expect "yesterday" "$(q "$SEC [data-lw=reading]")" "12.38 EUR · checked yesterday at 18:40"
mount "lwbBase({ checked_at: '2027-01-05 09:12' })"
expect "another day" "$(q "$SEC [data-lw=reading]")" "12.38 EUR · checked 5 Jan at 09:12"
mount "lwbBase({ checked_at: '' })"
expect "a reading with no time" "$(q "$SEC [data-lw=reading]")" "12.38 EUR · checked unknown"

# --- no preset for the SIM (R113, R47a): no button ----------------------------------------------------------------------------
mount "lwbBase({ preset: 'unavailable', mccmnc: '99999', amount: '', currency: '', checked_at: '' })"
expect "not available for this operator" "$(q "$SEC [data-lw=nopreset]")" "Not available for this operator (99999)"
expect "and no button, no notes" "$(btn)|$(has "$SEC [data-lw=cost]")" "none|false"
# a click before the SIM was read finds out and answers so without sending (R113)
mount "lwbBase({ preset: 'unknown', mccmnc: '', amount: '', currency: '', checked_at: '' })" "$QUERY = lwbBase({ ok: false, code: 'no_preset', preset: 'unavailable', mccmnc: '99999', amount: '', currency: '', checked_at: '' })"
expect "an unknown SIM: the button is there" "$(btn)" enabled
js "document.querySelector('$SEC [data-lw=check]').click(); true" >/dev/null
wait_for "document.querySelector('$SEC [data-lw=nopreset]') !== null" || fail "the click did not find out the missing preset"
expect "it says so, with no wait and no button" "$(q "$SEC [data-lw=nopreset]")|$(btn)|$(fast)" "Not available for this operator (99999)|none|1"
expect "it called query once and nothing else of the program" "$(count 'lw-balance-action query')|$(count 'lw-balance-action poll')" "1|0"

# --- the section when the state cannot be read ----------------------------------------------------------------------------
mount_page 'lwiBase(7)' "$STATE = 'reject'"
expect "unreadable state: a line and no button" "$(q "$SEC [data-lw=unavailable]")|$(btn)" "Balance unavailable right now.|none"
mount_page 'lwiBase(7)' "$STATE = { ok: true, code: 'ok' }"
expect "a reply that is no state: the same" "$(q "$SEC [data-lw=unavailable]")" "Balance unavailable right now."
mount_page 'lwiBase(7)' "$STATE = lwbBase({ ok: false, code: 'state_error' })"
expect "an error answer: the same" "$(has "$SEC [data-lw=unavailable]")" true

# --- the click, the wait, the answer (R113a, R113b) ---------------------------------------------------------------------------------
WIN="channel: 'luci', active: true, remaining: 600"
mount 'lwbBase()' "$QUERY = lwbBase({ code: 'ok', $WIN }); $POLL = lwbBase({ code: 'poll_interval', retry_after: 15, $WIN })"
js "window.lwiRepHold = 'lw-balance-action query'; document.querySelector('$SEC [data-lw=check]').click(); true" >/dev/null
wait_for "window.lwiCount('lw-balance-action query') === 1" || fail "the click made no call"
expect "while the click is out the button is disabled" "$(btn)" disabled
js "document.querySelector('$SEC [data-lw=check]').click(); true" >/dev/null
expect "a second click sends nothing" "$(count 'lw-balance-action query')" 1
js "$STATE = lwbBase({ $WIN }); window.lwiRepRelease(); true" >/dev/null
wait_for "document.querySelector('$SEC [data-lw=waiting]').textContent !== ''" || fail "no waiting text after the click"
expect "the wait: its words" "$(q "$SEC [data-lw=waiting]")" "Waiting for your operator's SMS…"
expect "the wait: the button is disabled" "$(btn)" disabled
expect "the wait is announced politely" "$(js "document.querySelector('$SEC [data-lw=waiting]').getAttribute('role')")" status
expect "the wait has its own poll beside the page's" "$(fast)" 2
expect "the click read nothing else but its own answer" "$(count 'lw-balance-action state')" 1
# the first poll goes at once; `poll_interval` waits two more cycles (15 s at 5 s) before the next
js 'window.lwiTick()' >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"
expect "the first cycle polls" "$(count 'lw-balance-action poll')" 1
js 'window.lwiTick()' >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"
js 'window.lwiTick()' >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"
expect "the two cycles after poll_interval do not poll" "$(count 'lw-balance-action poll')" 1
js 'window.lwiTick()' >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"
expect "the next one does" "$(count 'lw-balance-action poll')" 2
expect "still waiting" "$(q "$SEC [data-lw=waiting]")|$(btn)" "Waiting for your operator's SMS…|disabled"
# a busy store or a busy modem is no failure: keep waiting, and ask again at the next cycle
tick() { js 'window.lwiTick()' >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"; }
for code in busy modem_busy read_failed; do
    # the page's own read fails here, so only the poll's answer decides what the section shows
    js "$POLL = lwbBase({ ok: false, code: '$code', $WIN }); $STATE = 'reject'; true" >/dev/null
    # the skip of the earlier poll_interval runs out first (two cycles), then a poll answers $code
    tick; tick; tick
    js 'window.lwiCalls = []; true' >/dev/null
    tick
    expect "$code: polled in the cycle after it" "$(count 'lw-balance-action poll')" 1
    tick
    expect "$code: still waiting, no failure text" "$(q "$SEC [data-lw=waiting]")|$(has "$SEC [data-lw=failed]")|$(has "$SEC [data-lw=noreply]")" "Waiting for your operator's SMS…|false|false"
    expect "$code: it asked again in the very next cycle" "$(count 'lw-balance-action poll')" 2
done
# the reply counted: the reading, no wait, the poll of the wait is gone
js "$POLL = lwbBase({ code: 'ok', amount: '13.10', checked_at: '2027-01-15 08:01', channel: 'luci', answered: true, active: true, remaining: 400 }); $STATE = lwbBase({ amount: '13.10', checked_at: '2027-01-15 08:01', channel: 'luci', answered: true, active: true, remaining: 400 }); true" >/dev/null
js 'window.lwiTick()' >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"
expect "the answer: the new reading" "$(q "$SEC [data-lw=reading]")" "13.10 EUR · checked today at 08:01"
expect "no waiting text, the button is back" "$(q "$SEC [data-lw=waiting]")|$(btn)" "|enabled"
expect "the poll of the wait is taken away, the page's stays" "$(fast)" 1
expect "no notice of any kind" "$(has "$SEC [data-lw=failed]")|$(has "$SEC [data-lw=noreply]")" "false|false"

# --- the window ends with nothing (R113b) --------------------------------------------------------------------------------------------------
mount 'lwbBase()' "$QUERY = lwbBase({ code: 'ok', $WIN }); $POLL = lwbBase({ ok: false, code: 'no_window', channel: 'luci', active: false, answered: false })"
js "document.querySelector('$SEC [data-lw=check]').click(); true" >/dev/null
wait_for "document.querySelector('$SEC [data-lw=waiting]').textContent !== ''" || fail "no wait"
js "$STATE = lwbBase({ channel: 'luci', active: false, answered: false }); window.lwiTick()" >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"
expect "no reply: the sentence of the spec" "$(q "$SEC [data-lw=noreply]")" "No reply yet. Look in Modem › SMS Messages."
expect "the old reading stays, the button is back, the wait is over" "$(q "$SEC [data-lw=reading]")|$(btn)|$(q "$SEC [data-lw=waiting]")|$(fast)" "12.38 EUR · checked today at 07:00|enabled||1"
# the sentence is not there for a reply that counted, nor before any query
mount 'lwbBase({ channel: "luci", active: false, answered: true })'
expect "a reply counted: no such sentence" "$(has "$SEC [data-lw=noreply]")" false
mount 'lwbBase()'
expect "no query yet: no such sentence" "$(has "$SEC [data-lw=noreply]")" false

# --- the send fails (R113a): the text, no wait ----------------------------------------------------------------------------------------------------
for code in send_failed modem_busy busy sim_unknown state_error read_failed; do
    mount 'lwbBase()' "$QUERY = lwbBase({ ok: false, code: '$code' })"
    js "document.querySelector('$SEC [data-lw=check]').click(); true" >/dev/null
    wait_for "document.querySelector('$SEC [data-lw=failed]') !== null" || fail "no failure text for $code"
    expect "$code: the sentence" "$(q "$SEC [data-lw=failed]")" "The SMS could not be sent. Try again in a minute."
    expect "$code: no wait, the button is back, no second poll" "$(q "$SEC [data-lw=waiting]")|$(btn)|$(fast)" "|enabled|1"
done
mount 'lwbBase()' "$QUERY = 'reject'"
js "document.querySelector('$SEC [data-lw=check]').click(); true" >/dev/null
wait_for "document.querySelector('$SEC [data-lw=failed]') !== null" || fail "no failure text for a call that failed"
expect "a call that fails altogether: the same sentence" "$(q "$SEC [data-lw=failed]")" "The SMS could not be sent. Try again in a minute."
# the next click clears the sentence while it is out
js "window.lwiRepHold = 'lw-balance-action query'; document.querySelector('$SEC [data-lw=check]').click(); true" >/dev/null
wait_for "!document.querySelector('$SEC [data-lw=failed]')" || fail "the old failure text stayed"

# --- a click inside the 2 min of an earlier query joins its wait (R113c) -------------------------------------------------------------------------------
mount 'lwbBase()' "$QUERY = lwbBase({ ok: false, code: 'rate_limited', retry_after: 70, channel: 'chat', active: true, remaining: 540 })"
js "document.querySelector('$SEC [data-lw=check]').click(); true" >/dev/null
wait_for "document.querySelector('$SEC [data-lw=waiting]').textContent !== ''" || fail "a joined click did not wait"
expect "joined: the wait, no failure" "$(q "$SEC [data-lw=waiting]")|$(has "$SEC [data-lw=failed]")" "Waiting for your operator's SMS…|false"

# --- a page opened during a window keeps waiting for the rest of it (R113b) -------------------------------------------------------------------------------------
mount "lwbBase({ channel: 'luci', active: true, remaining: 300 })" "$POLL = lwbBase({ code: 'ok', channel: 'luci', active: true, remaining: 290 })"
expect "opened mid-window: the wait is on" "$(q "$SEC [data-lw=waiting]")|$(btn)|$(fast)" "Waiting for your operator's SMS…|disabled|2"
expect "it sent no query" "$(count 'lw-balance-action query')" 0
js 'window.lwiTick()' >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"
expect "and it polls" "$(count 'lw-balance-action poll')" 1
mount "lwbBase({ channel: 'chat', active: true, remaining: 300 })"
expect "a window of the bot's query: the same wait" "$(q "$SEC [data-lw=waiting]")" "Waiting for your operator's SMS…"
# the page's own read ends the wait when the window is over, and the poll of the wait goes
js "$STATE = lwbBase({ channel: 'chat', active: false, answered: true, amount: '14.00', checked_at: '2027-01-15 08:03' }); window.lwiTick()" >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"
expect "the page's read shows the answer" "$(q "$SEC [data-lw=reading]")|$(q "$SEC [data-lw=waiting]")|$(fast)" "14.00 EUR · checked today at 08:03||1"
# a state that cannot be read keeps the last good one
js "$STATE = 'reject'; window.lwiTick()" >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"
expect "a failed read keeps the reading" "$(q "$SEC [data-lw=reading]")" "14.00 EUR · checked today at 08:03"

# --- a session that can only read (D401): the state and no button, and no polls -----------------------------------------------------------------------------
mount 'lwbBase()' 'window.lwiReadOnly = true'
expect "read-only: the reading" "$(q "$SEC [data-lw=reading]")" "12.38 EUR · checked today at 07:00"
expect "read-only: no button, no notes of the click" "$(btn)|$(has "$SEC [data-lw=cost]")|$(has "$SEC [data-lw=onlyopen]")" "none|false|false"
expect "read-only: it says so" "$(q "$SEC [data-lw=readonly]")" "This account can only look at this page. Checking the balance needs write access."
mount "lwbBase({ channel: 'luci', active: true, remaining: 300 })" 'window.lwiReadOnly = true'
expect "read-only in a window: it shows the wait" "$(q "$SEC [data-lw=waiting]")" "Waiting for your operator's SMS…"
js 'window.lwiTick()' >/dev/null; wait_for 'window.lwiTicked === true' || fail "tick"
expect "read-only: no poll of the store, no query, one poll of the page" "$(count 'lw-balance-action poll')|$(count 'lw-balance-action query')|$(fast)" "0|0|1"
js 'window.lwiReadOnly = false; true' >/dev/null

# --- the router says who may write: `session access` for the group of this section, not the menu's groups (D401) ---------------------------------------
mount 'lwbBase()'
expect "the page asks for the write part of its own group, once" "$(js 'window.lwiAccessCalls.filter(function(c) { return c.indexOf("lw-balance") > 0; }).join("|")')" "session access access-group lw-balance write"
expect "a session that may write: the button, no read-only text" "$(btn)|$(has "$SEC [data-lw=readonly]")" "enabled|false"
mount 'lwbBase()' "window.lwiAccess = { 'lw-balance': false }"
expect "access false for this group: read-only text, no button" "$(btn)|$(q "$SEC [data-lw=readonly]")" "none|This account can only look at this page. Checking the balance needs write access."
mount 'lwbBase()' "window.lwiAccess = { 'lw-balance': 'reject' }"
expect "the access call fails: read-only too (no button is the safe side)" "$(btn)|$(has "$SEC [data-lw=readonly]")" "none|true"
mount 'lwbBase()' "window.lwiAccess = { 'lw-balance': 'yes' }"
expect "an answer that is not a plain true is no" "$(btn)" none
mount 'lwbBase()' "window.lwiAccess = { 'lw-speedtest': false }"
expect "the other section's group does not decide this one" "$(btn)" enabled
js 'window.lwiAccess = {}; true' >/dev/null

# --- values from the router are text (R89a) ------------------------------------------------------------------------------------------------------
EVIL='<img src=x onerror=window.lwiXss=1>'
mount "lwbBase({ amount: '$EVIL', currency: '<b>E</b>', checked_at: '$EVIL' })"
sleep 0.4
expect "the reading is text" "$(q "$SEC [data-lw=reading]")" "$EVIL <b>E</b> · checked unknown"
mount "lwbBase({ preset: 'unavailable', mccmnc: '$EVIL', amount: '' })"
expect "the operator code is text" "$(q "$SEC [data-lw=nopreset]")" "Not available for this operator ($EVIL)"
sleep 0.4
expect "no script ran, no element came out of a value" "$(js 'window.lwiXss === undefined && !window.lwiUnhandled && document.querySelectorAll(".lwi img, .lwi b").length === 0')" true

# --- the page goes: its poll of the wait goes with it ------------------------------------------------------------------------------------------------------
mount "lwbBase({ channel: 'luci', active: true, remaining: 300 })"
tick
js 'document.getElementById("mount").textContent = ""; window.lwiTick()' >/dev/null
wait_for 'window.lwiTicked === true' || fail "the last tick did not finish"
expect "both polls are taken away" "$(js 'window.lwiPolls.length')" 0
echo ok

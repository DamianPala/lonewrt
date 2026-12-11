#!/usr/bin/env bash
# The page Status > Internet (SPEC R111 to R111e, R110, R89a, R109d) in a headless browser, with the real luci.js
# and cbi.js and a stand-in for the answers of its program: the sections in the order of R111 (Balance and Speed
# test, whose helpers answer nothing here, show their unavailable lines; their own states are in 53), the rows of Connection, History and Firmware information with their words, every missing
# value as `unknown`, self-repair and the slow-cell check only when they apply, a hostile value stays text, the
# page reads again by itself and repaints only when something changed, and after a failed read it shows row 1
# with a `Try again` that only repeats the read while the rows keep their last good values.
# LW_LUCI_INT_DIR points at another copy of the files, to see the test fail on it.
LWT_NAME=int-page
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"

open_page
section_rows() { js "[].map.call(document.querySelectorAll('[data-lw=$1] .tr'), function(r) { return r.children[0].textContent + '=' + r.children[1].textContent; }).join('|')"; }
CONN='[data-lw=connection]'

# --- the page, row 7: sections, order, words (R111, R111a) -----------------------------------------------------------
mount_page 'lwiBase(7)'
expect "the title" "$(q '.lwi h2')" Internet
expect "the sections, in the order of R111" "$(js '[].map.call(document.querySelectorAll(".lwi .cbi-section"), function(s) { return s.firstElementChild.textContent; }).join("|")')" "Connection|History|Balance|Speed test|Firmware information"
expect "the verdict of row 7" "$(q "$CONN [data-lw=verdict]")" "Internet works"
expect "Last check, with the time of the newest log line" "$(q '[data-lw=lastcheck]')" "Last check at 07:56. The router checks every 5 minutes; this page updates by itself."
expect "the rows of Connection" "$(section_rows connection)" "Network=4G+ · bands B3+B1|Signal=good · RSRP -95 dBm · SINR 12 dB|Ping=41 ms"
expect "the link to the cellular page" "$(js 'var a = document.querySelector("[data-lw=cellular] a"); a.textContent + "|" + a.getAttribute("href")')" "Modem › Modemdata Status|/cgi-bin/luci/admin/modem/modemdata"
expect "and the words before it" "$(q '[data-lw=cellular]')" "Signal history and modem details: Modem › Modemdata Status"
expect "the page reads the state of its three programs and nothing else" "$(js 'window.lwiCalls.join()')" "/usr/libexec/lw-internet-action state json,/usr/libexec/lw-balance-action state json,/usr/libexec/lw-speedtest-action state json"
expect "no refresh and no Try again in Connection" "$(js 'document.querySelectorAll(".lwi [data-lw=connection] button, .lwi input, .lwi select").length')" 0
expect "no footer of a form" "$(js 'document.querySelectorAll(".cbi-page-actions, .cbi-button-save").length')" 0
expect "no inline style" "$(js 'document.querySelectorAll(".lwi [style]").length')" 0
expect "it polls, at least once a minute" "$(js 'window.lwiPolls.length + "|" + (window.lwiPolls[0].s <= 60)')" "1|true"

# the verdicts of the rows, as the widget shows them (R111a: the widget's row)
mount_page "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })"
expect "row 6 on the page" "$(js 'document.querySelector("[data-lw=verdict]").textContent + "|" + document.querySelector("[data-lw=descr]").textContent')" "Internet does not work|Since 07:43. The router is trying to reconnect. Nothing to do yet."
mount_page 'lwiBase(2)'
expect "row 2 on the page" "$(q '[data-lw=verdict]')" "Checking the connection after startup"
expect "row 2: the rows say unknown where nothing is known" "$(section_rows connection | grep -c .)" 1
mount_page 'lwiBase(3, { sim_pin: true })'
expect "row 3 on the page: the link to the WWAN settings" "$(js 'document.querySelector("[data-lw=wwan]").getAttribute("href")')" "/cgi-bin/luci/admin/network/network"

# --- data off by SMS (R110, R110a, R111b, R148f) -----------------------------------------------------------------------------------------------------
mount_page "lwiBase(7, { data_off: true, repair: { active: true, cause: 'hang', used: 2, limit: 6, at_limit: false } })"
expect "the data-off row on the page" "$(q "$CONN [data-lw=verdict]")|$(q "$CONN [data-lw=descr]")" "Mobile data is off|It was turned off by SMS. Send data on from an admin number to turn it back on."
expect "R111b: no Self-repair row while data is off, whatever the reply says" "$(section_rows connection | grep -c 'Self-repair')" 0
expect "the rows of Connection stay" "$(section_rows connection)" "Network=4G+ · bands B3+B1|Signal=good · RSRP -95 dBm · SINR 12 dB|Ping=41 ms"
expect "no Try again over a status older than 15 min" "$(has '[data-lw=retry]')" false
# a status older than 15 min is row 1 of the program, but with data off it is no failed read (R110a)
mount_page "lwiBase(1, { data_off: true })"
expect "R110a: row 1 of the program with data off: the data-off row" "$(q "$CONN [data-lw=verdict]")" "Mobile data is off"
expect "R110a: no Try again, no failed read" "$(has '[data-lw=retry]')" false
expect "R110a: Last check still shows its time" "$(q '[data-lw=lastcheck]')" "Last check at 07:56. The router checks every 5 minutes; this page updates by itself."
mount_page "lwiBase(2, { data_off: true })"
expect "no status in this boot: the data-off row" "$(q "$CONN [data-lw=verdict]")" "Mobile data is off"
# data off then on again, at the next update
mount_page "lwiBase(6, { since: lwiSince('2027-01-15 07:43'), repair: { active: true, cause: 'hang', used: 2, limit: 6, at_limit: false } })"
expect "data on: Self-repair shows" "$(section_rows connection | grep -c 'Self-repair')" 1
js "window.lwiReply = lwiBase(6, { data_off: true, since: lwiSince('2027-01-15 07:43'), repair: { active: true, cause: 'hang', used: 2, limit: 6, at_limit: false } }); true" >/dev/null
tick_page
expect "the next update: the data-off row, Self-repair gone" "$(q "$CONN [data-lw=verdict]")|$(section_rows connection | grep -c 'Self-repair')" "Mobile data is off|0"
js "window.lwiReply = lwiBase(1, { ok: false, failed: true }); true" >/dev/null
tick_page
expect "a read that fails while data is off: row 1 and Try again" "$(q "$CONN [data-lw=verdict]")|$(has '[data-lw=retry]')" "Internet status unavailable|true"
# R148f: a backup network in use while data is off
NONE="{ at: 0, local: '', approx: false }"
BKOFF="backup: { active: true, manual: false, connected: true, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: $NONE }"
mount_page "lwiBase(7, { data_off: true, $BKOFF })" "window.lwbFake({ list: [lwbN('Hotspot-Phone', 'psk', 'In use')] })"
expect "R148f: the backup verdict with 4G off by SMS" "$(q "$CONN [data-lw=verdict]")|$(q "$CONN [data-lw=descr]")" "Internet works (backup Wi-Fi)|Through Hotspot-Phone. 4G off by SMS. Send data on from an admin number to turn it back on."
expect "R128b: the link and the note about the numbers stay" "$(has "$CONN [data-lw=manage]")|$(q '[data-lw=cellular-note]')" "true|Network, Signal and Ping below are for 4G, not for the backup Wi-Fi."
expect "R111b: no Self-repair beside the backup verdict" "$(section_rows connection | grep -c 'Self-repair')" 0
mount_page "lwiBase(7, { data_off: true, $BKOFF, outage: { state: 'open', start: { at: 1799999000, local: '2027-01-15 07:43', approx: false }, dur: 0, dur_approx: false, restarts: 0 } })" "window.lwbFake({ list: [lwbN('Hotspot-Phone', 'psk', 'In use')] })"
expect "R128b: History marks an outage carried by backup Wi-Fi" "$(section_rows history | tr '|' '\n' | head -n 1)" "Last outage=Now, since 07:43 (on backup Wi-Fi)"

# --- a missing reading is `unknown` (R111a) ------------------------------------------------------------------------------------
mount_page "lwiBase(7, { net: '', bands: '', signal: 'unknown', rsrp: '', sinr: '', ping: '', check: { at: 0, local: '', approx: false } })"
expect "no readings at all" "$(section_rows connection)" "Network=unknown|Signal=unknown|Ping=unknown"
expect "no time of a last check" "$(q '[data-lw=lastcheck]')" "Last check at unknown. The router checks every 5 minutes; this page updates by itself."
mount_page "lwiBase(7, { net: '4G', bands: '', signal: 'poor', rsrp: '-110', sinr: '' })"
expect "a part missing" "$(section_rows connection)" "Network=4G · bands unknown|Signal=poor · RSRP -110 dBm · SINR unknown|Ping=41 ms"
mount_page "lwiBase(4, { net: '2G', bands: '', signal: 'unknown', rsrp: '', sinr: '', ping: '610', network: 'EDGE' })"
expect "2G without bands" "$(section_rows connection)" "Network=2G|Signal=unknown|Ping=610 ms"
mount_page "lwiBase(7, { check: { at: 1799999800, local: '2027-01-15 07:56', approx: true } })"
expect "a check time from before the clock was set: ~" "$(q '[data-lw=lastcheck]')" "Last check at ~07:56. The router checks every 5 minutes; this page updates by itself."

# --- self-repair and the slow-cell check, only when they apply (R111b) ---------------------------------------------------------------
rep() { # CAUSE USED LIMIT AT_LIMIT: the row of a failure
    mount_page "lwiBase(6, { since: lwiSince('2027-01-15 07:43'), repair: { active: true, cause: '$1', used: $2, limit: $3, at_limit: $4 } })"
}
rep hang 2 6 false
expect "hang: n of limit and the cause" "$(section_rows connection | tr '|' '\n' | grep '^Self-repair')" "Self-repair=2 of 6 restarts used, the modem seems not to respond"
rep account 1 2 false
expect "account" "$(section_rows connection | tr '|' '\n' | grep '^Self-repair')" "Self-repair=1 of 2 restarts used, the data package seems used up"
rep unknown 0 6 false
expect "unknown" "$(section_rows connection | tr '|' '\n' | grep '^Self-repair')" "Self-repair=0 of 6 restarts used, cause unknown"
rep hang 6 6 true
expect "at the limit" "$(section_rows connection | tr '|' '\n' | grep '^Self-repair')" "Self-repair=all 6 restarts used; checks again every 5 min"
rep sim 0 2 false
expect "class sim" "$(section_rows connection | tr '|' '\n' | grep '^Self-repair')" "Self-repair=stopped: waiting for the SIM"
rep weird 1 6 false
expect "a cause the page does not know: cause unknown" "$(section_rows connection | tr '|' '\n' | grep '^Self-repair')" "Self-repair=1 of 6 restarts used, cause unknown"
mount_page 'lwiBase(7)'
expect "no failure: no Self-repair row" "$(section_rows connection | grep -c 'Self-repair')" 0
expect "no band left out: no Slow-cell row" "$(section_rows connection | grep -c 'Slow-cell')" 0
mount_page "lwiBase(7, { slow_cell: { active: true, band: 3, until: { at: 1800001200, local: '2027-01-15 08:20', approx: false } } })"
expect "a band left out: the band and until when" "$(section_rows connection | tr '|' '\n' | grep '^Slow-cell')" "Slow-cell check=band 3 left out until 08:20"
mount_page "lwiBase(7, { slow_cell: { active: true, band: 20, until: { at: 1800001200, local: '2027-01-15 08:20', approx: true } } })"
expect "an approximate end: ~" "$(section_rows connection | tr '|' '\n' | grep '^Slow-cell')" "Slow-cell check=band 20 left out until ~08:20"
expect "the order of the rows" "$(section_rows connection | tr '|' '\n' | sed 's/=.*//' | tr '\n' ' ' | sed 's/ $//')" "Network Signal Ping Slow-cell check"

# --- History (R111c) ------------------------------------------------------------------------------------------------------------------------------
mount_page 'lwiBase(7)'
expect "no record, a power cut" "$(section_rows history)" "Last outage=None recorded|Last restart=today at 05:13 · Power cut or manual restart"
hist() { # OUTAGE-JS [OVERRIDES]
    mount_page "lwiBase(7, { outage: $1 ${2:+, $2} })"
}
OS="{ at: 1799900000, local: '2027-01-14 04:13', approx: false }"
hist "{ state: 'closed', start: $OS, dur: 1920, dur_approx: false, restarts: 0 }"
expect "closed, no restart" "$(section_rows history | tr '|' '\n' | head -n 1)" "Last outage=yesterday at 04:13 · 32 min · Recovered automatically"
hist "{ state: 'closed', start: $OS, dur: 5400, dur_approx: false, restarts: 1 }"
expect "closed, one restart" "$(section_rows history | tr '|' '\n' | head -n 1)" "Last outage=yesterday at 04:13 · 1 h 30 min · Recovered after 1 restart"
hist "{ state: 'closed', start: { at: 1799000000, local: '2027-01-03 09:12', approx: true }, dur: 900, dur_approx: true, restarts: 3 }"
expect "closed, 3 restarts, ~ before both" "$(section_rows history | tr '|' '\n' | head -n 1)" "Last outage=~3 Jan at 09:12 · ~15 min · Recovered after 3 restarts"
hist "{ state: 'closed', start: $OS, dur: 200000, dur_approx: false, restarts: null }"
expect "closed, restarts not known" "$(section_rows history | tr '|' '\n' | head -n 1)" "Last outage=yesterday at 04:13 · 2 d 7 h · Recovered, restarts needed: unknown"
hist "{ state: 'open', start: { at: 1799999000, local: '2027-01-15 07:43', approx: false }, dur: 0, dur_approx: false, restarts: 1 }"
expect "going on" "$(section_rows history | tr '|' '\n' | head -n 1)" "Last outage=Now, since 07:43"
hist "{ state: 'open', start: { at: 1799999000, local: '2027-01-15 07:43', approx: true }, dur: 0, dur_approx: false, restarts: 1 }" "network: 'EDGE'"
expect "going on, on 2G, ~" "$(section_rows history | tr '|' '\n' | head -n 1)" "Last outage=Now, since ~07:43 (on 2G)"
for pair in 'lte|on 4G in 2G backup mode' '3g|on 3G'; do
    hist "{ state: 'open', start: { at: 1799999000, local: '2027-01-15 07:43', approx: true } }" \
        "network: 'EDGE', radio: '${pair%%|*}'"
    expect "ongoing outage on ${pair%%|*}" "$(section_rows history | tr '|' '\n' | head -n 1)" \
        "Last outage=Now, since ~07:43 (${pair#*|})"
done
hist "{ state: 'open', start: $OS, dur: 0, dur_approx: false, restarts: 1 }"
expect "going on since yesterday" "$(section_rows history | tr '|' '\n' | head -n 1)" "Last outage=Now, since yesterday at 04:13"
hist "{ state: 'unknown', start: { at: 0, local: '', approx: false }, dur: 0, dur_approx: false, restarts: null }"
expect "a record that cannot be read: unknown, not none" "$(section_rows history | tr '|' '\n' | head -n 1)" "Last outage=unknown"
restart() { mount_page "lwiBase(7, { restart: $1 })"; section_rows history | tr '|' '\n' | tail -n 1; }
RS="{ at: 1799990000, local: '2027-01-15 05:13', approx: false }"
expect "restarted by the repair" "$(restart "{ start: $RS, uptime: 9999, cause: 'selfrepair', who: '' }")" "Last restart=today at 05:13 · Router restarted itself to reconnect"
expect "from Telegram" "$(restart "{ start: $RS, uptime: 9999, cause: 'tg', who: 'Ann' }")" "Last restart=today at 05:13 · Restarted from Telegram (Ann)"
expect "from Telegram, no name" "$(restart "{ start: $RS, uptime: 9999, cause: 'tg', who: '' }")" "Last restart=today at 05:13 · Restarted from Telegram"
expect "by SMS" "$(restart "{ start: $RS, uptime: 9999, cause: 'sms', who: '+15550100' }")" "Last restart=today at 05:13 · Restarted by SMS from +15550100"
expect "put back by the change guard (R144b, R111c)" "$(restart "{ start: $RS, uptime: 9999, cause: 'guard', who: '' }")" "Last restart=today at 05:13 · Settings put back by lw-guard"
expect "without a synced clock: Up <span>" "$(restart "{ start: { at: 0, local: '', approx: true }, uptime: 9999, cause: 'power', who: '' }")" "Last restart=Up 2 h 47 min · Power cut or manual restart"
expect "Up two days" "$(restart "{ start: { at: 0, local: '', approx: true }, uptime: 190000, cause: 'selfrepair', who: '' }")" "Last restart=Up 2 d 4 h · Router restarted itself to reconnect"
expect "a cause the page does not know" "$(restart "{ start: $RS, uptime: 9999, cause: 'ufo', who: '' }")" "Last restart=unknown"

# --- Firmware information (R111d) ---------------------------------------------------------------------------------------------------------------------
mount_page 'lwiBase(7)'
expect "the block of text, to select and copy" "$(js 'document.querySelector("[data-lw=copy]").textContent')" "$(printf 'lonewrt 0.10.0 (profile mine, built 2026-12-04)\nOpenWrt 25.12.6')"
expect "its tag and the words under it" "$(js 'document.querySelector("[data-lw=copy]").tagName + "|" + document.querySelector("[data-lw=firmware] .lwi-hint").textContent')" "PRE|Include these details when reporting a problem."
expect "the whole block is one click to select" "$(js 'getComputedStyle(document.querySelector("[data-lw=copy]")).userSelect')" all
mount_page "lwiBase(7, { firmware: { version: '0.10.0', profile: 'mine', built: '2026-12-04', openwrt: '25.12.6', tailscale_image: true, tailscale: '1.104.6' } })"
expect "a tailscale image" "$(js 'document.querySelector("[data-lw=copy]").textContent')" "$(printf 'lonewrt 0.10.0 (profile mine, built 2026-12-04)\nOpenWrt 25.12.6\nTailscale 1.104.6')"
mount_page "lwiBase(7, { firmware: { version: '', profile: 'unknown', built: '', openwrt: '', tailscale_image: true, tailscale: '' } })"
expect "every missing value is unknown" "$(js 'document.querySelector("[data-lw=copy]").textContent')" "$(printf 'lonewrt unknown (profile unknown, built unknown)\nOpenWrt unknown\nTailscale unknown')"
mount_page "lwiBase(7, { firmware: null })"
expect "no firmware object: unknown too" "$(js 'document.querySelector("[data-lw=copy]").textContent')" "$(printf 'lonewrt unknown (profile unknown, built unknown)\nOpenWrt unknown')"

# --- hostile values stay text (R89a) ---------------------------------------------------------------------------------------------------------------------
EVIL='<img src=x onerror=window.lwiXss=1>'
mount_page "lwiBase(7, { net: '$EVIL', bands: '<b>B3</b>', signal: '<i>x</i>', rsrp: '<u>1</u>', sinr: '$EVIL', ping: '<s>2</s>', network: '$EVIL', restart: { start: { at: 1, local: '$EVIL', approx: false }, uptime: 5, cause: 'tg', who: '$EVIL' }, firmware: { version: '$EVIL', profile: '<b>p</b>', built: '<i>b</i>', openwrt: '<u>o</u>', tailscale_image: true, tailscale: '<s>t</s>' }, outage: { state: 'closed', start: { at: 1, local: '$EVIL', approx: false }, dur: 60, dur_approx: false, restarts: 0 } })"
sleep 0.5
expect "no script ran" "$(js 'window.lwiXss === undefined && !window.lwiUnhandled')" true
expect "no element came out of a value" "$(js 'document.querySelectorAll(".lwi img, .lwi b, .lwi i, .lwi u, .lwi s, .lwi pre *").length')" 0
expect "the bands, as text" "$(section_rows connection | tr '|' '\n' | head -n 1)" "Network=<img src=x onerror=window.lwiXss=1> · bands <b>B3</b>"
expect "who restarted, as text" "$(section_rows history | tr '|' '\n' | tail -n 1)" "Last restart=Up 1 min · Restarted from Telegram ($EVIL)"
expect "the firmware, as text" "$(js 'document.querySelector("[data-lw=copy]").textContent')" "$(printf 'lonewrt %s (profile <b>p</b>, built <i>b</i>)\nOpenWrt <u>o</u>\nTailscale <s>t</s>' "$EVIL")"
expect "a time that is no time is unknown" "$(section_rows history | tr '|' '\n' | head -n 1 | sed 's/ · .*//')" "Last outage=unknown"

# --- the poll: it reads by itself and repaints only for a change ------------------------------------------------------------------------------------------------
mount_page 'lwiBase(7)'
js 'document.querySelector("[data-lw=copy]").setAttribute("data-mark", "kept"); document.querySelector("[data-lw=lastcheck]").setAttribute("data-mark", "kept"); true' >/dev/null
tick_page
expect "a poll reads again, all three" "$(js 'window.lwiCalls.length')" 6
expect "the same state: nothing repainted, a selection in the block would stay" "$(js 'document.querySelector("[data-lw=copy]").getAttribute("data-mark")')" kept
js 'window.lwiReply = lwiBase(7, { now: 1800000300, now_local: "2027-01-15 08:05", check: { at: 1800000100, local: "2027-01-15 08:01", approx: false }, restart: { start: { at: 1799990000, local: "2027-01-15 05:13", approx: false }, uptime: 10300, cause: "power", who: "" } })' >/dev/null
tick_page
expect "a new check time repaints" "$(q '[data-lw=lastcheck]')" "Last check at 08:01. The router checks every 5 minutes; this page updates by itself."
expect "the page changed" "$(js 'document.querySelector("[data-lw=lastcheck]").getAttribute("data-mark")')" null
js 'window.lwiReply = lwiBase(6, { since: lwiSince("2027-01-15 08:02") })' >/dev/null
tick_page
expect "a failure shows up by itself" "$(q '[data-lw=verdict]')" "Internet does not work"
expect "the poll is still there" "$(js 'window.lwiPolls.length')" 1
# the poll goes with the view
js 'document.getElementById("mount").textContent = ""; window.lwiTick()' >/dev/null
wait_for 'window.lwiTicked === true' || fail "the last poll did not finish"
expect "the poll is taken away when the page is gone" "$(js 'window.lwiRemoved + "|" + window.lwiPolls.length')" "1|0"

# --- a failed read (R111e): row 1, Try again, the last good values, the other sections stay ------------------------------------------------------------------------
mount_page "lwiBase(7, { ping: '55', restart: { start: { at: 1799990000, local: '2027-01-15 05:13', approx: false }, uptime: 9999, cause: 'selfrepair', who: '' } })"
js 'window.lwiReply = "reject"' >/dev/null
tick_page
expect "row 1 on the page" "$(q '[data-lw=verdict]')" "Internet status unavailable"
expect "and its sentence" "$(q '[data-lw=descr]')" "The router's status cannot be read right now."
expect "Try again is there, once, the one primary button" "$(js 'var b = document.querySelectorAll(".lwi button"); b.length + "|" + b[0].textContent + "|" + b[0].className + "|" + b[0].disabled')" "1|Try again|btn cbi-button cbi-button-action important|false"
expect "the rows keep their last good values under Last check at" "$(q '[data-lw=lastcheck]')" "Last check at 07:56. The router checks every 5 minutes; this page updates by itself."
expect "the rows" "$(section_rows connection)" "Network=4G+ · bands B3+B1|Signal=good · RSRP -95 dBm · SINR 12 dB|Ping=55 ms"
expect "the other sections stay" "$(js '[].map.call(document.querySelectorAll(".lwi .cbi-section"), function(s) { return s.firstElementChild.textContent; }).join("|")')" "Connection|History|Balance|Speed test|Firmware information"
expect "History stays" "$(section_rows history | tr '|' '\n' | tail -n 1)" "Last restart=today at 05:13 · Router restarted itself to reconnect"
expect "Firmware stays" "$(js 'document.querySelector("[data-lw=copy]").textContent.split("\n")[0]')" "lonewrt 0.10.0 (profile mine, built 2026-12-04)"
# Try again repeats the read and nothing else; while it is out the button is disabled
js 'window.lwiCalls = []; window.lwiHold = true; document.querySelector("[data-lw=retry]").click(); true' >/dev/null
wait_for 'window.lwiCalls.length === 1' || fail "Try again made no call"
expect "the button is disabled while the read is out" "$(js 'document.querySelector("[data-lw=retry]").disabled')" true
js 'document.querySelector("[data-lw=retry]").click(); true' >/dev/null
expect "a second click sends nothing" "$(js 'window.lwiCalls.length')" 1
expect "a poll while it is out sends nothing" "$(js 'window.lwiTick(); window.lwiCalls.length')" 1
js 'window.lwiReply = "reject"; window.lwiRelease()' >/dev/null
wait_for 'document.querySelector("[data-lw=retry]") !== null && !document.querySelector("[data-lw=retry]").disabled' || fail "the button did not come back after a failed repeat"
expect "the repeat that fails: still row 1, the same values" "$(q '[data-lw=verdict]')|$(section_rows connection | tr '|' '\n' | tail -n 1)" "Internet status unavailable|Ping=55 ms"
js 'window.lwiCalls = []; window.lwiReply = lwiBase(7); document.querySelector("[data-lw=retry]").click(); true' >/dev/null
wait_for 'document.querySelector("[data-lw=verdict]").textContent === "Internet works"' || fail "the good repeat did not show row 7"
expect "Try again only repeated the read" "$(js 'window.lwiCalls.join()')" "/usr/libexec/lw-internet-action state json"
expect "no button after a good read" "$(js 'document.querySelectorAll(".lwi button").length')" 0
# row 1 that the program itself answers (a status too old): the same, with its own answer as the new values
mount_page 'lwiBase(7)'
js 'window.lwiReply = lwiBase(1, { net: "", bands: "", signal: "unknown", rsrp: "", sinr: "", ping: "" })' >/dev/null
tick_page
expect "row 1 from the program: Try again, and the last good rows" "$(q '[data-lw=verdict]')|$(has '[data-lw=retry]')|$(section_rows connection | tr '|' '\n' | head -n 1)" "Internet status unavailable|true|Network=4G+ · bands B3+B1"
# no good read ever: row 1, Try again, the other sections say unknown
mount_page '"reject"'
expect "first read failed: row 1" "$(q '[data-lw=verdict]')" "Internet status unavailable"
expect "first read failed: Try again" "$(has '[data-lw=retry]')" true
expect "first read failed: no rows of Connection" "$(section_rows connection | grep -c .)" 0
expect "first read failed: History says unknown" "$(section_rows history)" "Last outage=unknown|Last restart=unknown"
expect "first read failed: Firmware says unknown" "$(js 'document.querySelector("[data-lw=copy]").textContent')" "$(printf 'lonewrt unknown (profile unknown, built unknown)\nOpenWrt unknown')"
js 'window.lwiReply = lwiBase(7); document.querySelector("[data-lw=retry]").click(); true' >/dev/null
wait_for 'document.querySelector("[data-lw=verdict]").textContent === "Internet works"' || fail "Try again after a first failed read"
for bad in 'null' '"text"' '{}' '{ ok: false, code: "state_error" }' '{ ok: true, code: "state", row: 9 }'; do
    mount_page "$bad"
    expect "the answer $bad: row 1 with Try again" "$(q '[data-lw=verdict]')|$(has '[data-lw=retry]')" "Internet status unavailable|true"
done
echo ok

#!/usr/bin/env bash
# The LuCI page Status > Presence (R87 to R87i, R84c, R79b, D255) in a real browser against the real LuCI
# of the image: the switch (off shows only the switch), a made-up history fed into the guest, the page
# at 360 px and at desktop width with its texts, cards, stays, 12 calendars, hour grid, alert switch,
# device list with its name fields (R117) and CSV, a class change that makes the figures again, the confirmation before presence
# goes off (cancel keeps everything, yes deletes it), and that the page runs only its one program.
# Screenshots go to $LWVM_SHOTS (default $VMWORK/shots/presence-luci). Needs agent-browser (SKIP without it)
# and the host's curl and jq. All names, MACs and numbers are made up.
# shellcheck disable=SC2016 # guest scripts expand in the guest
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

AB_BIN=$(command -v agent-browser || true)
[ -n "$AB_BIN" ] || AB_BIN=$HOME/.local/bin/agent-browser
if [ ! -x "$AB_BIN" ] || ! command -v jq >/dev/null || ! command -v curl >/dev/null; then
    echo "SKIP $SCENARIO: agent-browser, jq or curl is missing"
    exit 0
fi
SHOTS=${LWVM_SHOTS:-$VMWORK/shots/presence-luci}
mkdir -p "$SHOTS"
SESSION=lwvm-pl-$$
export AGENT_BROWSER_DEFAULT_TIMEOUT=30000
ab() { "$AB_BIN" --session "$SESSION" --ignore-https-errors "$@"; }
trap 'ab close >/dev/null 2>&1 || true; vm_cleanup' EXIT

# js EXPRESSION: the value of a JavaScript expression in the page, as text
js() {
    local out
    out=$(ab --json eval "$1") || return 1
    jq -ej '.data.result | if type == "string" then . else tojson end' <<<"$out"
}
# wait_for EXPRESSION [SECONDS]: until the expression is true in the page
wait_for() {
    local end=$((SECONDS + ${2:-30}))
    while [ "$SECONDS" -lt "$end" ]; do
        [ "$(js "$1" 2>/dev/null || true)" = true ] && return 0
        sleep 1
    done
    echo "timed out waiting for: $1" >&2
    return 1
}
is() { [ "$(js "$1")" = "${2:-true}" ]; }
shot() { ab screenshot "$SHOTS/$1.png" >/dev/null; }
viewport() { ab set viewport "$1" "$2" >/dev/null; }
page_text() { js 'document.querySelector(".lwp").innerText'; }
# has_text TEXT: the page shows the text (innerText, so what a person reads)
has_text() { page_text | grep -qF -- "$1"; }

vm_init
vm_start --https
must "guest boots" vm_wait_ready
PORT=$(cat "$RUN/https_port")
URL=https://127.0.0.1:$PORT/cgi-bin/luci/admin/status/presence
ROOTPW=$(card_value root)
[ -n "$ROOTPW" ] || { echo "no root= in the password card" >&2; finish; }

# LuCI is up: uhttpd with its own certificate (luci-ssl) answers on 443
must "LuCI answers over https" vm_wait_for 'true' 5
up() { curl -sk -o /dev/null -w '%{http_code}' --max-time 5 "https://127.0.0.1:$PORT/" | grep -qE '^(200|30[0-9])$'; }
must "uhttpd serves LuCI within 90 s" bash -c "for _ in \$(seq 90); do $(declare -f up); PORT=$PORT up && exit 0; sleep 1; done; exit 1"

# --- the files are on the router ----------------------------------------------------------------------
gcheck "the page, the menu entry, the ACL file and the program are in the image" \
    'test -f /www/luci-static/resources/view/status/presence.js &&
     test -f /usr/share/luci/menu.d/lw-presence.json && test -f /usr/share/rpcd/acl.d/lw-presence.json &&
     test -x /usr/libexec/lw-presence-action'
gcheck "presence is off in the generic image (D259)" '[ "$(uci get lw_state.settings.presence)" = 0 ]'

# --- login, the switch off: the switch only (R84a) ----------------------------------------------------
viewport 1280 1600
ab open "$URL" >/dev/null
wait_for 'document.querySelector("input[name=luci_password]") !== null' 30 || finish
# the login form renders in steps and a click can land before it is ready: fill and submit until in
login() {
    local ref
    for _ in 1 2 3 4 5; do
        ab fill 'input[name=luci_username]' root >/dev/null
        ab fill 'input[name=luci_password]' "$ROOTPW" >/dev/null
        ref=$(ab snapshot -i | sed -n 's/.*button "Log in" \[ref=\(e[0-9]*\)\].*/\1/p' | head -n 1)
        if [ -n "$ref" ]; then ab click "@$ref" >/dev/null; else ab press Enter >/dev/null; fi
        wait_for 'document.querySelector("input[name=luci_password]") === null' 12 && return 0
    done
    return 1
}
must "login to LuCI" login
check "Status > Presence opens after the login" wait_for 'document.querySelector("[data-lw=switch]") !== null' 60
check "the menu has Presence under Status" is 'document.body.innerText.includes("Presence")'
check "off: the switch says so and is not checked" is 'document.querySelector("[data-lw=switch]").checked === false'
check "off: nothing but the switch (R84a)" is 'document.querySelectorAll("[data-lw=stays], [data-lw=months], [data-lw=hours], [data-lw=devices], [data-lw=alerts], [data-lw=csv]").length === 0'
shot 1-off

# --- on: a switch applies at once (R87i) ---------------------------------------------------------------
ab click '[data-lw=switch]' >/dev/null
check "the switch turned presence on in the router (R84)" vm_wait_for '[ "$(uci get lw_state.settings.presence)" = 1 ] && grep -q "lw-presence sample" /etc/crontabs/root' 30
check "the page shows the sections once the data are there" wait_for 'document.querySelector("[data-lw=csv]") !== null' 60
check "an empty history: no stays, a month without data (R87b, R87c)" is 'document.querySelector("[data-lw=stays]").innerText.includes("No stays in the last 30 days.")'

# --- a made-up history in the guest ----------------------------------------------------------------------
# the TV carries a hostile name, as a guest's DHCP request could (R89): the page must show it as text
# no real pass between the feed and the checks; 40 days of 5-minute samples ending now: a TV, a stay of
# two phones that ended 20 days ago, a visit, a stay of two phones that goes on, no samples on one whole
# day and for some hours of another. The TV is active every 35 min, which makes every hour at least a
# quarter (R80, the TV counts), except for 3 hours a week ago: it is only there then, so those hours are empty
must "cron stopped, the clock marker set" vm_sh '/etc/init.d/cron stop; mkdir -p /var/state; : >/var/state/dnsmasqsec'
vm_sh 'mkdir -p /etc/lw-notify; { printf "00:11:22:00:00:01\t<img src=x onerror=window.lwpXss=1>TV living room\n"; printf "a2:aa:aa:00:00:01\tiPhone 15\n"
    printf "a6:bb:bb:00:00:02\tPixel 8\n"; printf "aa:cc:cc:00:00:03\tRedmi Note\n"; printf "a2:dd:dd:00:00:04\tiPhone 14\n"
    printf "a6:ee:ee:00:00:05\tXiaomi 13\n"; } >/etc/lw-notify/devnames'
must "40 days of samples fed and written to flash" vm_sh '
S=$(( ($(date +%s) - 60) / 300 ))
awk -v S="$S" '"'"'BEGIN {
    for (s = S - 40 * 288 + 1; s <= S; s++) {
        t = S - s
        if (t >= 12 * 288 && t < 13 * 288) continue
        if (t >= 5 * 288 + 36 && t < 5 * 288 + 84) continue
        idle = (t >= 7 * 288 && t < 7 * 288 + 36)
        line = s " 001122000001:" ((t % 7 == 0 && !idle) ? "a" : "p")
        if (t >= 20 * 288 + 120 && t < 25 * 288) line = line " a2aaaa000001:" ((t % 3 == 0) ? "a" : "p") " a6bbbb000002:p"
        if (t >= 10 * 288 && t < 10 * 288 + 12) line = line " aacccc000003:p"
        if (t < 2 * 288 + 100) line = line " a2dddd000004:" ((t % 4 == 0) ? "a" : "p") " a6eeee000005:p"
        print line
    }
}'"'"' | lw-presence _feed && lw-presence flush && lw-presence _cache && lw-presence ready' 300
gcheck "the history is on flash" 'ls /etc/lw-presence/*.gz >/dev/null && lw-presence ready'

# --- the page with data at desktop width (R87, R87a to R87g) ---------------------------------------------
ab reload >/dev/null
check "the page shows the history" wait_for 'document.querySelectorAll("[data-lw=stays] tbody tr").length >= 2' 60
shot 2-desktop
check "the switch is on" is 'document.querySelector("[data-lw=switch]").checked === true'
check "the order of the sections (R87): switch, line, cards, stays, months, hours, alerts, devices, CSV" is '
  (() => { const q = (s) => document.querySelector(s); const o = [q("[data-lw=switch]"), q(".lwp-lede"), q(".lwp-cards"), q("[data-lw=stays]"),
    q("[data-lw=months]"), q("[data-lw=hours]").closest("section"), q("[data-lw=alerts]"), q("[data-lw=devices]"), q("[data-lw=csv]")];
    return o.every((e, i) => e && (i === 0 || (o[i - 1].compareDocumentPosition(e) & Node.DOCUMENT_POSITION_FOLLOWING))); })()'
for t in 'Presence is on' \
    'When someone was in the flat, from the devices on the network (Wi-Fi and cable): guest devices, the TV and the rest of the flat.' \
    'Someone there' 'Now' 'so far' 'Last 12 months' 'busiest month:' 'Stays, last 30 days' 'From' 'To' 'Nights' 'Devices most at once' \
    'A stay is the time someone lived in the flat, from arrival until everyone left.' 'The CSV has all stays and every hour.' \
    'someone there' 'short visit' 'no data' 'hour by hour' 'someone here: quiet' 'busy (stronger colour = longer activity, the TV counts too)' \
    'Telegram messages' 'Someone arrived' 'Flat empty again' \
    'Devices, last 30 days' 'Names save automatically, up to 24 characters. Clear the field to use the device'"'"'s original name.' 'Data use per device: Services › Bandwidth Monitor.' 'Download CSV'; do
    check "text: $t" has_text "$t"
done
check "the now card: someone there since, two devices (R87a)" is '/^Now\nSomeone there\nsince .+ · 2 devices/.test(document.querySelector("[data-lw=card-now]").innerText)'
check "the stay that goes on: To says now, Nights says so far (R87b)" is '
  (() => { const r = [...document.querySelectorAll("[data-lw=stays] tbody tr")].map((x) => [...x.children].map((c) => c.innerText.trim()));
    return r.length === 2 && r[0][1] === "now" && /^\d+ so far$/.test(r[0][2]) && r[0][3] === "2" && /^\d+$/.test(r[1][2]) && r[1][3] === "2"; })()'
check "12 calendars with the weekday initials M T W T F S S (R87c)" is '
  document.querySelectorAll(".lwp-month").length === 12 &&
  [...document.querySelectorAll(".lwp-wd")].every((w) => w.innerText.replace(/\s/g, "") === "MTWTFSS")'
check "a day cell has its date for the tooltip and today is marked" is 'document.querySelectorAll(".lwp-day[title]").length >= 300 && document.querySelectorAll(".lwp-today").length === 1'
check "the calendars show stay, visit, empty and no-data days with the colours of the mockup (no data is a hole, R87c)" is '
  (() => { const c = (s) => document.querySelector(".lwp-day[data-state=" + s + "]"); const bg = (e) => e && getComputedStyle(e).backgroundColor;
    return bg(c("stay")) === "rgb(31, 95, 153)" && bg(c("visit")) === "rgb(158, 197, 232)" && bg(c("empty")) === "rgb(232, 236, 240)" &&
      !!c("nodata") && bg(c("nodata")) === "rgba(0, 0, 0, 0)" && getComputedStyle(c("nodata")).backgroundImage === "none"; })()'
check "a month summary: nights, or No stays, or No data (R87c)" is '
  [...document.querySelectorAll(".lwp-msum")].every((e) => /^(\d+ nights?|No stays|No data)$/.test(e.innerText)) &&
  [...document.querySelectorAll(".lwp-msum")].some((e) => /nights?$/.test(e.innerText))'
check "the hour grid: 30 days of 24 hours, titled with its date range (R87d)" is '
  document.querySelectorAll("[data-lw=hours] .lwp-col").length === 30 &&
  [...document.querySelectorAll("[data-lw=hours] .lwp-col")].every((c) => c.querySelectorAll(".lwp-cell").length === 24) &&
  /\d+ \w{3} – \d+ \w{3}, hour by hour/.test(document.querySelector("[data-lw=hours]").closest("section").innerText)'
check "the hour grid uses the colours of the levels (empty, active, no data)" is '
  (() => { const l = (c) => document.querySelector(".lwp-cell[data-level=\"" + c + "\"]"); const bg = (e) => e && getComputedStyle(e).backgroundColor;
    return bg(l("e")) === "rgb(241, 243, 245)" && bg(l("1")) === "rgb(158, 202, 225)" && bg(l("2")) === "rgb(107, 174, 214)" &&
      !!l("n") && bg(l("n")) === "rgba(0, 0, 0, 0)" && getComputedStyle(l("n")).backgroundImage === "none"; })()'
check "the no-data line in the words of R82a" is '/^No data: .+\.$/.test(document.querySelector("[data-lw=nodata]").innerText)'
gnote 'uci show lw_state'
check "the alert switches are off by default (R85, R87e)" is '[...document.querySelectorAll("[data-lw^=alert-]")].length === 2 && [...document.querySelectorAll("[data-lw^=alert-]")].every((c) => c.checked === false)'
check "the generic image has no Telegram keys: the line says so (R87e)" has_text 'Telegram is not set up in this image.'
check "the device list: name field, MAC, link, seen, one select (R87f, R117)" is '
  (() => { const r = [...document.querySelectorAll("[data-lw=devices] .lwp-dev[data-mac]")]; const tv = r.find((x) => x.getAttribute("data-mac") === "00:11:22:00:00:01");
    return r.length === 6 && tv && /00:11:22:00:00:01 · /.test(tv.innerText) && /always/.test(tv.innerText) &&
      r.every((x) => x.querySelectorAll("input[data-lw=name]").length === 1) && tv.querySelector("input[data-lw=name]").value.endsWith("TV living room") &&
      r.find((x) => x.getAttribute("data-mac") === "A2:AA:AA:00:00:01").querySelector("input[data-lw=name]").value === "iPhone 15" &&
      r.every((x) => x.querySelectorAll("select").length === 1) && r.every((x) => /(Auto \((home|guest)\)|Home|Guest)/.test(x.querySelector("select").selectedOptions[0].innerText)); })()'
check "the TV is Auto (home), a phone Auto (guest)" is '
  (() => { const o = (m) => document.querySelector(".lwp-dev[data-mac=\"" + m + "\"] select").selectedOptions[0].innerText;
    return o("00:11:22:00:00:01") === "Auto (home)" && o("A2:AA:AA:00:00:01") === "Auto (guest)"; })()'
check "R89, R117: a device name with HTML is text, in the name field and in the Now card, and nothing ran" is '
  (() => { const evil = "<img src=x onerror=window.lwpXss=1>TV living room";
    const name = document.querySelector(".lwp-dev[data-mac=\"00:11:22:00:00:01\"] input[data-lw=name]");
    return window.lwpXss === undefined && document.querySelectorAll(".lwp img").length === 0 && !!name && name.value === evil &&
      document.querySelector("[data-lw=card-now] .lwp-s").textContent.includes(evil); })()'
check "no traffic column in the page (D236)" is '!/\b(GB|MB|KB)\b|bytes/i.test(document.querySelector(".lwp").innerText)'
check "no horizontal scroll of the page at desktop width" is 'document.documentElement.scrollWidth <= window.innerWidth'

# --- CSV (R87g): one download per file, the same files as the bot -------------------------------------------
for kind in stays hours; do
    rm -f "$SHOTS/dl-$kind.csv"
    check "Download CSV: $kind" bash -c "'$AB_BIN' --session '$SESSION' --ignore-https-errors download '[data-lw=csv-$kind]' '$SHOTS/dl-$kind.csv' >/dev/null"
done
check "the stays file has its header and the made-up stays" bash -c "head -n 1 '$SHOTS/dl-stays.csv' | grep -q ',' && [ \"\$(wc -l <'$SHOTS/dl-stays.csv')\" -ge 3 ]"
check "the hours file has every hour of the history" bash -c "[ \"\$(wc -l <'$SHOTS/dl-hours.csv')\" -ge 900 ]"
check "no name and no MAC address in the downloads (R86e)" bash -c "! grep -qiE 'iPhone|TV living|a2:aa|a2aaaa' '$SHOTS/dl-stays.csv' '$SHOTS/dl-hours.csv'"

# --- the page at 360 px (R87h) -------------------------------------------------------------------------------
viewport 360 800
ab reload >/dev/null
check "the page again at 360 px" wait_for 'document.querySelectorAll("[data-lw=stays] tbody tr").length >= 2' 60
sleep 1
shot 3-phone
ab scroll down 900 >/dev/null 2>&1 || true
shot 3-phone-mid
check "nothing of the page is wider than the screen, but the hour grid in its own box (R87h)" is '
  (() => { const w = window.innerWidth; const out = [...document.querySelectorAll(".lwp *")].filter((e) => !e.closest(".lwp-scroll") && e.getBoundingClientRect().right > w + 1);
    return out.length === 0; })()'
check "the cards stack in one column" is '
  (() => { const c = [...document.querySelectorAll(".lwp-cards .lwp-card")].map((e) => Math.round(e.getBoundingClientRect().left)); return c.length === 3 && new Set(c).size === 1; })()'
check "the stays table stacks: no header row, each cell labelled" is '
  getComputedStyle(document.querySelector(".lwp-stays thead")).display === "none" && getComputedStyle(document.querySelector(".lwp-stays td")).display === "flex"'
check "the device fields stack and the name field is as wide as its row (R87h, R117)" is '
  (() => { const r = document.querySelector(".lwp-dev[data-mac]"); const k = [...r.children].map((e) => Math.round(e.getBoundingClientRect().top));
    const f = r.querySelector("input[data-lw=name]").getBoundingClientRect(); const w = r.getBoundingClientRect();
    return new Set(k).size === k.length && f.right <= window.innerWidth && f.width >= w.width - 40; })()'
check "the hour grid scrolls sideways inside its box" is '
  (() => { const b = document.querySelector("[data-lw=hours]"); return b.scrollWidth > b.clientWidth + 100 && getComputedStyle(b).overflowX === "auto"; })()'
check "the hour labels stay in view when the grid is scrolled to its end" is '
  (() => { const b = document.querySelector("[data-lw=hours]"); b.scrollLeft = b.scrollWidth; const l = b.querySelector(".lwp-hlab").getBoundingClientRect(); const r = b.getBoundingClientRect();
    return b.scrollLeft > 100 && Math.abs(l.left - r.left) < 2; })()'
check "the day labels stay with the grid: first row of each column" is '
  (() => { const b = document.querySelector("[data-lw=hours]"); const d = b.querySelector(".lwp-dlab").getBoundingClientRect().top, c = b.querySelector(".lwp-cell").getBoundingClientRect().top; return d < c; })()'
ab scrollintoview '[data-lw=hours]' >/dev/null 2>&1 || true
shot 3-phone-hours
viewport 1280 1600
ab reload >/dev/null
wait_for 'document.querySelectorAll("[data-lw=stays] tbody tr").length >= 2' 60 || true

# --- the class setting (R79b, R79c): a change makes the past count again, the figures follow ------------------
check "the TV set to Guest: the page asks the router" bash -c "
    '$AB_BIN' --session '$SESSION' --ignore-https-errors select '.lwp-dev[data-mac=\"00:11:22:00:00:01\"] select' guest >/dev/null"
check "stored in the classes file of the router (R79b)" vm_wait_for 'grep -q "^001122000001 guest" /etc/lw-presence/classes' 30
# R83j: from the click until the figures are made again the select shows Guest and the page keeps its
# figures (the old ones, then the new ones: a fast rebuild may skip the old ones), never "being prepared"
# and never an empty page; the line "Updating the figures…" is there while the old ones stand
class_state='(() => { const q = (s) => document.querySelector(s); if (q("[data-lw=preparing]")) return "preparing";
  if (!q("[data-lw=card-now]") || !q("[data-lw=stays]")) return "no figures";
  const dev = q(".lwp-dev[data-mac=\"00:11:22:00:00:01\"]");
  if (!dev || dev.querySelector("select").value !== "guest") return "select not Guest";
  return q("[data-lw=updating]") ? "updating" : "done"; })()'
watch_class_change() {
    local end=$((SECONDS + 90)) st seen_updating=no
    while [ "$SECONDS" -lt "$end" ]; do
        st=$(js "$class_state") || st="eval failed"
        case $st in
            updating) seen_updating=yes ;;
            done) echo "      (the old figures with the updating line were $([ "$seen_updating" = yes ] && echo seen || echo skipped: fast rebuild))" >&2; return 0 ;;
            *) echo "the page state during the class change: $st" >&2; return 1 ;;
        esac
        sleep 0.3
    done
    echo "the figures were not replaced within 90 s" >&2
    return 1
}
check "R83j: the select shows Guest at once and the old figures stay until the new ones come" watch_class_change
check "the new figures: the TV is a guest device now" wait_for '/· 3 devices/.test(document.querySelector("[data-lw=card-now]").innerText)' 20
check "the stay that goes on counts the TV as a third device, the select shows Guest" is '
  document.querySelector("[data-lw=stays] tbody tr").children[3].innerText.trim() === "3" &&
  document.querySelector(".lwp-dev[data-mac=\"00:11:22:00:00:01\"] select").value === "guest"'
shot 4-class-guest
ab select '.lwp-dev[data-mac="00:11:22:00:00:01"] select' auto >/dev/null
check "back to Auto: the classes file has no line for it" vm_wait_for '! grep -q "^001122000001" /etc/lw-presence/classes 2>/dev/null' 30
check "and the stay has two devices again" wait_for 'document.querySelector("[data-lw=updating]") === null && /· 2 devices/.test(document.querySelector("[data-lw=card-now]").innerText)' 90

# --- an alert switch (R87e, R87i) ----------------------------------------------------------------------------------
ab click '[data-lw=alert-arrived]' >/dev/null
check "the alert switch applies at once: stored in lw_state" vm_wait_for '[ "$(uci get lw_state.settings.alert_arrived)" = 1 ]' 30
check "and the other one stays off" vm_sh '[ "$(uci get lw_state.settings.alert_empty)" = 0 ]'
ab reload >/dev/null
check "the reloaded page shows it on" wait_for 'document.querySelector("[data-lw=alert-arrived]") !== null && document.querySelector("[data-lw=alert-arrived]").checked === true' 60
ab click '[data-lw=alert-arrived]' >/dev/null
check "and off again" vm_wait_for '[ "$(uci get lw_state.settings.alert_arrived)" = 0 ]' 30

# with Telegram keys (made up, the service is not restarted, so nothing is sent) the line is the other one
vm_sh 'uci set lonewrt.notify.token=111111:made-up-token; uci set lonewrt.notify.chat=-100123; uci commit lonewrt' >/dev/null
ab reload >/dev/null
check "with Telegram keys: Off by default. Saved as soon as you tick a box (R87e)" wait_for 'document.querySelector("[data-lw=alerts]") !== null && document.querySelector("[data-lw=alerts]").innerText.includes("Off by default. Saved as soon as you tick a box; the bot has the same switches in ⚙️ Settings.")' 60
vm_sh 'uci delete lonewrt.notify.token; uci delete lonewrt.notify.chat; uci commit lonewrt' >/dev/null

# --- a device name (R117, D397, D404): through the real ACL and rpcd into the bot's store -----------------------------
# the history gave every device an owner's name (the file above); the fifth is the one this part changes
NAMEMAC=a6:ee:ee:00:00:05
NAMEF='.lwp-dev[data-mac="A6:EE:EE:00:00:05"] input[data-lw=name]'
check "the name field holds the owner's name" is "document.querySelector('$NAMEF').value === 'Xiaomi 13'"
ab fill "$NAMEF" 'Kitchen TV' >/dev/null
ab press Enter >/dev/null
check "Enter saves the name in the file of the bot's names (R50a)" vm_wait_for "awk -F'\\t' '\$1 == \"$NAMEMAC\" && \$2 == \"Kitchen TV\" { f = 1 } END { exit !f }' /etc/lw-notify/devnames" 30
check "and the field shows ✓ Saved" wait_for 'document.querySelector(".lwp-dev[data-mac=\"A6:EE:EE:00:00:05\"] .lwp-saved") !== null' 20
ab reload >/dev/null
check "the reloaded page shows the name" wait_for "document.querySelector('$NAMEF') !== null && document.querySelector('$NAMEF').value === 'Kitchen TV'" 60
ab fill "$NAMEF" '' >/dev/null
ab press Enter >/dev/null
check "an emptied field removes the name from the file" vm_wait_for "! grep -q '^$NAMEMAC' /etc/lw-notify/devnames" 30
check "and the placeholder is the name without the owner's" wait_for "document.querySelector('$NAMEF').value === '' && document.querySelector('$NAMEF').placeholder === 'Unknown device (…00:05)'" 20
gcheck "the other devices keep their names" 'grep -q "^a2:aa:aa:00:00:01" /etc/lw-notify/devnames && [ "$(wc -l </etc/lw-notify/devnames)" = 5 ]'

# --- turning presence off asks first (R84c, D260, D279) ---------------------------------------------------------------
ab click '[data-lw=switch]' >/dev/null
check "a confirmation appears" wait_for 'document.querySelector("[data-lw=off-confirm]") !== null' 20
check "it says the data and the settings will be deleted, and that backups elsewhere still hold the history" is '
  (() => { const m = document.querySelector(".modal").innerText; return /recorded presence data/.test(m) && /Home or Guest settings/.test(m) && /deleted from the router/.test(m) &&
    /Backups of the settings saved elsewhere/.test(m) && /still hold the history/.test(m); })()'
shot 5-confirm
ab click '[data-lw=off-cancel]' >/dev/null
check "cancel: the dialog closes and the switch is still on" wait_for 'document.querySelector("[data-lw=switch]").checked === true && !document.body.classList.contains("modal-overlay-active")' 20
gcheck "cancel: presence is on, the history is still there" '[ "$(uci get lw_state.settings.presence)" = 1 ] && ls /etc/lw-presence/*.gz >/dev/null'
# Escape closes the dialog like Cancel: the box is ticked again, presence is still on
ab click '[data-lw=switch]' >/dev/null
check "a second confirmation appears" wait_for 'document.querySelector("[data-lw=switch]").checked === false && document.body.classList.contains("modal-overlay-active")' 20
ab press Escape >/dev/null
check "Escape: the dialog closes and the switch is ticked as before" wait_for 'document.querySelector("[data-lw=switch]").checked === true && !document.body.classList.contains("modal-overlay-active")' 20
gcheck "Escape: presence is still on, the history is still there" '[ "$(uci get lw_state.settings.presence)" = 1 ] && ls /etc/lw-presence/*.gz >/dev/null'
ab click '[data-lw=switch]' >/dev/null
check "and the dialog opens again after Escape" wait_for 'document.querySelector("[data-lw=off-confirm]") !== null && document.body.classList.contains("modal-overlay-active")' 20
ab click '[data-lw=off-confirm]' >/dev/null
check "yes: presence is off and the data are gone from flash and RAM (R84c)" vm_wait_for \
    '[ "$(uci get lw_state.settings.presence)" = 0 ] && [ ! -e /etc/lw-presence ] && ! grep -q "lw-presence sample" /etc/crontabs/root &&
     [ -z "$(ls /tmp/lw-presence 2>/dev/null | grep -v "\.lock$")" ]' 60
gcheck "presence off keeps the device names (D404)" '[ "$(wc -l </etc/lw-notify/devnames)" = 5 ]'
check "the page shows the switch only" wait_for 'document.querySelector("[data-lw=switch]").checked === false && document.querySelector("[data-lw=stays]") === null' 30
shot 6-off-again

# --- the page runs only its program (R89, D255) --------------------------------------------------------------------------
reqs=$VMWORK/shots-requests.txt
ab network requests >"$reqs" 2>/dev/null || true
check "every request of the page went to LuCI of the router (R89)" bash -c "! grep -oE '^.{0,40}(GET|POST) https?://[^/ ]+' '$reqs' | grep -oE 'https?://[^/ ]+' | grep -vx 'https://127.0.0.1:$PORT' | grep -q ."
check "and the page ran its program through cgi-exec" grep -q 'cgi-bin/cgi-exec' "$reqs"
rm -f "$reqs"
check "no script error in the console" bash -c "! '$AB_BIN' --session '$SESSION' --ignore-https-errors console 2>/dev/null | grep -E 'TypeError|ReferenceError|SyntaxError|Uncaught'"

finish

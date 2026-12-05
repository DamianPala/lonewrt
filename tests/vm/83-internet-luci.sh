#!/usr/bin/env bash
# The Overview widget Internet and the page Status > Internet (R109 to R111e, R110a, D391, D401) on the generic
# image with the real LuCI, rpcd, cgi-io and uhttpd: the files are in the image and the menu entry shows for a
# session with read access and not for one without the group; the program's JSON for a failure planted in the
# guest (a status, a failure state, a signal log line, an outage record, a build file) matches the planted values
# through real sessions, a read-only session included (D401: nothing here needs write access), and a session
# without the group or without a session is refused by the router itself (HTTP 403). With agent-browser the
# read-only session then opens Overview (the widget stands above System and says what the records say, row 6),
# follows the link to Status > Internet (sections, rows, firmware block), sees row 1 when the failure state
# cannot be read and row 6 again when it can (R110a), and the page fits 360 px. The modem is a stand-in and the
# cron is stopped, so nothing rewrites the planted files. Needs curl and jq on the host (SKIP without them); the
# browser part is skipped with a note when agent-browser is missing. All numbers and names are made up.
# shellcheck disable=SC2016 # guest scripts expand in the guest
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

if ! command -v curl >/dev/null || ! command -v jq >/dev/null; then
    echo "SKIP $SCENARIO: curl or jq is missing"
    exit 0
fi
AB_BIN=$(command -v agent-browser || true)
[ -n "$AB_BIN" ] || AB_BIN=$HOME/.local/bin/agent-browser
BROWSER=1
[ -x "$AB_BIN" ] || BROWSER=0
SESSION=lwvm-int-$$
export AGENT_BROWSER_DEFAULT_TIMEOUT=30000
ab() { "$AB_BIN" --session "$SESSION" --ignore-https-errors "$@"; }
trap 'ab close >/dev/null 2>&1 || true; vm_cleanup' EXIT

vm_init
vm_start --https
must "guest boots" vm_wait_ready
PORT=$(cat "$RUN/https_port")
BASE=https://127.0.0.1:$PORT
up() { curl -sk -o /dev/null -w '%{http_code}' --max-time 5 "$BASE/" | grep -qE '^(200|30[0-9])$'; }
wait_up() { for _ in $(seq 90); do up && return 0; sleep 1; done; return 1; }
must "uhttpd serves LuCI within 90 s" wait_up

# --- the files, in every image (R109) ---------------------------------------------------------------------------
gcheck "the page, the widget, the shared file, the menu entry, the ACL file and the program are in the image" \
    'test -f /www/luci-static/resources/view/status/internet.js && test -f /www/luci-static/resources/view/status/include/05_internet.js &&
     test -f /www/luci-static/resources/lw/internet.js && test -f /usr/share/luci/menu.d/lw-internet.json &&
     test -f /usr/share/rpcd/acl.d/lw-internet.json && test -x /usr/libexec/lw-internet-action'

# --- the records of a failure, planted in the guest; the cron stopped so nothing rewrites them ----------------------------------
must "cron stopped" vm_sh '/etc/init.d/cron stop'
# plant: a failure of class hang, 2 restarts of 6, first offline 10 min ago, one open outage, a signal line, a build file
plant() {
    vm_sh '
N=$(date +%s)
mkdir -p /var/state; : >/var/state/dnsmasqsec
printf "time=%s\nresult=offline\nnetwork=LTE\nfirst_offline=%s\n" "$N" "$((N - 600))" >/tmp/lw-link.status
printf "cycles=2\nreboots=2\nclass=hang\npassive=0\n" >/etc/wwan-recover.state
printf "state=open\nstart=%s\nntp=1\nid=lwvm-1\nrestarts=2\n" "$((N - 600))" >/etc/lw-link.outage
printf "%s zsnt=6 net=LTE-A_B3_(1800_MHz)_/_B1_(2100_MHz) pb=B3(1800_MHz) s1=B1(2100_MHz) rsrp=-95dBm rsrq=-10dB sinr=12dB rssi=-65dBm pci=157 loss=0%% rtt=41 wg_age=?\n" "$(date -d "@$((N - 120))" "+%Y-%m-%d_%H:%M:%S")" >/tmp/lw-signal.log
echo "$N" >/tmp/lwint.n'
}
must "a failure is planted" plant
gcheck "the planted files are in place" 'test -f /tmp/lw-link.status && test -f /etc/wwan-recover.state && test -f /tmp/lw-signal.log'
NOW=$(vm_sh 'cat /tmp/lwint.n' | tr -d '\r\n ')
SINCE_LOCAL=$(vm_sh "date -d @$((NOW - 600)) '+%Y-%m-%d %H:%M'" | tr -d '\r\n')
CHECK_LOCAL=$(vm_sh "date -d @$((NOW - 120)) '+%Y-%m-%d %H:%M'" | tr -d '\r\n')

# --- real sessions: write (everything), read only, and no group ------------------------------------------------------------------
PW=lwvm-luci-pass
HASH=$(openssl passwd -6 -salt lwvmtest "$PW")
must "three rpcd users: everything, read only, no group of ours" vm_sh "
for u in lwrw lwro lwno; do
    uci add rpcd login >/dev/null
    uci set rpcd.@login[-1].username=\$u
    uci set rpcd.@login[-1].password='$HASH'
done
uci add_list rpcd.@login[-3].read='*'; uci add_list rpcd.@login[-3].write='*'
uci add_list rpcd.@login[-2].read='*'
uci add_list rpcd.@login[-1].read=luci-base
uci commit rpcd && /etc/init.d/rpcd restart"
sleep 2
JAR=$VMWORK/run/$SCENARIO-jar
login() {
    rm -f "$JAR.$1"
    curl -sk -c "$JAR.$1" -o /dev/null --max-time 20 --data-urlencode "luci_username=$1" --data-urlencode "luci_password=$PW" "$BASE/cgi-bin/luci"
    awk '$6 ~ /^sysauth/ { print $7 }' "$JAR.$1" | tail -n 1
}
SID_RW=$(login lwrw) SID_RO=$(login lwro) SID_NO=$(login lwno)
check "three sessions of real LuCI logins" bash -c "[ -n '$SID_RW' ] && [ -n '$SID_RO' ] && [ -n '$SID_NO' ]"
ACT=/usr/libexec/lw-internet-action
exec_call() {
    CODE=$(curl -sk --max-time 70 -o "$RUN/body" -w '%{http_code}' --data-urlencode "sessionid=$1" --data-urlencode "command=$2" \
        --data-urlencode stderr=0 "$BASE/cgi-bin/cgi-exec") || CODE=000
    BODY=$(cat "$RUN/body" 2>/dev/null)
}
jqb() { printf '%s' "$BODY" | jq -r "$1"; }
not() { ! "$@"; }

# the menu entry (R109, D401): shown with read access, not without the group
menu_has() { curl -sk --max-time 20 -b "$JAR.$1" "$BASE/cgi-bin/luci/admin/menu" | jq -e '(.children.admin // .) | .children.status.children.internet | .title == "Internet" and .satisfied != false' >/dev/null; }
check "the menu of the write session has Status > Internet" menu_has lwrw
check "the menu of the read-only session has it too (D401)" menu_has lwro
check "the menu of the session without the group has not" not menu_has lwno

# the program's JSON through a real session matches what was planted
at_lines() { wc -l <"$RUN/modem/at.log" 2>/dev/null || echo 0; }
AT_BEFORE=$(at_lines)
exec_call "$SID_RO" "$ACT state"
check "read-only session: state is answered" bash -c "[ '$CODE' = 200 ] && [ \"\$(printf '%s' '$BODY' | jq -r .code)\" = state ]"
note "the state as the page gets it: $(printf '%s' "$BODY" | jq -c '{row, since: .since.local, repair, outage: .outage.state, net, bands, signal}')"
check "row 6: a failure of class hang, passive off (R110)" bash -c "[ \"\$(printf '%s' '$BODY' | jq -r .row)\" = 6 ]"
check "since is the first offline cycle" bash -c "[ \"\$(printf '%s' '$BODY' | jq -r '.since.at')\" = $((NOW - 600)) ] && [ \"\$(printf '%s' '$BODY' | jq -r '.since.local')\" = '$SINCE_LOCAL' ]"
check "self-repair: 2 of 6 restarts, the modem" bash -c "[ \"\$(printf '%s' '$BODY' | jq -r '[.repair.used, .repair.limit, .repair.cause, .repair.at_limit] | join(\" \")')\" = '2 6 hang false' ]"
check "the signal log line: the time, the network, the bands, the signal, the ping" bash -c "[ \"\$(printf '%s' '$BODY' | jq -r '[.check.local, .net, .bands, .signal, .rsrp, .sinr, .ping] | join(\"|\")')\" = '$CHECK_LOCAL|4G+|B3+B1|good|-95|12|41' ]"
check "the outage going on, with its start" bash -c "[ \"\$(printf '%s' '$BODY' | jq -r '[.outage.state, .outage.start.at, .outage.restarts] | join(\" \")')\" = 'open $((NOW - 600)) 2' ]"
FW_VERSION=$(vm_sh "sed -n 's/^version=//p' /etc/lw-build" | tr -d '\r\n')
check "the firmware block matches /etc/lw-build and the release" bash -c "[ \"\$(printf '%s' '$BODY' | jq -r '.firmware.version + \"|\" + .firmware.profile')\" = \"$FW_VERSION|generic\" ] && printf '%s' '$BODY' | jq -e '.firmware.openwrt | test(\"^[0-9]\")' >/dev/null"
exec_call "$SID_RW" "$ACT state"
check "write session: the same state" bash -c "[ '$CODE' = 200 ] && [ \"\$(printf '%s' '$BODY' | jq -r .row)\" = 6 ]"
# an exact command line only, and the router refuses without the group or a session (R109c, D401)
refused() { # SID COMMANDLINE WHAT
    exec_call "$1" "$2"
    check "$3: refused by the router (HTTP 403, no program output)" bash -c "[ '$CODE' = 403 ] && ! printf '%s' '$BODY' | grep -q '\"code\"'"
}
refused "$SID_NO" "$ACT state" "no-group session: state"
refused none "$ACT state" "a call with no session: state"
refused "$SID_RW" "$ACT" "an exact command line only: the bare program"
refused "$SID_RW" "$ACT state now" "an exact command line only: state with an argument"
# the program ran no AT command (R109d): the stand-in modem's log has no new line since the first call
check "no modem command from the program (R109d)" bash -c "[ \"\$(wc -l <'$RUN/modem/at.log' 2>/dev/null || echo 0)\" = '$AT_BEFORE' ]"
# the same, read again with a file that cannot be read: row 1, then the right row (R110a, with real files)
vm_sh 'mv /etc/wwan-recover.state /etc/wwan-recover.state.keep; mkdir /etc/wwan-recover.state' >/dev/null
exec_call "$SID_RO" "$ACT state"
check "R110a: the state file unreadable: row 1, still ok" bash -c "[ \"\$(printf '%s' '$BODY' | jq -r '[.ok, .row] | join(\" \")')\" = 'true 1' ]"
vm_sh 'rmdir /etc/wwan-recover.state; mv /etc/wwan-recover.state.keep /etc/wwan-recover.state' >/dev/null
exec_call "$SID_RO" "$ACT state"
check "R110a: readable again: row 6" bash -c "[ \"\$(printf '%s' '$BODY' | jq -r .row)\" = 6 ]"

# --- the browser: Overview, the page, 360 px (needs agent-browser) ----------------------------------------------------------------------
if [ "$BROWSER" = 0 ]; then
    note "agent-browser is missing: the widget and the page are not looked at in a browser here"
    finish
fi
js() {
    local out
    out=$(ab --json eval "$1") || return 1
    printf '%s' "$out" | jq -ej '.data.result | if type == "string" then . else tojson end'
}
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
viewport() { ab set viewport "$1" "$2" >/dev/null; }
verdict() { js 'var v = document.querySelector("[data-lw=verdict]"); v ? v.textContent : ""'; }

must "the planted records are fresh again (the browser steps take a while)" plant
viewport 1280 1600
ab open "$BASE/cgi-bin/luci/admin/status/overview" >/dev/null
wait_for 'document.querySelector("input[name=luci_password]") !== null' 30 || finish
browser_login() {
    local ref
    for _ in 1 2 3 4 5; do
        ab fill 'input[name=luci_username]' lwro >/dev/null
        ab fill 'input[name=luci_password]' "$PW" >/dev/null
        ref=$(ab snapshot -i | sed -n 's/.*button "Log in" \[ref=\(e[0-9]*\)\].*/\1/p' | head -n 1)
        if [ -n "$ref" ]; then ab click "@$ref" >/dev/null; else ab press Enter >/dev/null; fi
        wait_for 'document.querySelector("input[name=luci_password]") === null' 12 && return 0
    done
    return 1
}
must "login to LuCI as the read-only user" browser_login
check "Overview shows the widget" wait_for 'document.querySelector("[data-lw=widget]") !== null' 60
check "the widget says what row 6 says, with the time of the first offline cycle (R110)" wait_for \
    "document.querySelector('[data-lw=widget]').innerText.includes('Internet does not work') && document.querySelector('[data-lw=widget]').innerText.includes('Since ${SINCE_LOCAL:11:5}. The router is trying to reconnect. Nothing to do yet.')" 30
check "the widget stands above System (R110)" is '
  (() => { const w = document.querySelector("[data-lw=widget]"); const h = [...document.querySelectorAll("h3")].find((e) => e.firstChild && e.firstChild.textContent.trim() === "System");
    return !!h && !!(w.compareDocumentPosition(h) & Node.DOCUMENT_POSITION_FOLLOWING); })()'
check "its link goes to Status > Internet" is 'document.querySelector("[data-lw=details]").getAttribute("href").endsWith("/admin/status/internet")'
# R110a in the real Overview, which polls every 5 s: the state file unreadable, then readable again
vm_sh 'mv /etc/wwan-recover.state /etc/wwan-recover.state.keep; mkdir /etc/wwan-recover.state' >/dev/null
check "R110a: the state file unreadable: the widget shows row 1 within a poll or two" wait_for 'document.querySelector("[data-lw=verdict]").textContent === "Internet status unavailable"' 30
check "R110a: the widget is still there" is 'document.querySelector("[data-lw=widget]") !== null'
vm_sh 'rmdir /etc/wwan-recover.state; mv /etc/wwan-recover.state.keep /etc/wwan-recover.state' >/dev/null
check "R110a: readable again: row 6 again" wait_for 'document.querySelector("[data-lw=verdict]").textContent === "Internet does not work"' 30

ab open "$BASE/cgi-bin/luci/admin/status/internet" >/dev/null
check "Status > Internet opens for the read-only session" wait_for 'document.querySelector("[data-lw=page]") !== null && document.querySelector("[data-lw=copy]") !== null' 60
check "the sections in the order of R111: Connection, History, Balance, Speed test, Firmware information" is '
  [...document.querySelectorAll("[data-lw=page] .cbi-section h3")].map((e) => e.textContent).join("|") === "Connection|History|Balance|Speed test|Firmware information"'
check "the verdict and the rows of Connection" is '
  (() => { const t = document.querySelector("[data-lw=connection]").innerText; return t.includes("Internet does not work") && t.includes("Network") && t.includes("4G+ · bands B3+B1") &&
    t.includes("good · RSRP -95 dBm · SINR 12 dB") && t.includes("41 ms") && t.includes("2 of 6 restarts used, the modem seems not to respond"); })()'
check "Last check carries the time of the planted line" is "document.querySelector('[data-lw=lastcheck]').textContent.startsWith('Last check at ${CHECK_LOCAL:11:5}. ')"
check "History: the outage going on" is "document.querySelector('[data-lw=history]').innerText.replace(/\\s+/g, ' ').includes('Last outage Now, since ${SINCE_LOCAL:11:5}')"
check "Firmware information: the version and the release" is "document.querySelector('[data-lw=copy]').textContent.startsWith('lonewrt $FW_VERSION (profile generic, built ') && /OpenWrt [0-9]/.test(document.querySelector('[data-lw=copy]').textContent)"
check "no refresh button and no footer on the page" is 'document.querySelectorAll("[data-lw=page] button, .cbi-page-actions").length === 0'
vm_sh 'mv /etc/wwan-recover.state /etc/wwan-recover.state.keep; mkdir /etc/wwan-recover.state' >/dev/null
check "R111e: the state unreadable: row 1 with Try again within a poll" wait_for 'document.querySelector("[data-lw=retry]") !== null' 60
check "R111e: the rows keep their last good values" is 'document.querySelector("[data-lw=connection]").innerText.includes("4G+ · bands B3+B1") && document.querySelector("[data-lw=history]") !== null'
vm_sh 'rmdir /etc/wwan-recover.state; mv /etc/wwan-recover.state.keep /etc/wwan-recover.state' >/dev/null
check "R111e: Try again repeats the read and the page is right again" bash -c "
    '$AB_BIN' --session '$SESSION' --ignore-https-errors eval 'document.querySelector(\"[data-lw=retry]\").click(); true' >/dev/null"
check "R111e: row 6 and no button after a good read" wait_for 'document.querySelector("[data-lw=retry]") === null && document.querySelector("[data-lw=verdict]").textContent === "Internet does not work"' 30

viewport 360 800
ab reload >/dev/null
check "the page again at 360 px" wait_for 'document.querySelector("[data-lw=copy]") !== null' 60
check "nothing of the page is wider than the screen (R109b)" is '
  (() => { const w = window.innerWidth; return [...document.querySelectorAll(".lwi *")].filter((e) => e.getBoundingClientRect().right > w + 1).length === 0 && document.documentElement.scrollWidth <= w; })()'
ab open "$BASE/cgi-bin/luci/admin/status/overview" >/dev/null
check "Overview at 360 px: the widget fits" wait_for 'document.querySelector("[data-lw=widget]") !== null && [...document.querySelectorAll("[data-lw=widget] *")].every((e) => e.getBoundingClientRect().right <= window.innerWidth + 1)' 60

finish

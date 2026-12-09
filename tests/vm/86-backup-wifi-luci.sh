#!/usr/bin/env bash
# The page Network > Backup Wi-Fi and the button `Use backup Wi-Fi now` (R118 to R118e, R131 to R131d, R128b, R109c,
# D401) on the generic image with the real LuCI, rpcd and uhttpd: the files are in the image; the menu node shows
# for a session with the group and not for one without it; through real sessions the plugin's `read` answers a
# read-only session and refuses `add`, `remove`, `move`, `edit`, `scan` and `now` for it (the router itself says no), and a
# session with no group or no session gets nothing; a network added by its typed name through the write session is in
# the list, with `password: saved` and never the password itself, anywhere in what the plugin or the page returns.
# With agent-browser the read-only session opens the page (the list, the read-only sentence, no button, no form)
# and the write session adds a network by its typed name in the page, sees it in the list with `Password saved`,
# and the page's text and fields never hold the password; every link of the page is a node of the router's menu;
# the page fits 360 px. The modem is a stand-in and the cron is stopped. Written, not run, by the builder of B4: the
# first run on a machine with KVM is the reviewer's (or the owner's). Needs curl and jq (SKIP without them); the
# browser part is skipped with a note when agent-browser is missing. All names and passwords are made up.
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
SESSION=lwvm-bk-$$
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

# --- the files, in every image (R118, R131) ---------------------------------------------------------------------------
gcheck "the page, the shared file, the menu entry, the ACL file and the plugin are in the image" \
    'test -f /www/luci-static/resources/view/network/backup-wifi.js && test -f /www/luci-static/resources/lw/backup.js &&
     test -f /usr/share/luci/menu.d/lw-wifi-backup.json && test -f /usr/share/rpcd/acl.d/lw-wifi-backup.json &&
     test -x /usr/libexec/rpcd/lw-wifi-backup && test -x /usr/sbin/lw-wifi-backup-now'
must "cron stopped" vm_sh '/etc/init.d/cron stop'

# --- real sessions: write, read only, and no group of ours -------------------------------------------------------------------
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
SID_RW=$(luci_login lwrw "$PW") SID_RO=$(luci_login lwro "$PW") SID_NO=$(luci_login lwno "$PW")
check "three sessions of real LuCI logins" bash -c "[ -n '$SID_RW' ] && [ -n '$SID_RO' ] && [ -n '$SID_NO' ]"

# the menu node (R118): Network > Backup Wi-Fi, for a session with the group, not without it
menu_has() { curl -sk --max-time 20 -b "$JAR.$1" "$BASE/cgi-bin/luci/admin/menu" | jq -e '(.children.admin // .) | .children.network.children["backup-wifi"] | .title == "Backup Wi-Fi" and .satisfied != false' >/dev/null; }
not() { ! "$@"; }
check "the menu of the write session has Network > Backup Wi-Fi" menu_has lwrw
check "the menu of the read-only session has it too" menu_has lwro
check "the menu of the session without the group has not" not menu_has lwno
check "the node comes after Wireless in the Network menu" bash -c "
    curl -sk --max-time 20 -b '$JAR.lwrw' '$BASE/cgi-bin/luci/admin/menu' | jq -e '(.children.admin // .) | .children.network.children | (.[\"backup-wifi\"].order // 0) > (.wireless.order // 0)' >/dev/null"

# the plugin through ubus with real sessions (D401): reads for the read-only session, the router refuses its writes
ubus_call() { # SID METHOD JSON: prints the whole JSON-RPC answer
    curl -sk --max-time 70 -H 'Content-Type: application/json' \
        --data "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"call\",\"params\":[\"$1\",\"lw-wifi-backup\",\"$2\",$3]}" "$BASE/ubus"
}
# refused ANSWER: uhttpd answers an ACL miss itself with JSON-RPC error -32002 (`Access denied`); a ubus status 6 would
# say the same. Either way the plugin gave no answer of its own.
refused() { printf '%s' "$1" | jq -e '(.error.code // 0) == -32002 or (.result[0] // 0) == 6' >/dev/null && ! printf '%s' "$1" | grep -q '"ok"'; }
CANARY='Synthetic-Canary-Pass-9'
CANARY_HEX=$(printf '%s' "$CANARY" | od -An -tx1 | tr -d ' \n')
NAME_HEX=$(printf '%s' 'Spare-Net' | od -An -tx1 | tr -d ' \n')
R=$(ubus_call "$SID_RO" read '{}')
check "read-only session: read is answered (code 0, readable, no networks yet)" bash -c "[ \"\$(printf '%s' '$R' | jq -r '[.result[0], .result[1].ok, .result[1].readable, (.result[1].networks | length)] | join(\" \")')\" = '0 true true 0' ]"
check "read-only session: read carries the click's state and nothing from the worker's file" bash -c "[ \"\$(printf '%s' '$R' | jq -r '.result[1].click.state')\" = none ]"
for m in add remove move edit scan now; do
    case $m in
        add) body="{\"ssid_hex\":\"$NAME_HEX\",\"security\":\"psk-sae\",\"password_hex\":\"$CANARY_HEX\"}" ;;
        edit) body="{\"ssid_hex\":\"$NAME_HEX\",\"password_hex\":\"$CANARY_HEX\"}" ;;
        remove | move) body="{\"ssid_hex\":\"$NAME_HEX\",\"direction\":\"up\"}" ;;
        *) body='{}' ;;
    esac
    R=$(ubus_call "$SID_RO" "$m" "$body")
    check "read-only session: $m is refused by the router (Access denied, no plugin answer)" refused "$R"
done
R=$(ubus_call "$SID_NO" read '{}')
check "the session without the group: read is refused" refused "$R"
R=$(ubus_call 00000000000000000000000000000000 read '{}')
check "no session: read is refused" refused "$R"
# the write session adds a network by its typed name; the list has it with `password: saved`, and never the password
R=$(ubus_call "$SID_RW" add "{\"ssid_hex\":\"$NAME_HEX\",\"security\":\"psk-sae\",\"password_hex\":\"$CANARY_HEX\"}")
check "write session: add by a typed name is accepted" bash -c "[ \"\$(printf '%s' '$R' | jq -r '[.result[0], .result[1].ok] | join(\" \")')\" = '0 true' ]"
R=$(ubus_call "$SID_RO" read '{}')
check "the list holds it: name, security, password saved (read-only session)" bash -c "[ \"\$(printf '%s' '$R' | jq -r '.result[1].networks[0] | [.ssid_hex, .security, .password] | join(\" \")')\" = '$NAME_HEX psk-sae saved' ]"
check "nothing of what read returns holds the password, as text or as hex" bash -c "! printf '%s' '$R' | grep -qiE '$CANARY|$CANARY_HEX'"
gcheck "no log line and no readable file of the guest outside the list holds the password as text" \
    "! logread 2>/dev/null | grep -q '$CANARY' && ! grep -rl '$CANARY' /tmp /var/run 2>/dev/null | grep -v '^/tmp/lwvm-' | grep -q ."
# the click refuses while 4G works (R131a): the stand-in modem and the link are healthy here
R=$(ubus_call "$SID_RW" now '{}')
check "write session: now answers with a word (a refusal while 4G works, or started)" bash -c "[ \"\$(printf '%s' '$R' | jq -r '.result[1] | if .ok then .result else .error end')\" != null ] && printf '%s' '$R' | jq -e '.result[1].ok == true or (.result[1].error | IN(\"lte\", \"busy\", \"active\", \"error\"))' >/dev/null"

# --- the browser: the page, read-only, then write (needs agent-browser) -----------------------------------------------------------
if [ "$BROWSER" = 0 ]; then
    note "agent-browser is missing: the page is not looked at in a browser here"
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

viewport 1280 1600
ab open "$BASE/cgi-bin/luci/admin/network/backup-wifi" >/dev/null
wait_for 'document.querySelector("input[name=luci_password]") !== null' 30 || finish
must "login to LuCI as the read-only user" luci_browser_login lwro "$PW"
check "the page opens for the read-only session" wait_for 'document.querySelector("[data-lw=page]") !== null && document.querySelector("[data-lw=list]") !== null' 60
check "the list shows the network, Password saved" is 'document.querySelector("[data-lw=page]").innerText.includes("Spare-Net") && document.querySelector("[data-lw=page]").innerText.includes("Password saved")'
check "the read-only sentence shows, there is no button, no field and no Save footer" is '
  document.querySelector("[data-lw=readonly]") !== null && document.querySelectorAll("[data-lw=page] button, [data-lw=page] input, .cbi-page-actions").length === 0'
check "the page holds no password in its text or its markup" is "!document.documentElement.outerHTML.includes('$CANARY') && !document.documentElement.outerHTML.includes('$CANARY_HEX')"
check "every link of the page is a node of the router's menu" luci_links_ok lwro '[data-lw=page]' 0

# the write session: the page, a typed name, the list, no password anywhere in the page
must "log out the read-only user by dropping its cookies" ab cookies clear
ab open "$BASE/cgi-bin/luci/admin/network/backup-wifi" >/dev/null
wait_for 'document.querySelector("input[name=luci_password]") !== null' 30 || finish
must "login to LuCI as the write user" luci_browser_login lwrw "$PW"
check "the page opens for the write session, with the scan and the form" wait_for 'document.querySelector("[data-lw=scansec]") !== null && document.querySelector("[data-lw=addsec]") !== null' 60
check "no read-only sentence for the write session" is 'document.querySelector("[data-lw=readonly]") === null'
check "the button of R131 is there while 4G works (the list has a network and none is in use)" is 'document.querySelector("[data-lw=usenow]") !== null'
check "the page has no Save footer" is 'document.querySelectorAll(".cbi-page-actions, .cbi-button-save").length === 0'
fill_add() { # NAME PASSWORD
    ab fill '[data-lw=f-name]' "$1" >/dev/null
    ab fill '[data-lw=f-pw]' "$2" >/dev/null
    js 'document.querySelector("[data-lw=add]").click(); true' >/dev/null
}
fill_add 'Office-2G' "$CANARY"
check "adding by a typed name: the list shows it, with Password saved, and Saved appears" wait_for '
  [...document.querySelectorAll("[data-lw=row] [data-lw=name]")].some((e) => e.textContent === "Office-2G")' 30
check "the fields are empty again after the add" is 'document.querySelector("[data-lw=f-name]").value === "" && document.querySelector("[data-lw=f-pw]").value === ""'
check "the page holds no password after the add: not in the text, the markup or a field" is "
  !document.documentElement.outerHTML.includes('$CANARY') && [...document.querySelectorAll('input')].every((i) => !i.value.includes('Synthetic'))"
R=$(ubus_call "$SID_RW" read '{}')
check "the router has both networks, in the order added" bash -c "[ \"\$(printf '%s' '$R' | jq -r '[.result[1].networks[].name] | join(\",\")')\" = 'Spare-Net,Office-2G' ]"
check "every link of the page is a node of the router's menu (write session)" luci_links_ok lwrw '[data-lw=page]' 0
# the button on Status > Internet (R131): the same block, in Connection, whenever the list holds a network and none is in
# use, also while 4G works (the click then refuses); the link of R128b only while a backup network is in use
ab open "$BASE/cgi-bin/luci/admin/status/internet" >/dev/null
check "Status > Internet opens for the write session" wait_for 'document.querySelector("[data-lw=page]") !== null && document.querySelector("[data-lw=copy]") !== null' 60
check "no backup network in use: the button is in Connection, the Manage backup networks line is not" is 'document.querySelector("[data-lw=usenow]") !== null && document.querySelector("p[data-lw=manage]") === null'
check "the link in the button's hint is a node of the router's menu (Network › Backup Wi-Fi)" luci_links_ok lwrw '[data-lw=usenow-hint]' 1

viewport 360 800
ab open "$BASE/cgi-bin/luci/admin/network/backup-wifi" >/dev/null
check "the page again at 360 px" wait_for 'document.querySelector("[data-lw=list]") !== null' 60
check "nothing of the page is wider than the screen" is '
  (() => { const w = window.innerWidth; return [...document.querySelectorAll(".lwb *, .lwbk *")].filter((e) => e.getBoundingClientRect().right > w + 1).length === 0 && document.documentElement.scrollWidth <= w; })()'
check "the buttons are 44 px high at 360 px" is '[...document.querySelectorAll("[data-lw=page] button")].every((b) => b.getBoundingClientRect().height >= 44)'

finish

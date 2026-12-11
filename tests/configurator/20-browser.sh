#!/usr/bin/env bash
# The page in a headless browser (agent-browser, bundled Chromium), opened from disk: the unchanged
# form is accepted by build.sh (R56a), the run fixture typed in comes out key by key and in order
# (R56b), a loaded profile gets "new" and "left out" (R56d), the rough checks mark and stop the text
# and the password note does not (R57, R57a), an empty password field draws one (R57b), the preview
# of a balance reply answers as the router's code does (R56i), a reload and the browser's storage
# are empty (R56c),
# and the request log holds only the file itself (R58). Prints SKIP when there is no agent-browser.
# shellcheck source=tests/build/lib.bash
source "$(dirname "$0")/../build/lib.bash"

AB_BIN=$(command -v agent-browser || true)
[ -n "$AB_BIN" ] || AB_BIN=$HOME/.local/bin/agent-browser
if [ ! -x "$AB_BIN" ]; then
    echo "SKIP: agent-browser not found"
    exit 0
fi

scratch cfgbrowser
SESSION=lwcfg-$$
export AGENT_BROWSER_DEFAULT_TIMEOUT=20000
PAGE=${LW_CFG_PAGE:-$FW/configurator/index.html} # a scratch copy, to see the test fail
URL=file://$PAGE
trap '"$AB_BIN" --session "$SESSION" close >/dev/null 2>&1 || true; rm -rf -- "$SCRATCH"' EXIT

ab() { "$AB_BIN" --session "$SESSION" --allow-file-access "$@"; }
# js EXPRESSION: the value of a JavaScript expression in the page, as text
js() {
    local out
    out=$(ab --json eval "$1") || fail "eval failed: $1"
    jq -ej '.data.result | if type == "string" then . else tojson end' <<<"$out" || fail "eval gave no result: $1"
}
# kv FILE: the KEY<TAB>value pairs of a profile text, in order
kv() { sed -n "s/^\([A-Z][A-Z0-9_]*\)='\(.*\)'\$/\1\t\2/p" "$1"; }
out_text() { js 'document.getElementById("out").value'; }
# wait_for EXPRESSION: until it is true (a copy or a file read ends after the click returns)
wait_for() {
    local _
    for _ in $(seq 40); do
        [ "$(js "$1")" = true ] && return 0
        sleep 0.25
    done
    fail "timed out waiting for: $1"
}
# visible CSS: how many of the elements matching CSS are shown
visible() { js "[...document.querySelectorAll('$1')].filter(e => !e.hidden).length"; }
at_key() { visible "[data-key=$1] .$2"; }
expect() { [ "$2" = "$3" ] || fail "$1: expected '$3', got '$2'"; }
# fill_all FILE: type every value of a profile file into the form, as a person would, in the file's
# order, so a field shown by an earlier one (WG_ENABLED, SMS_ADMINS) is there when its turn comes; a
# field that already holds the value is left alone (TIMEZONE follows ZONENAME, and a hidden field
# holds its default)
fill_all() {
    local -a args=()
    local key value selects now
    selects=$(js 'JSON.stringify([...document.querySelectorAll("select")].map(s => s.id.slice(2)))')
    now=$(js 'JSON.stringify(Object.fromEntries([...document.querySelectorAll("[data-key]")].map(e => [e.dataset.key, document.getElementById("f-" + e.dataset.key).value])))')
    while IFS=$'\t' read -r key value; do
        case $value in *\"* | *\\*) fail "test bug: $key needs quoting for batch" ;; esac
        if [ "$(jq -r --arg k "$key" '.[$k]' <<<"$now")" = "$value" ]; then
            continue
        elif grep -q "\"$key\"" <<<"$selects"; then
            args+=("select \"#f-$key\" \"$value\"")
        else
            args+=("fill \"#f-$key\" \"$value\"")
        fi
    done < <(kv "$1")
    ab batch --bail "${args[@]}" >/dev/null || fail "typing the values failed"
}
# set_raw KEY VALUE: set a field to a value the CLI cannot type (a line break) and tell the page
set_raw() {
    local value
    value=$(jq -n --arg v "$2" '$v')
    js "(() => { const t = document.getElementById('f-$1'); t.value = $value; t.dispatchEvent(new Event('input', {bubbles: true})); return 'ok'; })()" >/dev/null
}
# a hook that records the file name of each save; a download is not a request, so it is not logged
hook_save() {
    js 'window.__saved = []; const c = HTMLAnchorElement.prototype.click; HTMLAnchorElement.prototype.click = function () { window.__saved.push(this.download); return c.call(this); }; "ok"' >/dev/null
}
# save_to FILE: press Save, keep what the browser downloaded
save_to() { ab download '#save-btn' "$1" >/dev/null || fail "Save gave no file"; }

P=$SCRATCH/profiles
make_profiles "$P"
FILLED=$P/fake-full.conf
mkdir -p "$SCRATCH/image"
render_ok() { # NAME: build.sh accepts profiles/NAME.conf
    LW_PROFILES=$P LW_IMAGE=$SCRATCH/image "$FW/build.sh" --render-only "$1" "$SCRATCH/overlay-$1" >/dev/null 2>"$SCRATCH/render.err" ||
        fail "build.sh refused $1.conf: $(tail -n 3 "$SCRATCH/render.err")"
}

# records what the Content-Security-Policy of the page blocked: in a good run nothing
echo "document.addEventListener('securitypolicyviolation', (e) => { (window.__csp = window.__csp || []).push(e.violatedDirective); });" >"$SCRATCH/csp-watch.js"
ab --init-script "$SCRATCH/csp-watch.js" open "$URL" >/dev/null || fail "the browser did not open the page"
expect "script errors on load" "$(ab --json errors | jq '.data.errors | length')" 0
expect "keys in the form" "$(js 'document.querySelectorAll("[data-key]").length')" "$(kv "$FW/profiles/generic.conf" | wc -l)"
expect "version shown" "$(js 'document.getElementById("version").textContent')" "$(cat "$FW/VERSION")"
hook_save

# R108: turning steering off hides even changed values. Band steering has its own switch.
steer_fields='[data-key^=WIFI_STEER], [data-key^=WIFI_BAND_STEER], [data-key^=WIFI_ROAM_]'
expect "steering fields visible" "$(visible "$steer_fields")" 6
ab fill '#f-WIFI_BAND_STEERING_MIN_DBM' '-55' >/dev/null
ab select '#f-WIFI_BAND_STEERING' 0 >/dev/null
expect "band threshold hidden" "$(visible '[data-key=WIFI_BAND_STEERING_MIN_DBM]')" 0
ab select '#f-WIFI_STEERING' 0 >/dev/null
expect "only the main switch visible" "$(visible "$steer_fields")" 1
grep -qx "WIFI_BAND_STEERING_MIN_DBM='-55'" <(out_text) || fail "hidden threshold lost"
ab select '#f-WIFI_STEERING' 1 >/dev/null
ab select '#f-WIFI_BAND_STEERING' 1 >/dev/null
expect "band threshold visible again" "$(visible '[data-key=WIFI_BAND_STEERING_MIN_DBM]')" 1
for pair in WIFI_BAND_STEERING_MIN_DBM:-39:-60 WIFI_ROAM_START_DBM:-86:-75 \
    WIFI_ROAM_DIFF_DB:21:8 WIFI_STEER_AGGRESSIVENESS:1.5:3; do
    IFS=: read -r key bad default <<<"$pair"
    ab fill "#f-$key" "$bad" >/dev/null
    expect "$key range mark" "$(at_key "$key" err)" 1
    expect "$key blocks profile text" "$(out_text)" ""
    ab fill "#f-$key" "$default" >/dev/null
done
ab fill '#f-WIFI_ROAM_DIFF_DB' 21 >/dev/null
ab select '#f-WIFI_STEERING' 0 >/dev/null
expect "hidden invalid threshold blocks profile text" "$(out_text)" ""
grep -qF 'WIFI_ROAM_DIFF_DB' <(js 'document.getElementById("out-status").textContent') ||
    fail "the status does not name the hidden invalid setting"
ab select '#f-WIFI_STEERING' 1 >/dev/null
expect "invalid threshold retained" "$(js 'document.getElementById("f-WIFI_ROAM_DIFF_DB").value')" 21
ab fill '#f-WIFI_ROAM_DIFF_DB' 8 >/dev/null

# R56a, R57a: the unchanged form: generic.conf's values for every key, a note and no mark at the
# empty passwords, the text made anyway, and build.sh accepts it saved as profiles/cfg.conf
expect "marks on the unchanged form" "$(visible '[data-key] .err')" 0
expect "WIFI_KEY note" "$(at_key WIFI_KEY note)" 1
expect "ROOT_PASSWORD note" "$(at_key ROOT_PASSWORD note)" 1
expect "ROOT_PASSWORD_HASH note (the note stands once, at ROOT_PASSWORD)" "$(at_key ROOT_PASSWORD_HASH note)" 0
save_to "$P/cfg.conf"
expect "saved file name" "$(js 'window.__saved.join(",")')" router.conf
diff <(kv "$FW/profiles/generic.conf") <(kv "$P/cfg.conf") >"$SCRATCH/diff" || fail "R56a: the unchanged form differs from generic.conf: $(head -n 3 "$SCRATCH/diff")"
grep -qx "SMS_REMOTE_SIM='0'" "$P/cfg.conf" || fail "R56a: remote SIM control must default to off"
render_ok cfg

# R56b, R57: the run fixture typed in: nothing marked, no note, the text equals the fixture
fill_all "$FILLED"
expect "marks on the fixture" "$(visible '[data-key] .err')" 0
# R70: the fixture has Tailscale on, so the size note stands there; the log size is the same at both
# levels (D371), so LOG_LEVEL has no note
expect "notes on the fixture" "$(visible '[data-key] .note')" 1
expect "TS_ENABLED note on the fixture" "$(at_key TS_ENABLED note)" 1
expect "no LOG_LEVEL note on the fixture" "$(at_key LOG_LEVEL note)" 0
diff <(grep -E '^[A-Z]' "$FILLED") <(out_text) >"$SCRATCH/diff" || fail "R56b: the text differs from the fixture: $(head -n 3 "$SCRATCH/diff")"
save_to "$P/typed.conf"
render_ok typed

ab select '#f-SMS_REMOTE_SIM' 1 >/dev/null
save_to "$P/remote.conf"
grep -qx "SMS_REMOTE_SIM='1'" "$P/remote.conf" || fail "R56b: remote SIM choice not exported"
render_ok remote
ab select '#f-SMS_REMOTE_SIM' 0 >/dev/null

# R57a: an emptied WIFI_KEY or both root keys: a note, the text still made
ab fill '#f-WIFI_KEY' '' >/dev/null
expect "WIFI_KEY note after emptying" "$(at_key WIFI_KEY note)" 1
expect "no mark for an empty WIFI_KEY" "$(visible '[data-key] .err')" 0
grep -qx "WIFI_KEY=''" <(out_text) || fail "R57a: no text with an empty WIFI_KEY"
ab fill '#f-ROOT_PASSWORD_HASH' '' >/dev/null
expect "root note" "$(( $(at_key ROOT_PASSWORD note) + $(at_key ROOT_PASSWORD_HASH note) ))" 1
grep -qx "ROOT_PASSWORD_HASH=''" <(out_text) || fail "R57a: no text with both root keys empty"

# R57: an empty LAN_IP and a ' are marked at their key and give no text; a value build.sh would
# refuse for its format is not marked, because the build decides that
fill_all "$FILLED"
ab fill '#f-LAN_IP' '' >/dev/null
expect "LAN_IP mark" "$(at_key LAN_IP err)" 1
expect "text with a mark" "$(out_text)" ""
expect "Copy with a mark" "$(js 'document.getElementById("copy-btn").disabled')" true
expect "Save with a mark" "$(js 'document.getElementById("save-btn").disabled')" true
ab fill '#f-LAN_IP' '192.168.77.1' >/dev/null
expect "LAN_IP mark after the fix" "$(at_key LAN_IP err)" 0
ab fill '#f-WIFI_SSID' "Cafe'" >/dev/null
expect "quote mark" "$(at_key WIFI_SSID err)" 1
expect "text with a quote" "$(out_text)" ""
ab fill '#f-WIFI_SSID' 'Cafe' >/dev/null
set_raw SSH_KEYS $'ssh-ed25519 AAAA a ssh-ed25519 BBBB b'
expect "line break mark" "$(at_key SSH_KEYS err)" 1
expect "text with a line break" "$(out_text)" ""
# SSH_KEYS takes one key per line and gives them `;`-separated, blank lines dropped
set_raw SSH_KEYS $'ssh-ed25519 AAAA a\n\nssh-ed25519 BBBB b\n'
expect "no mark for keys on lines" "$(at_key SSH_KEYS err)" 0
grep -qx "SSH_KEYS='ssh-ed25519 AAAA a;ssh-ed25519 BBBB b'" <(out_text) || fail "SSH_KEYS lines were not joined with ;"
set_raw SSH_KEYS ''
ab fill '#f-LAN_IP' 'not an address' >/dev/null
expect "a value only build.sh refuses is not marked" "$(visible '[data-key] .err')" 0
grep -qx "LAN_IP='not an address'" <(out_text) || fail "R57: the form refused a value of the build's to judge"
# R57: the keys render.py lets be empty can be emptied without a mark, the others are marked
mapfile -t EMPTY_OK < <(python3 -I - "$FW/src/render.py" "$FW/profiles/generic.conf" <<'PY'
import importlib.util, sys
spec = importlib.util.spec_from_file_location("lw_render", sys.argv[1])
render = importlib.util.module_from_spec(spec)
spec.loader.exec_module(render)
from pathlib import Path
for key in render.parse_profile(Path(sys.argv[2])):
    print(("may " if key in render.MAY_BE_EMPTY else "must ") + key)
PY
)
for entry in "${EMPTY_OK[@]}"; do
    key=${entry#* }
    [ "$(js "document.getElementById('f-$key').tagName")" = SELECT ] && continue
    [ "$(js "document.querySelector('[data-key=$key]').hidden")" = true ] && continue
    ab fill "#f-$key" '' >/dev/null
    case $entry in
        may*) expect "empty $key" "$(at_key "$key" err)" 0 ;;
        must*) expect "empty $key" "$(at_key "$key" err)" 1 ;;
    esac
done

# R56d: an older profile (no SSH_KEYS or SMS_REMOTE_SIM, a removed key, CRLF, comments,
# a blank line), loaded from the text and from a file
OLD=$SCRATCH/my-old.conf
{
    printf '# saved by an older release\r\n\r\n'
    grep -E '^[A-Z]' "$FILLED" | grep -vE '^(SSH_KEYS|SMS_REMOTE_SIM)=' | sed 's/$/\r/'
    printf "OLD_REMOVED_KEY_Q7X9='gone'\r\n"
} >"$OLD"
EXPECTED=$SCRATCH/expected-old.conf
sed -e "s/^SSH_KEYS=.*/SSH_KEYS=''/" -e "s/^SMS_REMOTE_SIM=.*/SMS_REMOTE_SIM='0'/" "$FILLED" >"$EXPECTED"
ab click '#reset-btn' >/dev/null
js "document.getElementById('load-text').value = $(jq -Rs . <"$OLD"); 'ok'" >/dev/null
ab click '#load-btn' >/dev/null
diff <(grep -E '^[A-Z]' "$EXPECTED") <(out_text) >"$SCRATCH/diff" || fail "R56d: loaded values differ: $(head -n 3 "$SCRATCH/diff")"
expect "new marks" "$(visible '[data-key] .new')" 2
expect "SSH_KEYS new" "$(at_key SSH_KEYS new)" 1
expect "SMS_REMOTE_SIM new" "$(at_key SMS_REMOTE_SIM new)" 1
expect "older profile keeps remote SIM control off" "$(js 'document.getElementById("f-SMS_REMOTE_SIM").value')" 0
report=$(js 'document.getElementById("load-report").textContent')
grep -q 'OLD_REMOVED_KEY_Q7X9' <<<"$report" || fail "R56d: the removed key is not named: $report"
grep -qi 'left out' <<<"$report" || fail "R56d: no 'left out' in the report: $report"
! grep -q 'gone' <<<"$report" || fail "R56d: the report shows a value"
ab click '#reset-btn' >/dev/null
ab upload '#load-file' "$OLD" >/dev/null
wait_for 'document.getElementById("load-report").textContent !== ""'
diff <(grep -E '^[A-Z]' "$EXPECTED") <(out_text) >"$SCRATCH/diff" || fail "R56d: the opened file differs: $(head -n 3 "$SCRATCH/diff")"
expect "name from the file" "$(js 'document.getElementById("name").value')" my-old
# text that is no profile at all changes nothing
ab click '#reset-btn' >/dev/null
js "document.getElementById('load-text').value = 'hello'; 'ok'" >/dev/null
ab click '#load-btn' >/dev/null
expect "nothing loaded" "$(js 'document.getElementById("f-HOSTNAME").value')" lte-router
grep -q 'Nothing loaded' <(js 'document.getElementById("load-report").textContent') || fail "R56d: no report for a text without keys"

# A field with `when` appears with its condition and stays while it holds a value of its own; the
# two root keys hide each other
ab click '#reset-btn' >/dev/null
for key in WG_PRIVATE_KEY WG_KEEPALIVE WWAN_AUTH WWAN_PASSWORD LOW_BALANCE BOT_LANG BOT_THEME SMS_REBOOT_MAX_AGE_MIN SMS_REMOTE_SIM ROUTER_NAME; do
    expect "$key hidden on the defaults" "$(visible "[data-key=$key]")" 0
done
ab select '#f-WG_ENABLED' 1 >/dev/null
expect "WG keys after WG_ENABLED=1" "$(visible '[data-key^=WG_]')" 8
ab fill '#f-WG_KEEPALIVE' 25 >/dev/null
ab select '#f-WG_ENABLED' 0 >/dev/null
expect "WG keys after WG_ENABLED=0" "$(visible '[data-key^=WG_]')" 2
# WWAN_PIN does not depend on the APN, so it is shown from the start, next to WWAN_APN
expect "WWAN keys before an APN" "$(visible '[data-key^=WWAN_]')" 2
ab fill '#f-WWAN_APN' internet >/dev/null
expect "APN login after an APN" "$(visible '[data-key^=WWAN_]')" 5
ab fill '#f-TG_BOT_TOKEN' 1:x >/dev/null
expect "LOW_BALANCE with the token only" "$(visible '[data-key=LOW_BALANCE]')" 0
ab fill '#f-TG_CHAT_ID' 5 >/dev/null
expect "LOW_BALANCE with token and chat" "$(visible '[data-key=LOW_BALANCE]')" 1
# R56a: the generic LTE quality values also appear in the generated profile.
grep -qx "LTE_QUALITY='off'" <<<"$(out_text)" || fail "missing LTE_QUALITY default"
grep -qx "LTE_QUALITY_SKIP=''" <<<"$(out_text)" || fail "missing LTE_QUALITY_SKIP default"

# R56j: BOT_LANG follows the bot, PRESENCE does not; both default as generic.conf does and write
# their lines as chosen
expect "BOT_LANG with token and chat" "$(visible '[data-key=BOT_LANG]')" 1
expect "PRESENCE without the bot" "$(visible '[data-key=PRESENCE]')" 1
expect "BOT_LANG default" "$(js 'document.getElementById("f-BOT_LANG").value')" en
expect "PRESENCE default" "$(js 'document.getElementById("f-PRESENCE").value')" off
expect "BOT_THEME with token and chat" "$(visible '[data-key=BOT_THEME]')" 1
expect "BOT_THEME default" "$(js 'document.getElementById("f-BOT_THEME").value')" light
ab fill '#f-BOT_LANG' pl >/dev/null
ab select '#f-BOT_THEME' dark >/dev/null
ab select '#f-PRESENCE' on >/dev/null
grep -qx "BOT_LANG='pl'" <<<"$(out_text)" || fail "R56j: no BOT_LANG line for pl"
grep -qx "BOT_THEME='dark'" <<<"$(out_text)" || fail "D327: no BOT_THEME line for dark"
grep -qx "PRESENCE='on'" <<<"$(out_text)" || fail "R56j: no PRESENCE line for on"
ab fill '#f-SMS_ADMINS' +48500000001 >/dev/null
expect "remote SIM choices" "$(js '[...document.getElementById("f-SMS_REMOTE_SIM").options].map(o => o.value).join(",")')" 0,1
expect "SMS keys after SMS_ADMINS" "$(visible '[data-key^=SMS_],[data-key=ROUTER_NAME]')" 5
ab fill '#f-ROOT_PASSWORD' 'fake-pass-q7x9' >/dev/null
expect "hash hidden after a password" "$(visible '[data-key=ROOT_PASSWORD_HASH]')" 0
ab fill '#f-ROOT_PASSWORD' '' >/dev/null
ab fill '#f-ROOT_PASSWORD_HASH' 'x' >/dev/null
expect "password hidden after a hash" "$(visible '[data-key=ROOT_PASSWORD]')" 0
load_lines() { # load_lines TEXT: load the text into the form
    js "document.getElementById('load-text').value = $(jq -Rs . <<<"$1"); 'ok'" >/dev/null
    ab click '#load-btn' >/dev/null
}
load_lines "ROOT_PASSWORD='fake-pass-q7x9'"$'\n'"ROOT_PASSWORD_HASH='x'"
expect "both root keys shown when both set" "$(visible '[data-key^=ROOT_PASSWORD]')" 2
expect "both root keys noted" "$(( $(at_key ROOT_PASSWORD note) + $(at_key ROOT_PASSWORD_HASH note) ))" 2

# R57b: an empty WIFI_KEY and ROOT_PASSWORD each have a button that draws a password in the form
# build.sh draws them; the button is gone while the field holds a value, so it replaces nothing,
# and build.sh accepts the text
ab click '#reset-btn' >/dev/null
DRAWN='^[a-km-np-z2-9]{4}(-[a-km-np-z2-9]{4}){2}$'
expect "draw buttons on the defaults" "$(visible '.draw')" 2
ab click '#d-WIFI_KEY' >/dev/null
wifi=$(js 'document.getElementById("f-WIFI_KEY").value')
[[ $wifi =~ $DRAWN ]] || fail "R57b: the drawn WIFI_KEY has another form (${#wifi} characters)"
expect "draw button after a draw" "$(visible '[data-key=WIFI_KEY] .draw')" 0
expect "WIFI_KEY note after a draw" "$(at_key WIFI_KEY note)" 0
grep -qx "WIFI_KEY='$wifi'" <(out_text) || fail "R57b: the drawn WIFI_KEY is not in the text"
ab click '#d-ROOT_PASSWORD' >/dev/null
root=$(js 'document.getElementById("f-ROOT_PASSWORD").value')
[[ $root =~ $DRAWN ]] || fail "R57b: the drawn ROOT_PASSWORD has another form (${#root} characters)"
[ "$root" != "$wifi" ] || fail "R57b: two draws gave the same password"
expect "root note after a draw" "$(at_key ROOT_PASSWORD note)" 0
save_to "$P/drawn.conf"
render_ok drawn
ab fill '#f-WIFI_KEY' '' >/dev/null
expect "draw button back at an emptied field" "$(visible '[data-key=WIFI_KEY] .draw')" 1
ab fill '#f-WIFI_KEY' 'fake-pass-q7x9' >/dev/null
expect "no draw button at a typed password" "$(visible '[data-key=WIFI_KEY] .draw')" 0

# R56g, R56i: the OP_ keys appear with OP_MCCMNC, and the preview reads a pasted balance reply with
# the pattern as the router would: the amount with a dot, the currency and the date; a reply that
# does not fit and a pattern the router would reject are said so. The preview stops no text.
ab click '#reset-btn' >/dev/null
expect "OP keys on the defaults" "$(visible '[data-key^=OP_]')" 1
expect "preview hidden on the defaults" "$(visible '#op-test')" 0
ab fill '#f-OP_MCCMNC' 99977 >/dev/null
expect "OP keys after OP_MCCMNC" "$(visible '[data-key^=OP_]')" 8
expect "preview shown with the OP keys" "$(visible '#op-test')" 1
ab fill '#f-OP_CURRENCY' USD >/dev/null
ab fill '#f-OP_BALANCE_REPLY_PATTERN' 'Your balance is {amount} USD, valid till {month}/{day}' >/dev/null
preview() { # preview REPLY: the text of the preview for a pasted reply
    ab fill '#op-reply' "$1" >/dev/null
    js 'document.getElementById("op-result").hidden ? "" : document.getElementById("op-result").textContent'
}
expect "preview of a fitting reply" "$(preview 'Your balance is 3,20 USD, valid till 3/27')" \
    "The router would read: 3.20 USD, valid until 27 Mar."
grep -q 'does not fit' <<<"$(preview 'hello from the operator')" || fail "R56i: no word about a reply that does not fit"
expect "preview without a reply" "$(preview '')" ""
for bad in 'Balance without the amount' 'Balance {amount} {amount}' 'Balance {amount} till {day}' \
    'Balance {amount} {year}' 'Balance {any} {amount}' 'Balance {any}.{amount}' 'Balance [0-9]*{amount}'; do
    ab fill '#f-OP_BALANCE_REPLY_PATTERN' "$bad" >/dev/null
    grep -q 'not valid' <<<"$(preview 'Balance 12.50')" || fail "R56i: the preview took the pattern '$bad'"
done
ab fill '#f-OP_BALANCE_REPLY_PATTERN' 'Saldo{any}: {amount}' >/dev/null
expect "preview without a date" "$(preview 'Saldo na dan 5.1: 12.50 EUR')" "The router would read: 12.50 USD."
expect "no mark from the preview" "$(visible '[data-key] .err')" 0
# The preview against the router's own code (operators.sh, notify.sh), run by the shell of the
# sh -n check: for each pattern and reply both give the same verdict, amount and date.
ROOTFS=$LW_WORK/dl/x86/rootfs
if [ -x "$ROOTFS/bin/busybox" ]; then
    ROUTER_SH=("$ROOTFS/lib/ld-musl-x86_64.so.1" --library-path "$ROOTFS/lib:$ROOTFS/usr/lib" "$ROOTFS/bin/busybox" sh)
else
    ROUTER_SH=("$(command -v busybox || fail "no busybox to run the router's preset code")" sh)
fi
# shellcheck disable=SC2016  # the $ belong to the script the router's shell runs
ROUTER_READS='. "$1" && . "$2" && . "$5" || exit 3
NT_LANG_DIR=$6
nt_p_set BALANCE_REPLY_PATTERN "$3" && nt_p_compile "$NT_P_PAT" || { echo invalid; exit 0; }
NT_P_STATE=ok NT_P_FROM=x NT_P_CUR=USD
amount=$(nt_amount x "$4" store)
[ -n "$amount" ] || { echo nofit; exit 0; }
nt_translate "$4" "$amount"'
router_reads() { # router_reads PATTERN REPLY: invalid, nofit, or the line "= Balance ..." of the chat
    "${ROUTER_SH[@]}" -c "$ROUTER_READS" sh "$FW/src/files/usr/lib/lw/notify.sh" \
        "$FW/src/files/usr/lib/lw/operators.sh" "$1" "$2" "$FW/src/files/usr/lib/lw/lang.sh" \
        "$FW/src/files/usr/share/lw/lang" || fail "the router's preset code did not run"
}
page_reads() { # page_reads PATTERN REPLY: the same three answers from the page's preview
    local text
    text=$(js "(() => { const set = (id, value) => { const e = document.getElementById(id); e.value = value; e.dispatchEvent(new Event('input')); }; set('f-OP_BALANCE_REPLY_PATTERN', $(jq -Rn --arg v "$1" '$v')); set('op-reply', $(jq -Rn --arg v "$2" '$v')); return document.getElementById('op-result').textContent; })()")
    case $text in
        *'not valid'*) echo invalid ;;
        *'does not fit'*) echo nofit ;;
        'The router would read: '*.) text=${text#The router would read: } && echo "= Balance ${text%.}" ;;
        *) echo "unexpected preview: $text" ;;
    esac
}
cases=0
while IFS='|' read -r pattern reply want; do
    router=$(router_reads "$pattern" "$reply")
    expect "the router's code for '$pattern' and '$reply'" "$router" "$want"
    expect "the preview for '$pattern' and '$reply'" "$(page_reads "$pattern" "$reply")" "$router"
    cases=$((cases + 1))
done <<'CASES'
Imate: {amount} do {day}.{month}.|Imate: 0.31 do 05.01.; ostalo|= Balance 0.31 USD, valid until 5 Jan
Imate: {amount} do {day}.{month}.|  Imate:0,31 do 5.1.|= Balance 0.31 USD, valid until 5 Jan
Imate: {amount} do {day}.{month}.|Imate: 0.31 do 05.13.|= Balance 0.31 USD, valid until unknown
Imate: {amount} do {day}.{month}.|imate: 0.31 do 05.01.|nofit
Imate: {amount} do {day}.{month}.|Stanje: Imate: 0.31 do 05.01.|nofit
Saldo{any}: {amount}|Saldo na dan 5.1: 12.50 EUR|= Balance 12.50 USD
Balance {any}EUR {amount} ({month}/{day})|Balance of your account EUR 7 (3/27) thanks|= Balance 7 USD, valid until 27 Mar
{any}={amount}|a=1 b=22.5 c=3 d|= Balance 3 USD
Stanje {any} iznosi {amount}|Stanje racuna iznosi iznosi 4.5|= Balance 4.5 USD
A+B (x); {amount}|A+B (x); 10|= Balance 10 USD
Rest {amount} {any}/{day}.{month}|Rest 5 until 1/2/3.4|= Balance 5 USD, valid until 3 Apr
Bal: {amount}|Bal: 12.|= Balance 12 USD
Bal: {amount}|Bal: .5|nofit
Bal: {amount}.|Bal: 12.5|= Balance 12 USD
Bal: {amount}.|Bal: 12.50.|= Balance 12.50 USD
Bal_x-y: {amount}|Bal_x-y: 1,5|= Balance 1.5 USD
Bal {amount} {amount}|Bal 1 2|invalid
Bal {any} {amount}|Bal x 1|invalid
Bal {any}1.5{amount}|Bal x1.52|invalid
Bal {amount} {day}|Bal 1 2|invalid
Bal {amount} {year}|Bal 1 2|invalid
Bal {amount} [x]|Bal 1 [x]|invalid
Bal {amount} *|Bal 1 *|invalid
Bal {amount} 01234567890123456789012345678901234567890123456789012345678901234567|Bal 1|invalid
Bal {amount} 0123456789012345678901234567890123456789012345678901234567890123456|Bal 1 0123456789012345678901234567890123456789012345678901234567890123456|= Balance 1 USD
CASES
expect "pattern and reply cases" "$cases" 25
ab click '#reset-btn' >/dev/null
expect "reply box after a reset" "$(js 'document.getElementById("op-reply").value')" ""

# TIMEZONE follows ZONENAME and stays hidden while it holds the listed string; a loaded profile whose
# TIMEZONE differs, or whose ZONENAME is not listed, shows it with a note and keeps the loaded values
ab click '#reset-btn' >/dev/null
expect "TIMEZONE hidden on the defaults" "$(visible '[data-key=TIMEZONE]')" 0
ab select '#f-ZONENAME' 'America/New_York' >/dev/null
grep -qx "TIMEZONE='EST5EDT,M3.2.0,M11.1.0'" <(out_text) || fail "TIMEZONE did not follow ZONENAME"
expect "TIMEZONE hidden after a listed zone" "$(visible '[data-key=TIMEZONE]')" 0
load_lines "TIMEZONE='UTC0'"$'\n'"ZONENAME='Europe/Warsaw'"
expect "TIMEZONE shown when it differs" "$(visible '[data-key=TIMEZONE]')" 1
expect "TIMEZONE note when it differs" "$(at_key TIMEZONE note)" 1
grep -qx "TIMEZONE='UTC0'" <(out_text) || fail "a loaded TIMEZONE was replaced"
load_lines "TIMEZONE='XYZ-3'"$'\n'"ZONENAME='Mars/Olympus'"
expect "TIMEZONE shown for an unlisted zone" "$(visible '[data-key=TIMEZONE]')" 1
expect "unlisted zone kept" "$(js 'document.getElementById("f-ZONENAME").value')" Mars/Olympus
grep -qx "ZONENAME='Mars/Olympus'" <(out_text) || fail "an unlisted ZONENAME was not kept"
ab select '#f-ZONENAME' 'Europe/Podgorica' >/dev/null
expect "TIMEZONE hidden after picking a zone" "$(visible '[data-key=TIMEZONE]')" 0
grep -qx "TIMEZONE='CET-1CEST,M3.5.0,M10.5.0/3'" <(out_text) || fail "TIMEZONE did not follow the picked zone"
# R3c: an empty TIMEZONE is filled by the build from a listed zone, so it stays hidden; with an
# unlisted zone the build cannot fill it, so it is shown with a note
load_lines "TIMEZONE=''"$'\n'"ZONENAME='Europe/Warsaw'"
expect "empty TIMEZONE hidden for a listed zone" "$(visible '[data-key=TIMEZONE]')" 0
grep -qx "TIMEZONE=''" <(out_text) || fail "a loaded empty TIMEZONE was changed"
load_lines "TIMEZONE=''"$'\n'"ZONENAME='Mars/Olympus'"
expect "empty TIMEZONE shown for an unlisted zone" "$(visible '[data-key=TIMEZONE]')" 1
expect "empty TIMEZONE note for an unlisted zone" "$(at_key TIMEZONE note)" 1

# R70, R70a to R70d, R70b, R57: the Tailscale group shows its keys with TS_ENABLED=1; its notes and
# marks come with their conditions, and no mark stops the text
note_of() { js "document.querySelector('[data-key=$1] .note').textContent"; }
ab click '#reset-btn' >/dev/null
expect "only TS_ENABLED on the defaults" "$(visible '[data-key^=TS_]')" 1
expect "ts key help hidden on the defaults" "$(visible '#ts-key-help')" 0
ab select '#f-TS_ENABLED' 1 >/dev/null
expect "TS keys after TS_ENABLED=1" "$(visible '[data-key^=TS_]')" 3
expect "ts key help shown with TS on" "$(visible '#ts-key-help')" 1
grep -q '18 MB' <<<"$(note_of TS_ENABLED)" || fail "R70: the size note lacks the image size"
expect "D371: no LOG_LEVEL note with TS on" "$(at_key LOG_LEVEL note)" 0
# R70a: no Telegram and no SMS admins: the link only over SSH, and the text is still made
grep -q 'lw-tailscale link' <<<"$(note_of TS_ENABLED)" || fail "R70a: no SSH warning without Telegram"
ab fill '#f-TG_BOT_TOKEN' 1:x >/dev/null
grep -q 'lw-tailscale link' <<<"$(note_of TS_ENABLED)" || fail "R70a: no SSH warning with the token only"
ab fill '#f-TG_CHAT_ID' 5 >/dev/null
expect "no SSH warning with Telegram on" "$(js "document.querySelector('[data-key=TS_ENABLED] .note').textContent.includes('lw-tailscale')")" false
grep -qx "TS_ENABLED='1'" <(out_text) || fail "R57: the Tailscale notes stopped the text"
# R70c: a key of the wrong kind is marked at the key, with the words of the kind; the text is made
ab fill '#f-TS_AUTHKEY' 'tskey-api-q7x9' >/dev/null
expect "API token marked at the key" "$(at_key TS_AUTHKEY note)" 1
grep -q 'OAuth client secret' <<<"$(note_of TS_AUTHKEY)" || fail "R70c: no word about an API token"
ab fill '#f-TS_AUTHKEY' 'tskey-client-q7x9' >/dev/null
grep -q 'OAuth client secret' <<<"$(note_of TS_AUTHKEY)" || fail "R70c: no word about a client secret"
ab fill '#f-TS_AUTHKEY' 'tskey_auth-q7x9' >/dev/null
expect "other format marked at the key" "$(at_key TS_AUTHKEY note)" 1
grep -q 'Not a Tailscale auth key' <<<"$(note_of TS_AUTHKEY)" || fail "R70c: no word about the format"
expect "no red mark for a key" "$(visible '[data-key] .err')" 0
grep -qx "TS_AUTHKEY='tskey_auth-q7x9'" <(out_text) || fail "R57: a marked key stopped the text"
ab fill '#f-TS_AUTHKEY' 'tskey-auth-' >/dev/null
expect "a bare prefix marked at the key" "$(at_key TS_AUTHKEY note)" 1
ab fill '#f-TS_AUTHKEY' 'tskey-auth-Q7x9-ab' >/dev/null
expect "a valid key is not marked" "$(at_key TS_AUTHKEY note)" 0
ab fill '#f-TS_AUTHKEY' '' >/dev/null
expect "an empty key is not marked" "$(at_key TS_AUTHKEY note)" 0
# R70d: TS_ENABLED=0 with a key or an advertised LAN marks TS_ENABLED with the words of the stop;
# the hidden LAN and key keep their values (R56g), and the text is still made
ab fill '#f-TS_AUTHKEY' 'tskey-auth-Q7x9-ab' >/dev/null
ab select '#f-TS_ADVERTISE_LAN' 1 >/dev/null
ab select '#f-TS_ENABLED' 0 >/dev/null
expect "TS_ENABLED marked with TS off and a key" "$(at_key TS_ENABLED note)" 1
grep -q 'build.sh stops' <<<"$(note_of TS_ENABLED)" || fail "R70d: TS_ENABLED lacks the words of the stop"
expect "LAN kept visible with its value" "$(visible '[data-key=TS_ADVERTISE_LAN]')" 1
expect "key kept visible with its value" "$(visible '[data-key=TS_AUTHKEY]')" 1
expect "no red mark with TS off" "$(visible '[data-key] .err')" 0
grep -qx "TS_ENABLED='0'" <(out_text) || fail "R57: the TS_ENABLED mark stopped the text"
ab select '#f-TS_ENABLED' 1 >/dev/null
grep -q 'build.sh stops' <<<"$(note_of TS_ENABLED)" && fail "R70d: the stop words stay with TS on"
ab select '#f-TS_ADVERTISE_LAN' 0 >/dev/null
ab fill '#f-TS_AUTHKEY' '' >/dev/null
ab select '#f-TS_ENABLED' 0 >/dev/null
expect "no TS_ENABLED note with TS off and nothing set" "$(at_key TS_ENABLED note)" 0
# R70b: a LAN of 192.168.0.x or 192.168.1.x with TS_ADVERTISE_LAN=1 shows the warning and the button
ab click '#reset-btn' >/dev/null
ab select '#f-TS_ENABLED' 1 >/dev/null
ab select '#f-TS_ADVERTISE_LAN' 1 >/dev/null
grep -q 'network of many homes' <<<"$(note_of TS_ADVERTISE_LAN)" || fail "R70b: no warning on the default LAN"
expect "LAN button on the default LAN" "$(visible '#mv-TS_ADVERTISE_LAN')" 1
for lan in 192.168.0.7 192.168.1.250 192.168.01.7; do
    ab fill '#f-LAN_IP' "$lan" >/dev/null
    expect "warning on $lan" "$(at_key TS_ADVERTISE_LAN note)" 1
    expect "button on $lan" "$(visible '#mv-TS_ADVERTISE_LAN')" 1
done
for lan in 192.168.2.1 192.168.10.1 10.0.0.1; do
    ab fill '#f-LAN_IP' "$lan" >/dev/null
    expect "no warning on $lan" "$(at_key TS_ADVERTISE_LAN note)" 0
    expect "no button on $lan" "$(visible '#mv-TS_ADVERTISE_LAN')" 0
done
ab fill '#f-LAN_IP' 192.168.1.1 >/dev/null
ab select '#f-TS_ADVERTISE_LAN' 0 >/dev/null
expect "no warning with the LAN off" "$(at_key TS_ADVERTISE_LAN note)" 0
ab select '#f-TS_ADVERTISE_LAN' 1 >/dev/null
# the button draws 192.168.<n>.1 with n from 20 to 250 and changes no other value; 5000 draws show
# every one of the 231 values
before=$(out_text | grep -v '^LAN_IP=')
drawn=$(js "(() => { const out = []; for (let i = 0; i < 5000; i++) { document.getElementById('mv-TS_ADVERTISE_LAN').click(); out.push(document.getElementById('f-LAN_IP').value); } return JSON.stringify(out); })()")
range=$(jq -ec '[.[] | capture("^192[.]168[.](?<n>[0-9]+)[.]1$").n | tonumber] | [min, max, (unique | length)]' <<<"$drawn") ||
    fail "R70b: a draw is not 192.168.<n>.1: $drawn"
expect "draws from 20 to 250, all 231 seen" "$range" "[20,250,231]"
expect "the draws change no other value" "$(out_text | grep -v '^LAN_IP=')" "$before"
expect "no warning after a draw off the home networks" "$(at_key TS_ADVERTISE_LAN note)" 0
expect "no button after a draw off the home networks" "$(visible '#mv-TS_ADVERTISE_LAN')" 0
[ -n "$(out_text)" ] || fail "R57: the LAN warning stopped the text"

# Copy: the text lands on the clipboard (pasted into the load box, since a page may not read it back)
ab click '#reset-btn' >/dev/null
fill_all "$FILLED"
ab click '#copy-btn' >/dev/null
wait_for 'document.getElementById("copy-status").textContent !== ""'
expect "Copy status" "$(js 'document.getElementById("copy-status").textContent')" "Copied. Paste it into the secret LW_PROFILE."
ab focus '#load-text' >/dev/null
ab clipboard paste >/dev/null
diff <(grep -E '^[A-Z]' "$FILLED") <(js 'document.getElementById("load-text").value') >"$SCRATCH/diff" ||
    fail "R56b: the copied text differs from the fixture: $(head -n 3 "$SCRATCH/diff")"

# Light and dark, and no sideways scroll on a phone
light=$(js 'getComputedStyle(document.body).backgroundColor')
ab set media dark >/dev/null
dark=$(js 'getComputedStyle(document.body).backgroundColor')
[ "$light" != "$dark" ] || fail "no dark colours: $light"
ab set media light >/dev/null
ab set viewport 375 800 >/dev/null
expect "no sideways scroll" "$(js 'document.documentElement.scrollWidth <= document.documentElement.clientWidth')" true
ab set viewport 1280 800 >/dev/null

expect "policy violations" "$(js 'JSON.stringify(window.__csp || [])')" "[]"

# R56c: a reload shows generic.conf again; nothing in the browser's storage
ab fill '#f-HOSTNAME' changed >/dev/null
ab reload >/dev/null
diff <(kv "$FW/profiles/generic.conf") <(out_text | sed -n "s/^\\([A-Z][A-Z0-9_]*\\)='\\(.*\\)'\$/\\1\\t\\2/p") >"$SCRATCH/diff" ||
    fail "R56c: a reload did not bring back generic.conf: $(head -n 3 "$SCRATCH/diff")"
expect "load box after reload" "$(js 'document.getElementById("load-text").value')" ""
expect "localStorage" "$(js 'localStorage.length')" 0
expect "sessionStorage" "$(js 'sessionStorage.length')" 0
expect "cookies" "$(js 'document.cookie')" ""
expect "IndexedDB" "$(js '(async () => "n" + (indexedDB.databases ? (await indexedDB.databases()).length : 0))()')" n0

# R58: the request log of the whole session (open, fill, load, copy, save, reload) is the file itself
log=$(ab network requests)
echo "$log" >"$SCRATCH/requests.log"
[ -n "$log" ] || fail "R58: the request log is empty, so it proves nothing"
other=$(grep -vF " $URL (Document)" <<<"$log" || true)
[ -z "$other" ] || fail "R58: the page made a request besides the file itself: $other"
expect "resources the page loaded" "$(js 'performance.getEntriesByType("resource").length')" 0

echo "$(grep -c . <<<"$log") requests, all the file itself; $(kv "$FILLED" | wc -l) keys typed"

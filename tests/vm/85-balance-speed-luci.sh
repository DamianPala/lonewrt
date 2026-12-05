#!/usr/bin/env bash
# Balance and Speed test on Status > Internet (R113 to R114b, R41c, R109c to R109e, D394, D395, D401) on the generic
# image (no bot) with the real LuCI, rpcd, cgi-io and uhttpd. The speed test tool and sms_tool are stand-ins in the
# guest (a tool that answers after 3 s with made-up numbers; a modem store and a send log in /tmp/lwvm), everything
# else is the image's: through real sessions a write session starts a speed test (the call returns at once, a second
# start is refused, the result is there when the test ends and the detached test leaves no process), the router
# refuses each case of R114a (EDGE, a failure, no signal log line yet) by itself, a balance query sends one SMS, a
# second one within 2 min sends none, the reply the stand-in puts into the store becomes the reading through `poll`
# and `state`, and a read-only session sees the state and the result and is refused by the router (HTTP 403) on
# `start`, `query` and `poll` and on a command line the ACL does not list. With agent-browser the write session then
# runs a speed test and a balance check on the page to their results, and the read-only session sees both sections
# with no button. Needs curl and jq on the host (SKIP without them); the browser part is skipped with a note when
# agent-browser is missing. All numbers, senders and texts are made up.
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
SESSION=lwvm-bs-$$
export AGENT_BROWSER_DEFAULT_TIMEOUT=30000
ab() { "$AB_BIN" --session "$SESSION" --ignore-https-errors "$@"; }
trap 'SESSION=lwvm-bs-rw-$$ ab close >/dev/null 2>&1 || true; SESSION=lwvm-bs-ro-$$ ab close >/dev/null 2>&1 || true; vm_cleanup' EXIT

vm_init
vm_start --https
must "guest boots" vm_wait_ready
PORT=$(cat "$RUN/https_port")
BASE=https://127.0.0.1:$PORT
up() { curl -sk -o /dev/null -w '%{http_code}' --max-time 5 "$BASE/" | grep -qE '^(200|30[0-9])$'; }
wait_up() { for _ in $(seq 90); do up && return 0; sleep 1; done; return 1; }
must "uhttpd serves LuCI within 90 s" wait_up

# --- the files, in every image -----------------------------------------------------------------------------------
gcheck "the two modules, the two programs and the two ACL files are in the image" \
    'test -f /www/luci-static/resources/lw/balance.js && test -f /www/luci-static/resources/lw/speedtest.js &&
     test -x /usr/libexec/lw-speedtest-action && test -x /usr/libexec/lw-balance-action &&
     test -f /usr/share/rpcd/acl.d/lw-speedtest.json && test -f /usr/share/rpcd/acl.d/lw-balance.json'
gcheck "an image without the bot: no notification service runs" '! pgrep -f "lw-notify" >/dev/null'

# --- the stand-ins and the planted state ------------------------------------------------------------------------------
must "cron stopped" vm_sh '/etc/init.d/cron stop'
install_standins() {
    vm_sh '
mkdir -p /tmp/lwvm/sms
[ -e /usr/bin/speedtest.real ] || { [ -e /usr/bin/speedtest ] && mv /usr/bin/speedtest /usr/bin/speedtest.real; }
cat >/usr/bin/speedtest <<"EOF_ST"
#!/bin/sh
echo x >>/tmp/lwvm/st-calls
sleep 3
echo "{\"server\":{\"name\":\"Exampletown\",\"sponsor\":\"Example ISP\",\"distance\":12},\"ping\":38,\"jitter\":4,\"download_mbit\":98.81,\"upload_mbit\":62.32}"
EOF_ST
chmod +x /usr/bin/speedtest
[ -e /usr/bin/sms_tool.real ] || mv /usr/bin/sms_tool /usr/bin/sms_tool.real
cat >/usr/bin/sms_tool <<"EOF_SMS"
#!/bin/sh
# made-up modem: the SIM of preset 29702, a store of files in /tmp/lwvm/sms, a log of what was sent
while [ $# -gt 0 ]; do
    case $1 in
        -d | -s | -b | -f) shift 2 ;;
        -j | -R | -r | -a | -h) shift ;;
        *) break ;;
    esac
done
case $1 in
    at)
        case $2 in
            AT+CIMI) printf "\r\n297020000000123\r\n\r\n" ;;
            *) exit 1 ;;
        esac ;;
    recv)
        printf "{\"msg\":["
        sep=
        for f in /tmp/lwvm/sms/*.json; do
            [ -f "$f" ] || continue
            printf "%s%s" "$sep" "$(cat "$f")"
            sep=,
        done
        printf "]}\n" ;;
    send) echo "$2 $3" >>/tmp/lwvm/sms-sent; echo "sms sent sucessfully: 1" ;;
    *) exit 2 ;;
esac
EOF_SMS
chmod +x /usr/bin/sms_tool'
}
must "stand-ins for the speed test tool and sms_tool" install_standins
plant() {
    vm_sh '
mkdir -p /var/state; : >/var/state/dnsmasqsec
rm -f /etc/wwan-recover.state /tmp/lw-edge /tmp/lwvm/st-calls /tmp/lwvm/sms-sent /tmp/lwvm/sms/*
rm -rf /tmp/lw-notify /tmp/lw-balance /etc/lw-balance
N=$(date +%s)
printf "%s zsnt=6 net=LTE-A_B3_(1800_MHz)_/_B1_(2100_MHz) pb=B3(1800_MHz) rsrp=-95dBm sinr=12dB rtt=41\n" "$(date -d "@$((N - 60))" "+%Y-%m-%d_%H:%M:%S")" >/tmp/lw-signal.log'
}
must "a signal log line, no failure, no EDGE, a synced clock" plant

# --- real sessions: write and read only ------------------------------------------------------------------------------------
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
# D401: what the page asks to tell a writer from a reader is `session access` for the write part of each group, through
# the router's own ubus; a session that cannot ask (no `unauthenticated` group in its read list) gets an error
access_of() { # SID GROUP
    curl -sk --max-time 20 -H 'Content-Type: application/json' \
        --data "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"call\",\"params\":[\"$1\",\"session\",\"access\",{\"scope\":\"access-group\",\"object\":\"$2\",\"function\":\"write\"}]}" \
        "$BASE/ubus" | jq -r 'if (.result[1] // null) != null then (.result[1].access | tostring) else "none" end'
}
for g in lw-speedtest lw-balance; do
    check "$g: the write session holds the write part" test "$(access_of "$SID_RW" "$g")" = true
    check "$g: the read-only session does not" test "$(access_of "$SID_RO" "$g")" = false
done
check "a session that cannot ask gets no answer, and the page then shows no button" test "$(access_of "$SID_NO" lw-speedtest)" = none
ST=/usr/libexec/lw-speedtest-action
BA=/usr/libexec/lw-balance-action
exec_call() {
    CODE=$(curl -sk --max-time 70 -o "$RUN/body" -w '%{http_code}' --data-urlencode "sessionid=$1" --data-urlencode "command=$2" \
        --data-urlencode stderr=0 "$BASE/cgi-bin/cgi-exec") || CODE=000
    BODY=$(cat "$RUN/body" 2>/dev/null)
}
jqb() { printf '%s' "$BODY" | jq -r "$1"; }
is_body() { [ "$CODE" = 200 ] && [ "$(jqb "$1")" = "$2" ]; }
refused() { # SID COMMANDLINE WHAT
    exec_call "$1" "$2"
    check "$3: refused by the router (HTTP 403, no program output)" bash -c "[ '$CODE' = 403 ] && ! printf '%s' '$BODY' | grep -q '\"code\"'"
}
# ash reports a failed < redirect before 2>/dev/null takes effect, so test for the file first
st_calls() { vm_sh 'if [ -f /tmp/lwvm/st-calls ]; then wc -l </tmp/lwvm/st-calls; else echo 0; fi' | tr -d '\r\n '; }
sms_sent() { vm_sh 'if [ -f /tmp/lwvm/sms-sent ]; then wc -l </tmp/lwvm/sms-sent; else echo 0; fi' | tr -d '\r\n '; }

# --- the speed test through the sessions (R114, R114b) -----------------------------------------------------------------------------
exec_call "$SID_RO" "$ST state"
check "read-only session: state is answered, a test may start" is_body '[.code, (.available | tostring), .reason] | join(" ")' 'state true '
refused "$SID_RO" "$ST start" "read-only session: start"
check "the refused start ran no tool" test "$(st_calls)" = 0
refused none "$ST state" "no session: state"
refused "$SID_NO" "$ST state" "no-group session: state"
refused "$SID_NO" "$BA state" "no-group session: balance state"
refused "$SID_RW" "$ST run" "the worker is in no ACL"
refused "$SID_RW" "$ST start now" "an exact command line only: start with an argument"
T_START=$SECONDS
exec_call "$SID_RW" "$ST start"
check "write session: the start is answered at once with started" is_body '.code' started
check "the call did not wait for the test (3 s)" bash -c "[ $((SECONDS - T_START)) -le 2 ]"
exec_call "$SID_RW" "$ST start"
check "a second start while it runs is refused: running (R41c)" is_body '.code' running
exec_call "$SID_RO" "$ST state"
check "the read-only session sees it run" is_body '[(.running | tostring), .by] | join(" ")' 'true luci'
wait_done() { for _ in $(seq 30); do exec_call "$SID_RO" "$ST state"; [ "$(jqb .running)" = false ] && return 0; sleep 2; done; return 1; }
must "the test ends within 60 s" wait_done
# must runs wait_done in a subshell, so read the state again for the checks below
exec_call "$SID_RO" "$ST state"
check "its result: download 99, upload 62, ping 38, jitter 4, 12 km, today" is_body '[.result.status, .result.download, .result.upload, .result.ping, .result.jitter, .result.distance, .result.server, (.result.today | tostring)] | join("|")' 'ok|99|62|38|4|12|Example ISP, Exampletown|true'
check "one tool ran for the two starts" test "$(st_calls)" = 1
gcheck "the detached test left no process" '! pgrep -f "lw-speedtest-action|stubs|speedtest" >/dev/null'
gcheck "nothing was written to flash for the test (R41b)" '! find /etc -newer /tmp/lwvm/st-calls -type f 2>/dev/null | grep -q .'
# R114a: the router refuses by itself, whatever the page showed
vm_sh ': >/tmp/lw-edge' >/dev/null
exec_call "$SID_RW" "$ST start"
check "EDGE: start refused" is_body '.code' edge
exec_call "$SID_RO" "$ST state"
check "EDGE: the state says the same" is_body '[(.available | tostring), .reason] | join(" ")' 'false edge'
vm_sh 'rm -f /tmp/lw-edge; printf "cycles=2\nreboots=0\nclass=hang\npassive=0\n" >/etc/wwan-recover.state' >/dev/null
exec_call "$SID_RW" "$ST start"
check "a failure: start refused" is_body '.code' failure
vm_sh 'rm -f /etc/wwan-recover.state; mv /tmp/lw-signal.log /tmp/lw-signal.log.keep' >/dev/null
exec_call "$SID_RW" "$ST start"
check "no signal log line yet: start refused" is_body '.code' no_signal
vm_sh 'mv /tmp/lw-signal.log.keep /tmp/lw-signal.log' >/dev/null
check "the refusals started no tool" test "$(st_calls)" = 1

# --- the balance through the sessions (R113 to R113d) ------------------------------------------------------------------------------------
exec_call "$SID_RO" "$BA state"
check "read-only session: the balance state, nothing known yet" is_body '[.code, .preset, .amount] | join("|")' 'ok|unknown|'
refused "$SID_RO" "$BA query" "read-only session: query"
refused "$SID_RO" "$BA poll" "read-only session: poll"
exec_call "$SID_RW" "$BA query"
check "write session: the query goes out" is_body '[.code, .channel, (.active | tostring), .preset] | join("|")' 'ok|luci|true|available'
check "one SMS, the preset's query to the preset's number" test "$(sms_sent)" = 1 -a "$(vm_sh 'cat /tmp/lwvm/sms-sent' | tr -d '\r')" = '1466 RACUN'
exec_call "$SID_RW" "$BA query"
check "a second query within 2 min joins the first" is_body '.code' rate_limited
check "and sends no second SMS (R113c)" test "$(sms_sent)" = 1
vm_sh 'printf "{\"index\":1,\"sender\":\"1466\",\"timestamp\":\"12/05/26 10:00:00\",\"content\":\"Imate: 12.38 do 01.02.;\"}" >/tmp/lwvm/sms/1.json' >/dev/null
sleep 16
exec_call "$SID_RW" "$BA poll"
check "the poll finds the reply" is_body '.code' ok
exec_call "$SID_RO" "$BA state"
check "the read-only session sees the reading" is_body '[.amount, .currency, (.answered | tostring)] | join("|")' '12.38|EUR|true'
gcheck "the reading is kept as the one last known balance" 'grep -q "12.38" /etc/lw-balance/lastbal'

# --- the browser: the write session runs both, the read-only session sees both with no button ------------------------------------------------------
if [ "$BROWSER" = 0 ]; then
    note "agent-browser is missing: the sections are not looked at in a browser here"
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
browser_login() { # USER
    local ref
    for _ in 1 2 3 4 5; do
        ab fill 'input[name=luci_username]' "$1" >/dev/null
        ab fill 'input[name=luci_password]' "$PW" >/dev/null
        ref=$(ab snapshot -i | sed -n 's/.*button "Log in" \[ref=\(e[0-9]*\)\].*/\1/p' | head -n 1)
        if [ -n "$ref" ]; then ab click "@$ref" >/dev/null; else ab press Enter >/dev/null; fi
        wait_for 'document.querySelector("input[name=luci_password]") === null' 12 && return 0
    done
    return 1
}
open_internet() { # USER
    ab set viewport 1280 1600 >/dev/null
    ab open "$BASE/cgi-bin/luci/admin/status/internet" >/dev/null
    wait_for 'document.querySelector("input[name=luci_password]") !== null' 30 || return 1
    if ! browser_login "$1"; then
        # the login form of a second browser sometimes stays up; the session cookie of the curl login is the same session
        local name val
        read -r name val < <(awk '$6 ~ /^sysauth/ { print $6, $7 }' "$JAR.$1" | tail -n 1)
        [ -n "$val" ] || return 1
        echo "  ..    $1: the login form stayed up, the browser uses the session of the curl login"
        ab cookies set "$name" "$val" --url "$BASE/" >/dev/null || return 1
        ab open "$BASE/cgi-bin/luci/admin/status/internet" >/dev/null
    fi
    wait_for 'document.querySelector("[data-lw=speedtest]") !== null && document.querySelector("[data-lw=balance]") !== null' 60
}

must "fresh state for the browser" plant
SESSION=lwvm-bs-rw-$$
must "the write session opens Status > Internet" open_internet lwrw
check "the sections stand in the order of R111" is '
  [...document.querySelectorAll("[data-lw=page] .cbi-section h3")].map((e) => e.textContent).join("|") === "Connection|History|Balance|Speed test|Firmware information"'
check "Balance: Not checked yet, the button and its notes" is '
  (() => { const b = document.querySelector("[data-lw=balance]").innerText; return b.includes("Not checked yet") && b.includes("Check balance") &&
    b.includes("Sends an SMS to your mobile operator. No internet needed. If no reply comes, look in Modem › SMS Messages.") &&
    b.includes("Only while this page is open: this image does not check the balance on its own."); })()'
check "Speed test: the cost above the button" is '
  (() => { const s = document.querySelector("[data-lw=speedtest]").innerText; return s.includes("The test uses about 330 MB of mobile data and takes about 1 minute.") && s.includes("Run speed test"); })()'
js 'document.querySelector("[data-lw=run]").click(); true' >/dev/null
check "the click shows the wait" wait_for 'document.querySelector("[data-lw=testing]") !== null && document.querySelector("[data-lw=testing]").textContent === "Testing… This takes about 1 minute."' 15
check "the result shows on the open page within 120 s" wait_for 'document.querySelector("[data-lw=result]") !== null' 120
check "Download 99 Mbit/s · fast, Upload 62 Mbit/s and the line under them" is '
  (() => { const s = document.querySelector("[data-lw=speedtest]").innerText.replace(/\s+/g, " ");
    return s.includes("Download 99 Mbit/s · fast") && s.includes("Upload 62 Mbit/s") && s.includes("Ping 38 ms · jitter 4 ms · server Example ISP, Exampletown, 12 km"); })()'
js 'document.querySelector("[data-lw=check]").click(); true' >/dev/null
check "the balance click shows the wait" wait_for 'document.querySelector("[data-lw=balance] [data-lw=waiting]").textContent === "Waiting for your operator\u0027s SMS…"' 20
vm_sh 'printf "{\"index\":1,\"sender\":\"1466\",\"timestamp\":\"12/05/26 11:00:00\",\"content\":\"Imate: 12.38 do 01.02.;\"}" >/tmp/lwvm/sms/1.json' >/dev/null
check "the reply becomes the reading on the open page" wait_for 'document.querySelector("[data-lw=balance] [data-lw=reading]").textContent.startsWith("12.38 EUR")' 90
check "one query SMS in all" test "$(sms_sent)" = 1
ab close >/dev/null 2>&1 || true

SESSION=lwvm-bs-ro-$$
must "the read-only session opens the page" open_internet lwro
check "it sees the reading and the result, and no button in either section" is '
  (() => { const b = document.querySelector("[data-lw=balance]"), s = document.querySelector("[data-lw=speedtest]");
    return b.innerText.includes("12.38 EUR") && s.innerText.replace(/\s+/g, " ").includes("Download 99 Mbit/s") && b.querySelectorAll("button").length === 0 && s.querySelectorAll("button").length === 0 &&
      document.querySelector("[data-lw=balance] [data-lw=readonly]") !== null; })()'
ab set viewport 360 800 >/dev/null
ab reload >/dev/null
check "at 360 px nothing of the page is wider than the screen" wait_for '
  document.querySelector("[data-lw=speedtest]") !== null && (() => { const w = window.innerWidth; return [...document.querySelectorAll(".lwi *")].filter((e) => e.getBoundingClientRect().right > w + 1).length === 0 && document.documentElement.scrollWidth <= w; })()' 60

finish

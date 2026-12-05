#!/usr/bin/env bash
# The program and the ACL of the LuCI page Status > Tailscale (SPEC R115 to R115e, R109c, D392, D401) on a
# tailscale image with the real LuCI, rpcd, cgi-io and iproute2 (the checks the rootfs sandbox cannot make):
# the page's files are in the image and the menu entry shows for a session that has the group; a sign-out
# through a real LuCI session from the LAN side (the request comes over the forwarded HTTPS port, so
# REMOTE_ADDR is a LAN address) passes the path check of the program and is done; a session with only the
# read group, one with no group and a call without a session get a refusal from the router itself for `link`
# and `signout` (and, for no group or no session, for `state`), and nothing is signed out; the way of a
# request is told right from the real `ip route get` for a LAN, a Tailscale and a WireGuard address, IPv4
# and IPv6 (the Unverified item of R115d). The tailnet itself is a stand-in: a small `tailscale` script
# in the guest answers `status --json` and `logout` from one state file, so no internet and no account
# are needed. Needs curl and jq on the host; SKIP without them.
# shellcheck disable=SC2016 # guest scripts expand in the guest
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SCENARIO=tailscale-luci

if ! command -v curl >/dev/null || ! command -v jq >/dev/null; then
    echo "SKIP $SCENARIO: curl or jq is missing"
    exit 0
fi
LAN=192.168.213.1
IMG_TS=

# ts_image: generic.conf with Tailscale on and a made-up LAN, rendered and built like 80-tailscale.sh does
build_image() {
    local f=$VMWORK/profiles/ts-luci.conf kv
    mkdir -p "$VMWORK/profiles" "$VMWORK/logs"
    cp "$FW/profiles/generic.conf" "$VMWORK/profiles/generic.conf"
    cp "$FW/profiles/generic.conf" "$f"
    chmod 600 "$f"
    for kv in HOSTNAME=lwvm-ts "LAN_IP=$LAN" TS_ENABLED=1 WIFI_KEY=lwvm-wifi-key \
        "ROOT_PASSWORD_HASH=$(openssl passwd -6 -salt lwvmtest lwvm-test-password)"; do
        K=${kv%%=*} V=${kv#*=} awk '
            index($0, ENVIRON["K"] "=") == 1 { print ENVIRON["K"] "=\047" ENVIRON["V"] "\047"; next }
            { print }' "$f" >"$f.new"
        cat "$f.new" >"$f"
        rm -f "$f.new"
    done
    rm -rf "$VMWORK/render/ts-luci" "$VMWORK/render/ts-luci-passwords.txt"
    LW_PROFILES=$VMWORK/profiles "$FW/build.sh" --render-only ts-luci "$VMWORK/render/ts-luci" \
        >"$VMWORK/logs/ts-luci-render.log" 2>&1 || return 1
    IMG_TS=$(LWVM_NO_CURRENT=1 LWVM_LAN_IP=$LAN "$VMDIR/build-image.sh" "$VMWORK/render/ts-luci" \
        2>"$VMWORK/logs/ts-luci-image.log" | tail -n1)
}
# not through must: its subshell would drop IMG_TS
build_image || :
must "the tailscale image is built" test -f "$IMG_TS/disk.img"
# shellcheck disable=SC2034 # read by vm_init in lib.sh
IMAGE=$IMG_TS

vm_init
vm_start --https
must "guest boots" vm_wait_ready
PORT=$(cat "$RUN/https_port")
BASE=https://127.0.0.1:$PORT
up() { curl -sk -o /dev/null -w '%{http_code}' --max-time 5 "$BASE/" | grep -qE '^(200|30[0-9])$'; }
wait_up() { for _ in $(seq 90); do up && return 0; sleep 1; done; return 1; }
must "uhttpd serves LuCI within 90 s" wait_up
# the profile sets the root password by hash (build_image), so the image has no password card
ROOTPW=lwvm-test-password

# --- the files, in a tailscale image only (R109) ------------------------------------------------------------
gcheck "the page, its menu entry, its ACL file and its program are in the image" \
    'test -f /www/luci-static/resources/view/status/tailscale.js && test -f /usr/share/luci/menu.d/lw-tailscale.json &&
     test -f /usr/share/rpcd/acl.d/lw-tailscale.json && test -x /usr/libexec/lw-tailscale-action && test -x /usr/sbin/lw-tailscale'

# --- the tailnet as a stand-in: one state file, and the service stopped so it does not touch it ------------------
must "a stand-in tailscale answers from one state file; the service is stopped" vm_sh '
/etc/init.d/lw-tailscale stop >/dev/null 2>&1
mkdir -p /tmp/lwts && echo Running >/tmp/lwts/backend && : >/tmp/lwts/calls
[ -f /usr/sbin/tailscale.real ] || mv /usr/sbin/tailscale /usr/sbin/tailscale.real
cat >/usr/sbin/tailscale <<"STUB"
#!/bin/sh
S=/tmp/lwts/backend
case $1 in
    status)
        b=$(cat $S 2>/dev/null)
        [ -n "$b" ] || exit 1
        if [ "$b" = Running ]; then
            printf "{\"BackendState\":\"Running\",\"Self\":{\"Online\":true,\"DNSName\":\"lwvm-ts.tail1.ts.net.\",\"TailscaleIPs\":[\"100.64.0.5\"]},\"CurrentTailnet\":{\"Name\":\"owner@example.com\"}}\n"
        else
            printf "{\"BackendState\":\"%s\"}\n" "$b"
        fi
        ;;
    logout)
        echo logout >>/tmp/lwts/calls
        echo NeedsLogin >$S
        ;;
esac
STUB
chmod +x /usr/sbin/tailscale'

# --- three users of LuCI: write (the group's write part), read only, and none of the group ----------------------------
PW=lwvm-luci-pass
HASH=$(openssl passwd -6 -salt lwvmtest "$PW")
must "three rpcd users: write, read only, no group" vm_sh "
for u in lwrw lwro lwno; do
    uci add rpcd login >/dev/null
    uci set rpcd.@login[-1].username=\$u
    uci set rpcd.@login[-1].password='$HASH'
done
uci add_list rpcd.@login[-3].read='*'; uci add_list rpcd.@login[-3].write=lw-tailscale
uci add_list rpcd.@login[-2].read='*'
uci add_list rpcd.@login[-1].read=luci-base
uci commit rpcd && /etc/init.d/rpcd restart"
sleep 2

JAR=$VMWORK/run/$SCENARIO-jar
# login USER: the session id of a real LuCI login (the cookie), in $SID; the cookie jar holds it too
login() {
    rm -f "$JAR.$1"
    curl -sk -c "$JAR.$1" -o /dev/null --max-time 20 --data-urlencode "luci_username=$1" --data-urlencode "luci_password=$PW" "$BASE/cgi-bin/luci"
    awk '$6 ~ /^sysauth/ { print $7 }' "$JAR.$1" | tail -n 1
}
SID_RW=$(login lwrw) SID_RO=$(login lwro) SID_NO=$(login lwno)
check "three sessions of real LuCI logins" bash -c "[ -n '$SID_RW' ] && [ -n '$SID_RO' ] && [ -n '$SID_NO' ]"
# exec_call SID COMMANDLINE: HTTP code in $CODE, body in $BODY (what fs.exec_direct posts to cgi-io)
exec_call() {
    CODE=$(curl -sk --max-time 70 -o "$RUN/body" -w '%{http_code}' --data-urlencode "sessionid=$1" --data-urlencode "command=$2" \
        --data-urlencode stderr=0 "$BASE/cgi-bin/cgi-exec") || CODE=000
    BODY=$(cat "$RUN/body" 2>/dev/null)
}
ACT=/usr/libexec/lw-tailscale-action
logouts() { vm_sh 'grep -c logout /tmp/lwts/calls || true'; }

# --- the menu entry (R109, D401): shown with the group, not without ----------------------------------------------------
# the server keeps a node the session may not open, marked satisfied=false; LuCI's scrubMenu hides it
menu_has() { curl -sk --max-time 20 -b "$JAR.$1" "$BASE/cgi-bin/luci/admin/menu" | jq -e '(.children.admin // .) | .children.status.children.tailscale | .title == "Tailscale" and .satisfied != false' >/dev/null; }
check "the menu of the write session has Status > Tailscale" menu_has lwrw
check "the menu of the read-only session has it too" menu_has lwro
not() { ! "$@"; }
check "the menu of the session without the group has not" not menu_has lwno

# --- a session with the write group, from the LAN side: state, then the sign-out (R115d, R115e) ------------------------
exec_call "$SID_RW" "$ACT state"
check "write session: state is answered" bash -c "[ '$CODE' = 200 ] && [ \"\$(printf '%s' '$BODY' | jq -r .code)\" = added ]"
note "the state of an added router as the page gets it: $(printf '%s' "$BODY" | jq -c 'del(.account)')"
check "the request came over the LAN: the program says so (R115d)" bash -c "[ \"\$(printf '%s' '$BODY' | jq -r .path)\" = lan ]"
check "name and address come from Tailscale's status" bash -c "[ \"\$(printf '%s' '$BODY' | jq -r '.name + \" \" + .ip')\" = 'lwvm-ts 100.64.0.5' ]"
exec_call "$SID_RW" "$ACT signout"
check "write session from the LAN: the sign-out is accepted and done (R115d)" bash -c "[ '$CODE' = 200 ] && [ \"\$(printf '%s' '$BODY' | jq -r .code)\" = signed_out ]"
check "Tailscale was asked to log out once and the router is not added" bash -c "[ \"\$(cat <<<'$(logouts)')\" = 1 ]"
gcheck "the state file says NeedsLogin" '[ "$(cat /tmp/lwts/backend)" = NeedsLogin ]'
gcheck "syslog has the sign-out, with no link and no address" \
    'logread | grep -q "lw-tailscale-action: signed out from the LuCI page (lan)" && ! logread | grep "lw-tailscale-action" | grep -qE "https?://|192\.168\.|100\.64"'
exec_call "$SID_RW" "$ACT state"
check "write session: state is now not_added, nothing else" bash -c "[ \"\$(printf '%s' '$BODY' | jq -c .)\" = '{\"ok\":true,\"code\":\"not_added\"}' ]"
exec_call "$SID_RW" "$ACT signout"
check "a second sign-out: already, no second logout" bash -c "[ \"\$(printf '%s' '$BODY' | jq -r .code)\" = already ] && [ \"\$(cat <<<'$(logouts)')\" = 1 ]"
exec_call "$SID_RW" "$ACT link"
check "a link for a router that is not added: an answer of the program, no crash" bash -c "[ '$CODE' = 200 ] && printf '%s' '$BODY' | jq -e '.ok != null and (.code | type == \"string\")' >/dev/null"
gcheck "the link, if there was one, is in no log" '! logread | grep -q "login.tailscale.com/a/"'
vm_sh 'echo Running >/tmp/lwts/backend; : >/tmp/lwts/calls' >/dev/null

# --- the router refuses what the session may not do (R109c, D401) -------------------------------------------------------
refused() { # SID COMMANDLINE WHAT
    exec_call "$1" "$2"
    check "$3: refused by the router (HTTP 403, no program output)" bash -c "[ '$CODE' = 403 ] && ! printf '%s' '$BODY' | grep -q '\"code\"'"
}
exec_call "$SID_RO" "$ACT state"
check "read-only session: state is answered" bash -c "[ '$CODE' = 200 ] && [ \"\$(printf '%s' '$BODY' | jq -r .code)\" = added ]"
refused "$SID_RO" "$ACT signout" "read-only session: signout"
refused "$SID_RO" "$ACT link" "read-only session: link"
refused "$SID_NO" "$ACT state" "no-group session: state"
refused "$SID_NO" "$ACT signout" "no-group session: signout"
refused "$SID_NO" "$ACT link" "no-group session: link"
refused "none" "$ACT state" "a call with no session: state"
refused "none" "$ACT signout" "a call with no session: signout"
refused "$SID_RW" "$ACT signout now" "an exact command line only: signout with an argument"
refused "$SID_RW" "$ACT" "an exact command line only: the bare program"
check "nothing was signed out by any refused call" bash -c "[ \"\$(cat <<<'$(logouts)')\" = 0 ]"
gcheck "the router is still added" '[ "$(cat /tmp/lwts/backend)" = Running ]'

# --- the way of a request from the real `ip route get` (R115d, Unverified: the VM part) ---------------------------------------
vm_sh '
ip link set tailscale0 up 2>/dev/null
ip route replace 100.64.0.9/32 dev tailscale0
ip -6 route replace fd7a:115c:a1e0::9/128 dev tailscale0 2>/dev/null || echo "NO-V6-TS"
ip -6 route replace fd00:5::/64 dev br-lan 2>/dev/null || echo "NO-V6-LAN"
if ip link add wg0 type dummy 2>/dev/null; then ip link set wg0 up; ip route replace 10.77.0.0/24 dev wg0; ip -6 route replace fd00:77::/64 dev wg0 2>/dev/null; echo WG-OK; else echo NO-WG; fi' >"$RUN/way.out" 2>&1 || true
note "route set-up in the guest: $(tr '\n' ' ' <"$RUN/way.out")"
way() { # REMOTE SERVER WANT [ACTION]: the program's `path` for a request from REMOTE to SERVER, run in the guest with the CGI environment
    local out
    out=$(vm_sh "REMOTE_ADDR='$1' SERVER_ADDR='$2' $ACT state" 2>&1) || true
    printf '%s\n' "$out" | jq -r .path 2>/dev/null | grep -qx "$3" || { echo "got: $out" >&2; return 1; }
}
check "IPv4 LAN client: lan" way 192.168.213.77 "$LAN" lan
check "IPv4 Tailscale client: tailscale" way 100.64.0.9 "$LAN" tailscale
check "IPv4 client with no route but the default: unknown" way 203.0.113.9 "$LAN" unknown
check "no client address: unknown" way '' "$LAN" unknown
check "the router's own address (a tunnel through SSH): unknown, never lan" way "$LAN" "$LAN" unknown
if grep -q 'NO-V6-LAN' "$RUN/way.out"; then note "IPv6 on br-lan is off in this guest: IPv6 LAN client not checked"; else
    check "IPv6 LAN client: lan" way fd00:5::10 '' lan
fi
if grep -q 'NO-V6-TS' "$RUN/way.out"; then note "IPv6 on tailscale0 is off in this guest: IPv6 Tailscale client not checked"; else
    check "IPv6 Tailscale client: tailscale" way fd7a:115c:a1e0::9 '' tailscale
fi
if grep -q 'WG-OK' "$RUN/way.out"; then
    check "IPv4 client over wg0: wg" way 10.77.0.9 "$LAN" wg
    check "IPv6 client over wg0: wg" way fd00:77::9 '' wg
else
    note "no dummy device for wg0 in this guest: the WireGuard way is not checked here"
fi
# the sign-out itself is refused over Tailscale and over a way the router cannot name, whatever the page showed
refused_sh() { # REMOTE SERVER WHY
    local out
    out=$(vm_sh "REMOTE_ADDR='$1' SERVER_ADDR='$2' $ACT signout" 2>&1) || true
    printf '%s\n' "$out" | jq -r .code 2>/dev/null | grep -qx "$3" || { echo "got: $out" >&2; return 1; }
}
check "sign-out from an IPv4 Tailscale address: path_tailscale" refused_sh 100.64.0.9 "$LAN" path_tailscale
check "sign-out from an address with no route: path_unknown" refused_sh 203.0.113.9 "$LAN" path_unknown
check "and from none: path_unknown" refused_sh '' '' path_unknown
check "the router is still added after the refusals" bash -c "[ \"\$(cat <<<'$(logouts)')\" = 0 ]"
gcheck "the refusals are in syslog without an address" \
    'logread | grep -q "lw-tailscale-action: sign-out refused" && ! logread | grep "lw-tailscale-action" | grep -qE "100\.64|203\.0\.113"'

finish

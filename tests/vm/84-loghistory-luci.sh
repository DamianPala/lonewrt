#!/usr/bin/env bash
# The tab Log History (SPEC R116 to R116c, R109c, D396, D401, D403) on the image with the real LuCI, rpcd, cgi-io and uhttpd
# (what the rootfs sandbox cannot show): the files are in the image and the menu has the tab under System Log for a session
# with the group, not for one without; a session with write access downloads the three files through cgi-io: the sizes are
# the ones the router announced, `zcat` of the log history gives the planted lines once and in order, also for about 3 MiB of
# pieces (the Unverified item of R116a), the support bundle holds none of the planted private values, the SMS archive holds
# every file; a read-only session, one with no group and a call with no session are refused by the router itself (HTTP 403,
# no byte of data) for all three downloads, and the work directory is gone after every call. Needs curl and jq on the host
# (SKIP without them). All names, numbers and texts are made up.
# shellcheck disable=SC2016 # guest scripts expand in the guest
# shellcheck source=lib.sh
. "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
SCENARIO=loghistory-luci

if ! command -v curl >/dev/null || ! command -v jq >/dev/null; then
    echo "SKIP $SCENARIO: curl or jq is missing"
    exit 0
fi

vm_init
vm_start --https
must "guest boots" vm_wait_ready
PORT=$(cat "$RUN/https_port")
BASE=https://127.0.0.1:$PORT
up() { curl -sk -o /dev/null -w '%{http_code}' --max-time 5 "$BASE/" | grep -qE '^(200|30[0-9])$'; }
wait_up() { for _ in $(seq 90); do up && return 0; sleep 1; done; return 1; }
must "uhttpd serves LuCI within 90 s" wait_up

# --- the files, in every image (R109) ----------------------------------------------------------------------------------
gcheck "the page, its menu entry, its ACL file and its program are in the image" \
    'test -f /www/luci-static/resources/view/status/loghistory.js && test -f /usr/share/luci/menu.d/lw-loghistory.json &&
     test -f /usr/share/rpcd/acl.d/lw-loghistory.json && test -x /usr/libexec/lw-loghistory-action'
# nothing runs by itself: cron stopped so the guard does not archive or trim the planted files during the scenario
must "cron stopped" vm_sh '/etc/init.d/cron stop'

# --- three users of LuCI: write, read only, and none of the group -------------------------------------------------------
PW=lwvm-luci-pass
HASH=$(openssl passwd -6 -salt lwvmtest "$PW")
must "three rpcd users: write, read only, no group" vm_sh "
for u in lwrw lwro lwno; do
    uci add rpcd login >/dev/null
    uci set rpcd.@login[-1].username=\$u
    uci set rpcd.@login[-1].password='$HASH'
done
uci add_list rpcd.@login[-3].read='*'; uci add_list rpcd.@login[-3].write=lw-loghistory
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
ACT=/usr/libexec/lw-loghistory-action
# exec_call SID COMMANDLINE: HTTP code in $CODE, the body in the file $RUN/body, its size in $SIZE (what fs.exec_direct posts to cgi-io)
exec_call() {
    CODE=$(curl -sk --max-time 100 -o "$RUN/body" -w '%{http_code}' --data-urlencode "sessionid=$1" --data-urlencode "command=$2" \
        --data-urlencode stderr=0 "$BASE/cgi-bin/cgi-exec") || CODE=000
    SIZE=$(wc -c <"$RUN/body" | tr -d ' ')
}
exec_json() { exec_call "$1" "$2"; jq -r "$3" "$RUN/body" 2>/dev/null; }
not() { ! "$@"; }

# --- the tab in the menu (R109, D401, Unverified: R116) ----------------------------------------------------------------------
menu_has() { curl -sk --max-time 20 -b "$JAR.$1" "$BASE/cgi-bin/luci/admin/menu" | jq -e '(.children.admin // .) | .children.status.children.logs.children.history | .title == "Log History" and .satisfied != false' >/dev/null; }
check "the menu of the write session has Status > System Log > Log History" menu_has lwrw
check "the menu of the read-only session has it too" menu_has lwro
check "the menu of the session without the group has not" not menu_has lwno
tabs() { curl -sk --max-time 20 -b "$JAR.$1" "$BASE/cgi-bin/luci/admin/menu" | jq -r '(.children.admin // .) | .children.status.children.logs.children | to_entries | sort_by(.value.order) | map(.value.title) | join("|")'; }
check "the tab is the third, after System Log and Kernel Log" bash -c "[ \"\$($(declare -f tabs); BASE=$BASE JAR=$JAR tabs lwrw)\" = 'System Log|Kernel Log|Log History' ]"
check "the page file is served" bash -c "[ \"\$(curl -sk -o /dev/null -w '%{http_code}' $BASE/luci-static/resources/view/status/loghistory.js)\" = 200 ]"

# --- the planted history: about 3 MiB of pieces, the rotated files, the live log; one line in seven is the image's own ----------
must "about 3 MiB of pieces, .old.arch, .old and the live log planted" vm_sh '
gen() { awk -v a=$1 -v b=$2 "BEGIN { srand(a); for (i = a; i <= b; i++) { printf \"Sat Dec  5 10:00:00 2026 daemon.notice %s: line %d \", (i % 7 == 0 ? \"lw-x\" : \"dnsmasq\"), i; for (k = 0; k < 5; k++) printf \"%08x\", int(rand() * 4294967295); print \"\" } }"; }
L=$(uci -q get system.@system[0].log_file)
mkdir -p /root/log
gen 1 54000 | gzip -c >/root/log/log-000001.gz
gen 54001 108000 | gzip -c >/root/log/log-000002.gz
gen 108001 162000 | gzip -c >/root/log/log-000003.gz
gen 200001 200100 >$L.old.arch
gen 200101 200200 >$L.old
gen 200201 200300 >>$L
t=$(cat /root/log/log-00000[123].gz | wc -c); echo "pieces: $t bytes"
[ "$t" -ge 2800000 ] && [ "$t" -le 3100000 ]' 120
EXPECT=$VMWORK/run/$SCENARIO-expect.txt
{ seq 1 162000; seq 200001 200300; } >"$EXPECT"
lines_of() { zcat "$1" | sed -n 's/.* \(lw-x\|dnsmasq\): line \([0-9][0-9]*\) .*/\2/p'; }

# --- the state, then the log history through cgi-io -------------------------------------------------------------------------------
check "write session: info is answered" bash -c "[ \"$(exec_json "$SID_RW" "$ACT info" '.ok')\" = true ]"
note "info: $(jq -c . "$RUN/body")"
check "info: three pieces, an oldest entry, host and date" jq -e '.logs.pieces == 3 and (.logs.oldest | length) == 16 and (.host | length) > 0 and (.date | test("^[0-9]{8}$")) and .last.kind == ""' "$RUN/body"
START=$SECONDS
exec_call "$SID_RW" "$ACT logs"
note "log history of about 3 MiB: HTTP $CODE, $SIZE bytes, $((SECONDS - START)) s"
cp "$RUN/body" "$RUN/logs.gz"
LOGS_SIZE=$SIZE
check "write session: logs, HTTP 200 and a gzip file" bash -c "[ '$CODE' = 200 ] && [ '$SIZE' -gt 2800000 ] && gzip -t '$RUN/logs.gz'"
check "zcat gives the planted lines once and in order" bash -c "$(declare -f lines_of); lines_of '$RUN/logs.gz' | cmp - '$EXPECT'"
exec_call "$SID_RW" "$ACT info"
check "the size that the router announced is the size that came" bash -c "[ \"\$(jq -r '.last.kind + \" \" + (.last.bytes | tostring) + \" \" + .last.error' '$RUN/body')\" = 'logs $LOGS_SIZE ' ]"
gcheck "no work directory is left in RAM" '[ -z "$(ls /tmp | grep lw-lhwork)" ]'

# --- the support bundle: private values planted in the sources, none in the bundle --------------------------------------------------
must "private values planted: settings, snapshot, records, log lines" vm_sh '
uci set lonewrt.notify=notify; uci set lonewrt.notify.token="123456789:AAHfakeFAKEtoken_NOTrealTOKEN0000"
uci set lonewrt.notify.chat=987654321; uci set lonewrt.notify.sms_admins="+48600100200"; uci commit lonewrt
uci set wireless.lwvmtest=wifi-iface; uci set wireless.lwvmtest.key="fake-wifi-key-0001"; uci commit wireless
{ echo "=== failure start"; echo "AT+CGPADDR=1 -> +CGPADDR: 1,\"10.20.30.40\" +48600100200"; echo "link/ether aa:bb:cc:dd:ee:01"; echo "wifi fake-wifi-key-0001"; } >/root/wwan-recover-snapshot.txt
echo "sms +48600100200" >/tmp/lw-link.boot
logger -t lw-presence "Anna-iPhone arrived aa:bb:cc:dd:ee:01"
logger -t dnsmasq-dhcp "DHCPACK 192.168.1.50 aa:bb:cc:dd:ee:01 Kitchen-TV-Anna"
logger -t lw-notify "forwarded SMS from +48600100200 chat 987654321"
# the image never logs an SMS text under an lw-* tag; a text in a line of another program must stay out
logger -t smsd "+48600100200 SECRETSMSTEXT"
logger -t lw-linkwatch "bundle test line 4912345678"
for i in $(seq 20); do grep -q "bundle test line" "$(uci -q get system.@system[0].log_file)" && exit 0; sleep 1; done; exit 1' 60
# the time of the bundle on the full history of about 3 MiB, in the guest itself and through cgi-io (the host's clock);
# the guest is x86 with KVM, the router's CPU is 15 to 25 times slower for one thread (R116a, Unverified)
gnote 'for k in logs bundle; do s=$(date +%s); /usr/libexec/lw-loghistory-action $k >/dev/null; e=$(date +%s); echo "in the guest: $k of the full history took $((e - s)) s"; done'
START=$SECONDS
exec_call "$SID_RW" "$ACT bundle"
note "support bundle of the full history: HTTP $CODE, $SIZE bytes, $((SECONDS - START)) s through cgi-io"
cp "$RUN/body" "$RUN/bundle.tgz"
rm -rf "$RUN/bundle" && mkdir -p "$RUN/bundle"
check "write session: bundle, HTTP 200, a tar.gz" bash -c "[ '$CODE' = 200 ] && zcat '$RUN/bundle.tgz' | tar -xf - -C '$RUN/bundle'"
B=$(ls -d "$RUN"/bundle/*/ 2>/dev/null | head -n 1)
note "the bundle holds: $(ls "$B" 2>/dev/null | tr '\n' ' ')"
for v in 'AAHfakeFAKEtoken' 'fake-wifi-key-0001' '600100200' '987654321' 'Anna-iPhone' 'Kitchen-TV-Anna' 'aa:bb:cc:dd:ee' 'SECRETSMSTEXT' '4912345678' 'lw-presence' 'dnsmasq'; do
    check "the bundle does not hold: $v" bash -c "! grep -rqF -- '$v' '$RUN/bundle' && ! zcat '$RUN/bundle.tgz' | grep -qF -- '$v'"
done
check "the bundle has the masked numbers and the router's own line" bash -c "grep -q '<number>' '$B/start-cause.txt' && grep -q 'lw-linkwatch: bundle test line <number>' '$B/logs.txt'"
check "no run of 7 digits in any file of the bundle" bash -c "! grep -rE '[0-9]{7}' '$RUN/bundle'"
exec_call "$SID_RW" "$ACT info"
check "the bundle's announced size is the size that came" bash -c "[ \"\$(jq -r '.last.kind + \" \" + (.last.bytes | tostring)' '$RUN/body')\" = 'bundle $(wc -c <"$RUN/bundle.tgz" | tr -d ' ')' ]"

# --- the SMS archive ---------------------------------------------------------------------------------------------------------------------------
must "two dumps planted" vm_sh 'mkdir -p /root/sms-archive; echo "{\"msg\":[\"made up text one\"]}" >/root/sms-archive/20261203-041000.json; echo "{\"msg\":[\"made up text two\"]}" >/root/sms-archive/20261204-041000.json'
exec_call "$SID_RW" "$ACT sms"
cp "$RUN/body" "$RUN/sms.tgz"
check "write session: sms, HTTP 200, both files in a tar.gz" bash -c "[ '$CODE' = 200 ] && [ \"\$(zcat '$RUN/sms.tgz' | tar -tf - | grep -c json)\" = 2 ]"
exec_call "$SID_RW" "$ACT info"
check "info names the newest dump and the archive size" bash -c "[ \"\$(jq -r '.sms.last + \" \" + (.sms.files | tostring) + \" \" + .last.kind + \" \" + (.last.bytes | tostring)' '$RUN/body')\" = '2026-12-04 04:10 2 sms $(wc -c <"$RUN/sms.tgz" | tr -d ' ')' ]"

# --- the router refuses what the session may not do (R109c, D401) ---------------------------------------------------------------------------------
refused() { # SID COMMANDLINE WHAT
    exec_call "$1" "$2"
    check "$3: refused by the router (HTTP 403, no data)" bash -c "[ '$CODE' = 403 ] && ! gzip -t '$RUN/body' 2>/dev/null && [ '$SIZE' -lt 400 ]"
}
exec_call "$SID_RO" "$ACT info"
check "read-only session: info is answered" bash -c "[ '$CODE' = 200 ] && jq -e .ok '$RUN/body' >/dev/null"
for d in logs bundle sms; do
    refused "$SID_RO" "$ACT $d" "read-only session: $d"
    refused "$SID_NO" "$ACT $d" "no-group session: $d"
    refused none "$ACT $d" "a call with no session: $d"
done
refused "$SID_NO" "$ACT info" "no-group session: info"
refused none "$ACT info" "a call with no session: info"
refused "$SID_RW" "$ACT" "an exact command line only: the bare program"
refused "$SID_RW" "$ACT logs now" "an exact command line only: logs with an argument"
refused "$SID_RW" "$ACT status" "an exact command line only: another word"
gcheck "no work directory is left in RAM after the refusals" '[ -z "$(ls /tmp | grep lw-lhwork)" ]'
gcheck "the refusals and the downloads are in syslog without a value of the data" \
    '! logread | grep "lw-loghistory" | grep -qE "[0-9]{7}|Anna|Kitchen|AAH"'

finish

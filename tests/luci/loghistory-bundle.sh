# The support bundle and the SMS archive of the LuCI tab Log History (SPEC R116b, R116c, D396, D403): the bundle is made of the
# listed parts only; made-up secrets, texts, numbers, names, MAC addresses and presence records are planted in the sources, the
# bundle is built and unpacked, and none of them is in any file of it, nor in the decoded archive as a whole; every run of 7 or
# more digits is `<number>`; a source that cannot be read is left out and named; the SMS archive holds every file once.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/luci/loghistory.inc
. /fw/tests/luci/loghistory.inc

# lh_plant: the sources of the bundle, each with something private planted in it
lh_plant() {
    lh_world
    mkdir -p "$D" "$SMSD"
    {
        echo "version=0.10.0"
        echo "profile=generic"
        echo "built=2026-12-05 hash=1234567890abcdef"
        echo "note=$TOKEN"
    } >/etc/lw-build
    {
        echo "start=1796292000 chat=$CHAT"
        echo "ntp=1 restarts=1 len=900"
        echo "peer=$MAC"
        echo "key=$WIFIKEY"
    } >/etc/lw-link.outage
    echo "sms $PHONE" >/tmp/lw-link.boot
    {
        echo "cycles=3"
        echo "restarts=1"
        echo "class=sim"
        echo "uptime=5000 $TOKEN"
    } >/etc/wwan-recover.state
    {
        echo "=== failure start cycle=1 reboots=0 class=hang mode=auto uptime=900 date=2026-12-05_10:00:00"
        echo "--- wwan0 address"
        echo "    link/ether $MAC brd ff:ff:ff:ff:ff:ff"
        echo "--- modem (AT)"
        echo "AT+CPIN? -> +CPIN: READY"
        echo "AT+CGPADDR=1 -> +CGPADDR: 1,\"10.20.30.40\" imsi 260021234567890 number $PHONE"
        echo "AT+CSQ -> +CSQ: 19,99"
        echo "--- last NETDEV WATCHDOG lines in /root/openwrt.log"
        echo "Sat Dec  5 10:00:01 2026 kern.err kernel: [ 1.2] NETDEV WATCHDOG: wwan0 (qmi_wwan): transmit queue 0 timed out $MAC"
        echo "wifi key $WIFIKEY"
    } >/root/wwan-recover-snapshot.txt
    echo "older snapshot $PHONE $CHAT" >/root/wwan-recover-snapshot.txt.old
    {
        echo "2026-12-05 10:00 zsnt=6 rsrp=-100 chat=$CHAT"
        echo "token $TOKEN"
    } >/tmp/lw-signal.log
    lh_log_part 1 1 >"$T/p1"
    gzip -c "$T/p1" >"$D/log-000001.gz"
    lh_log_part 2 7 >"$L.old.arch"
    lh_log_part 3 13 >"$L.old"
    lh_log_part 4 19 >"$L"
    {
        echo '{"msg":[{"index":1,"sender":"'"$PHONE"'","content":"'"$SMSTEXT"'"}]}'
    } >"$SMSD/20261204-041000.json"
    echo "{\"msg\":[\"$SMSTEXT second\"]}" >"$SMSD/20261203-041000.json"
}

# lh_log_part N FROM: the lines of one part of the log, numbered from FROM: lines of the router's own scripts that stay, with numbers that must be
# masked, and lines that the bundle must not hold: other tags, presence, device names, MAC addresses, secrets
lh_log_part() {
    lh_line "$2" wwan-recover
    lh_line $(($2 + 1)) lw-linkwatch
    printf 'Sat Dec  5 10:30:%02d 2026 daemon.info dnsmasq-dhcp[1]: DHCPACK(br-lan) 192.168.1.50 %s %s\n' "$1" "$MAC" "$DEVNAME"
    printf 'Sat Dec  5 10:31:%02d 2026 daemon.notice %s %s\n' "$1" "$PRESENCE" "$MAC"
    printf 'Sat Dec  5 10:32:%02d 2026 daemon.notice lw-presence-action: %s %s\n' "$1" "$DEVNAME" "$MAC"
    printf 'Sat Dec  5 10:33:%02d 2026 daemon.notice lw-notify: forwarded SMS from %s chat %s pdh 4294967295 line %s\n' "$1" "$PHONE" "$CHAT" "$(($2 + 2))"
    printf 'Sat Dec  5 10:34:%02d 2026 daemon.notice lw-notify: Telegram call failed for %s\n' "$1" "$TOKEN"
    printf 'Sat Dec  5 10:35:%02d 2026 daemon.notice lw-notify: wifi key is %s\n' "$1" "$WIFIKEY"
    printf 'Sat Dec  5 10:36:%02d 2026 auth.info hostapd: wlan0: STA %s IEEE 802.11: associated\n' "$1" "$MAC"
    printf 'Sat Dec  5 10:37:%02d 2026 kern.info kernel: [ 9.9] %s %s\n' "$1" "$DEVNAME" "$SMSTEXT"
    printf 'a line that is no log line: %s %s\n' "$DEVNAME" "$TOKEN"
    printf 'Sat Dec  5 10:38:%02d 2026 daemon.notice lw-presence[88]: arrived %s\n' "$1" "$DEVNAME"
    printf 'Sat Dec  5 10:39:%02d 2026 daemon.notice lw-notify[77]: queue 5 messages, 123456 six digits\n' "$1"
}

# bundle: runs `bundle`, unpacks it into $T/b (the directory of the bundle is $B)
bundle() {
    act bundle
    lw_expect_eq "$RC" 0 "bundle: exit"
    lw_expect_eq "$(head -c 2 "$T/out" | hexdump -e '2/1 "%02x"')" 1f8b "the bundle is gzip"
    rm -rf "$T/b"
    mkdir -p "$T/b"
    zcat "$T/out" | tar -xf - -C "$T/b" || lw_fail "the bundle is not a tar archive"
    B=$(ls -d "$T"/b/*/)
    B=${B%/}
}
# never TEXT: no file of the bundle and not the decoded archive as a whole holds TEXT
never() {
    grep -rqF -- "$1" "$T/b" && lw_fail "the bundle holds: $2"
    zcat "$T/out" | grep -qF -- "$1" && lw_fail "the decoded archive holds: $2"
    return 0
}

# --- the bundle: listed parts only, nothing private in any of them ------------------------------------------------------------------
lh_plant
bundle
lw_expect_eq "$(basename "$B")" "My-Router-1-support-$(date +%Y%m%d)" "the directory of the bundle"
lw_expect_eq "$(ls "$B" | tr '\n' ' ')" "CONTENTS.txt failure-state.txt logs.txt lw-build.txt outage.txt signal.log snapshot-old.txt snapshot.txt start-cause.txt " "only the listed parts"
find "$T/b" -type f | while read -r f; do [ -s "$f" ] || lw_fail "an empty file in the bundle: $f"; done
never "$TOKEN" "the token"
never "AAHfakeFAKEtoken" "the secret part of the token"
never "$WIFIKEY" "the Wi-Fi key"
never "$SMSTEXT" "an SMS text"
never "SECRETSMSTEXT" "an SMS text"
never "$PHONE" "a phone number"
never "48600100200" "a phone number without the plus"
never "600100200" "a phone number"
never "$CHAT" "a chat ID"
never "260021234567890" "an IMSI"
never "$DEVNAME" "a device name"
never "Anna-iPhone" "a device name"
never "$MAC" "a MAC address"
never "aa:bb:cc:dd:ee" "a MAC address"
never "lw-presence" "a presence record"
never "dnsmasq" "a line of another tag"
never "hostapd" "a line of another tag"
! grep -q kernel "$B/logs.txt" || lw_fail "a kernel line is in the log of the bundle"
never "no log line" "a line that is no log line"
never "4294967295" "a run of digits"
never "1234567890abcdef" "a run of digits of the build hash"
# what is there: the router's own lines, with every run of 7 or more digits as <number>
grep -q 'wwan-recover: line 1$' "$B/logs.txt" || lw_fail "the line of wwan-recover is gone"
grep -q 'lw-linkwatch: line 2$' "$B/logs.txt" || lw_fail "the line of lw-linkwatch is gone"
lw_expect_eq "$(grep -c 'lw-notify' "$B/logs.txt")" 8 "of the lines of lw-notify two a part stay: the ones that are no secret"
lw_expect_eq "$(wc -l <"$B/logs.txt" | tr -d ' ')" 16 "four lines a part: nothing else of the log"
lw_expect_eq "$(lh_numbers <"$B/logs.txt" | tr '\n' ' ')" "1 2 3 7 8 9 13 14 15 19 20 21 " "the pieces, the rotated files and the live log, in order"
grep -q 'forwarded SMS from <number> chat <number> pdh <number> line 3$' "$B/logs.txt" || lw_fail "the numbers of a log line are not masked as <number>"
grep -q 'queue 5 messages, 123456 six digits' "$B/logs.txt" || lw_fail "six digits are masked: only runs of 7 or more are"
grep -q '^start=<number> chat=<number>$' "$B/outage.txt" || lw_fail "the outage record: $(cat "$B/outage.txt")"
grep -q 'peer=<mac>' "$B/outage.txt" || lw_fail "a MAC address is not masked"
lw_expect_eq "$(grep -c 'key=\|ntp=1' "$B/outage.txt")" 1 "the line with the Wi-Fi key is dropped"
lw_expect_eq "$(cat "$B/start-cause.txt")" "sms <number>" "the SMS restart cause names no number"
grep -q 'imsi <number> number <number>' "$B/snapshot.txt" || lw_fail "the modem answers of the snapshot are not masked"
grep -q 'AT+CPIN? -> +CPIN: READY' "$B/snapshot.txt" || lw_fail "the snapshot lost a line that has no secret"
grep -q 'link/ether <mac> brd <mac>' "$B/snapshot.txt" || lw_fail "the MAC addresses of the snapshot are not masked"
grep -q 'NETDEV WATCHDOG: wwan0 (qmi_wwan): transmit queue 0 timed out <mac>' "$B/snapshot.txt" || lw_fail "the watchdog line of the snapshot"
lw_expect_eq "$(grep -c 'wifi key' "$B/snapshot.txt")" 0 "the line with the Wi-Fi key is dropped from the snapshot"
grep -q 'older snapshot <number> <number>' "$B/snapshot-old.txt" || lw_fail "the older snapshot is not masked"
grep -q 'hash=<number>abcdef' "$B/lw-build.txt" || lw_fail "the build hash: $(cat "$B/lw-build.txt")"
lw_expect_eq "$(grep -c '^note=' "$B/lw-build.txt")" 0 "the token line is dropped"
grep -q 'cycles=3' "$B/failure-state.txt" || lw_fail "the failure state"
lw_expect_eq "$(grep -c 'uptime=5000' "$B/failure-state.txt")" 0 "the line with the token is dropped from the state"
grep -q 'zsnt=6 rsrp=-100 chat=<number>' "$B/signal.log" || lw_fail "the signal log"
lw_expect_eq "$(grep -c '^token' "$B/signal.log")" 0 "the token line is dropped from the signal log"
# the contents list names every part and says what it is; it has no digits run itself
for part in lw-build outage start-cause failure-state snapshot snapshot-old signal logs; do
    grep -q "^$part\." "$B/CONTENTS.txt" || lw_fail "CONTENTS.txt does not name $part"
done
! grep -q 'left out' "$B/CONTENTS.txt" || lw_fail "a part is left out that is there: $(cat "$B/CONTENTS.txt")"
! grep -qE '[0-9]{7}' "$B/CONTENTS.txt" || lw_fail "digits of 7 or more in CONTENTS.txt"
# no file of the bundle holds a run of 7 digits
lw_expect_eq "$(grep -rE '[0-9]{7}' "$T/b" | wc -l | tr -d ' ')" 0 "a run of 7 or more digits is in the bundle"
# the announcement, and nothing left in RAM
sent=$(wc -c <"$T/out" | tr -d ' ')
info
lw_expect_eq "$(jv '@.last.kind')" bundle "the announcement names the bundle"
lw_expect_eq "$(jv '@.last.bytes')" "$sent" "the announced size is the size that was sent"
lw_expect_eq "$(lh_work)" "" "nothing of the request is left in RAM"
# the SMS archive is no part of the bundle
lw_expect_eq "$(grep -rl 'SECRETSMS' "$T/b" | wc -l | tr -d ' ')" 0 "no SMS text in the bundle"

# --- a damaged piece: left out of the logs and named in the contents --------------------------------------------------------------------
lh_plant
printf 'not gzip at all' >"$D/log-000002.gz"
cp "$D/log-000002.gz" "$T/junk"
bundle
grep -q '^logs.txt: 1 damaged pieces of the history left out' "$B/CONTENTS.txt" || lw_fail "the damaged piece is not named: $(cat "$B/CONTENTS.txt")"
lw_expect_eq "$(lh_numbers <"$B/logs.txt" | tr '\n' ' ')" "1 2 3 7 8 9 13 14 15 19 20 21 " "the lines of the readable pieces"

# --- a source that cannot be read is left out and named; the others stay -----------------------------------------------------------------
lh_plant
rm -f /root/wwan-recover-snapshot.txt.old /tmp/lw-signal.log
rm -f /etc/wwan-recover.state
mkdir /etc/wwan-recover.state
bundle
lw_expect_eq "$(ls "$B" | tr '\n' ' ')" "CONTENTS.txt logs.txt lw-build.txt outage.txt snapshot.txt start-cause.txt " "the parts that could be read"
for part in failure-state.txt snapshot-old.txt signal.log; do
    grep -q "^$part: left out" "$B/CONTENTS.txt" || lw_fail "$part is not named as left out: $(cat "$B/CONTENTS.txt")"
done
never "$TOKEN" "the token"

# --- no history at all: the logs are left out, the rest is there --------------------------------------------------------------------------
lh_plant
rm -rf "$D" "$L" "$L.old" "$L.old.arch"
bundle
grep -q '^logs.txt: left out' "$B/CONTENTS.txt" || lw_fail "the missing log history is not named: $(cat "$B/CONTENTS.txt")"
[ ! -e "$B/logs.txt" ] || lw_fail "logs.txt of a history that is not there"
# nothing at all: the list of contents alone
rm -f /etc/lw-build /etc/lw-link.outage /tmp/lw-link.boot /etc/wwan-recover.state /root/wwan-recover-snapshot.txt /root/wwan-recover-snapshot.txt.old /tmp/lw-signal.log
bundle
lw_expect_eq "$(ls "$B" | tr '\n' ' ')" "CONTENTS.txt " "a router with no record: the list alone, still a bundle"

# --- the memory check, and the log lines of the bundle: only the tags of the image ------------------------------------------------------------
lh_plant
printf 'MemAvailable: 3000 kB\n' >"$T/meminfo"
LW_LOGHISTORY_MEMINFO=$T/meminfo act bundle
lw_expect_eq "$RC" 1 "the bundle with too little memory: refused"
lw_expect_eq "$(wc -c <"$T/out" | tr -d ' ')" 0 "nothing on stdout"
info
lw_expect_eq "$(jv '@.last.error')" ram "the code is ram"
lh_plant
rm -rf "$D" "$L.old" "$L.old.arch"
for tag in dnsmasq lw-presence lw-presence-action wwan-recover2 lwx lw netifd; do
    lh_line 1 "$tag"
done >"$L"
bundle
lw_expect_eq "$(wc -l <"$B/logs.txt" | tr -d ' ')" 0 "tags that are not wwan-recover or lw-... are not in the bundle"
lh_line 1 'lw-x[12]' >"$L"
lh_line 2 lw-presence >>"$L"
bundle
lw_expect_eq "$(lh_numbers <"$B/logs.txt" | tr '\n' ' ')" "1 " "a tag with a process number is the tag; lw-presence is not"

# --- the lines of the bundle: the same as a plain filter of the whole decoded history (the build streams each source) ---------------------
# a history of every kind of line: the tags of the image and others, with a process number and without, a tag that holds
# `lw-` only in its text, a line without the form of the log, a tag that only starts like lw-presence; the sources are two
# pieces, the rotated files and the live log. The expected lines come from one grep over the concatenated text
lh_mix() { # FROM TO
    awk -v a="$1" -v b="$2" 'BEGIN {
        split("dnsmasq lw-linkwatch lw-presence wwan-recover lw-x[12] kernel lw-presence-action netifd lw-notify wwan-recover2 lw", tg, " ")
        for (i = a; i <= b; i++) {
            if (i % 13 == 0) { printf "not a log line, lw- and wwan-recover in it, line %d\n", i; continue }
            if (i % 17 == 0) { printf "Sat Dec  5 10:00:%02d 2026 daemon.notice kernel: lw-linkwatch: nested line %d\n", i % 60, i; continue }
            if (i % 19 == 0) { printf "Sat Dec  5 10:00:%02d 2026 daemon.notice lw-nocolon line %d\n", i % 60, i; continue }
            if (i % 23 == 0) { printf "sat Dec  5 10:00:%02d 2026 daemon.notice lw-linkwatch: no log form, line %d\n", i % 60, i; continue }
            printf "Sat Dec  5 10:%02d:%02d 2026 daemon.notice %s: line %d\n", i / 60 % 60, i % 60, tg[1 + i % 11], i
        }
    }'
}
lh_plant
rm -f "$D"/log-*.gz
lh_mix 1 400 | gzip -c >"$D/log-000001.gz"
lh_mix 401 800 | gzip -c >"$D/log-000002.gz"
lh_mix 801 1000 >"$L.old.arch"
lh_mix 1001 1100 >"$L.old"
lh_mix 1101 1200 >"$L"
bundle
{ zcat "$D"/log-000001.gz "$D"/log-000002.gz; cat "$L.old.arch" "$L.old" "$L"; } |
    grep -E '^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} [0-9]{4} [^ ]+ (wwan-recover|lw-[^:[]*)[:[]' |
    grep -vE '^[A-Z][a-z]{2} [A-Z][a-z]{2} [ 0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2} [0-9]{4} [^ ]+ lw-presence' >"$T/expect-logs"
[ "$(wc -l <"$T/expect-logs")" -gt 300 ] || lw_fail "the reference holds too few lines to prove anything"
cmp "$T/expect-logs" "$B/logs.txt" || lw_fail "logs.txt is not the plain filter of the whole history"
# the memory the bundle needs: the copies, and logs.txt as large as the decoded history at the most (13 times the pieces)
lh_plant
rm -f "$D"/log-*.gz
awk 'BEGIN { srand(5); for (i = 0; i < 60000; i++) printf "Sat Dec  5 10:00:00 2026 daemon.notice lw-x: %08x%08x%08x\n", int(rand() * 4294967295), int(rand() * 4294967295), i }' | gzip -c >"$D/log-000001.gz"
pbytes=$(wc -c <"$D/log-000001.gz" | tr -d ' ')
[ "$pbytes" -gt 400000 ] || lw_fail "the test piece is too small: $pbytes"
lh_mem() { printf 'MemAvailable: %s kB\n' "$1" >"$T/meminfo"; LW_LOGHISTORY_MEMINFO=$T/meminfo act bundle; }
# 7 times the pieces and the reserve would pass with this much; 13 times does not
lh_mem $((8192 + pbytes * 7 / 1024 + 300))
lw_expect_eq "$RC" 1 "free memory for 7 times the pieces is not enough for the bundle"
lh_mem $((8192 + pbytes * 13 / 1024 + 300))
lw_expect_eq "$RC" 0 "free memory for 13 times the pieces is enough"

# --- the SMS archive: every file of the folder, once, and nothing else ------------------------------------------------------------------------
lh_plant
echo "plain file" >"$SMSD/odd name.txt"
mkdir "$SMSD/subdir"
sent=
act sms
lw_expect_eq "$RC" 0 "sms: exit"
lw_expect_eq "$(head -c 2 "$T/out" | hexdump -e '2/1 "%02x"')" 1f8b "the archive is gzip"
sent=$(wc -c <"$T/out" | tr -d ' ')
rm -rf "$T/s"
mkdir -p "$T/s"
zcat "$T/out" | tar -xf - -C "$T/s"
lw_expect_eq "$(ls "$T/s")" sms-archive "the folder of the archive"
lw_expect_eq "$(ls "$T/s/sms-archive" | tr '\n' ',')" "20261203-041000.json,20261204-041000.json,odd name.txt," "every file once"
for f in 20261203-041000.json 20261204-041000.json "odd name.txt"; do
    cmp -s "$SMSD/$f" "$T/s/sms-archive/$f" || lw_fail "$f is not the file of the router"
done
info
lw_expect_eq "$(jv '@.last.kind')" sms "the announcement names the archive"
lw_expect_eq "$(jv '@.last.bytes')" "$sent" "the announced size is the size that was sent"
lw_expect_eq "$(lh_work)" "" "nothing of the request is left in RAM"
# no archive: refused with its code
rm -rf "$SMSD"
act sms
lw_expect_eq "$RC" 1 "no archive: refused"
lw_expect_eq "$(wc -c <"$T/out" | tr -d ' ')" 0 "nothing on stdout"
info
lw_expect_eq "$(jv '@.last.error')" empty "the code is empty"
mkdir -p "$SMSD"
act sms
lw_expect_eq "$RC" 1 "an empty folder: refused"
printf 'MemAvailable: 3000 kB\n' >"$T/meminfo"
echo '{}' >"$SMSD/20261204-041000.json"
LW_LOGHISTORY_MEMINFO=$T/meminfo act sms
lw_expect_eq "$RC" 1 "the archive with too little memory: refused"
echo ok

# R118f, R122a, R120, D428, D430, D431: `edit` changes the password of a saved network in its place, and the outcome of a
# try belongs to the list entry, not to the name. A removed and re-added network starts at `Not tried yet`; a try that
# took the old password publishes under the old token, so its outcome never shows beside the new password, even when it
# is published after the edit; `In use` and `Trying now` show whatever the token; a list file without tokens still reads.
. /fw/tests/lib.sh
lw_setup

action=/usr/libexec/lw-wifi-backup-action
engine=/usr/share/lw/wifi-backup.uc
db=/etc/lw-wifi-backup/networks.json
run=/var/run/lw-wifi-backup
mkdir -p "$run/uci"
cat >/etc/config/wireless <<'UCI'
config wifi-device 'radio0'
    option band '2g'
    option htmode 'HT40+'
    option channel '11'
UCI

hexof() { printf '%s' "$1" | hexdump -ve '1/1 "%02x"'; }
call() { printf '%s\n' "$2" | "$action" "$1"; }
reply() { call "$1" "$2" | jsonfilter -e "@.$3"; }
add() { # NAME SECURITY PASSWORD
    printf '{"ssid_hex":"%s","security":"%s","password_hex":"%s"}\n' "$(hexof "$1")" "$2" "$(hexof "${3:-}")" |
        "$action" add | jsonfilter -e '@.ok'
}
edit() { # NAME PASSWORD: the answer's error word, or ok
    printf '{"ssid_hex":"%s","password_hex":"%s"}\n' "$(hexof "$1")" "$(hexof "$2")" | "$action" edit >"$T/edit-reply"
    if [ "$(jsonfilter -i "$T/edit-reply" -e '@.ok')" = true ]; then echo ok; else jsonfilter -i "$T/edit-reply" -e '@.error'; fi
}
outcome() { # NAME: what the page's read shows
    call read '{}' | jsonfilter -e "@.networks[@.ssid_hex='$(hexof "$1")'].outcome"
}
names() { call read '{}' | jsonfilter -e '@.networks[*].name' | tr '\n' ','; }
publish() { /usr/bin/ucode "$engine" publish "$(hexof "$1")" "$2" ${3:+"$3"}; }
# the worker's way to a password: station-on reads the entry once and says the token of what it read
take() {
    rm -f "$run/uci/wireless"
    /usr/bin/ucode "$engine" station-on "$(hexof "$1")"
    /usr/bin/ucode "$engine" station-off "$(hexof "$1")"
}
file_token() { jsonfilter -i "$db" -e "@[@.ssid_hex='$(hexof "$1")'].token"; }
metadata() {
    ucode -e 'import { stat } from "fs"; const s = stat(ARGV[0]);
        printf("%d:%d:%o:%d", s.uid, s.gid, s.mode, s.inode);' "$1"
}

# --- remove, then add the same name: the old password's outcome is gone (R122a, D430) ----------------------------------------
lw_expect_eq "$(add Office psk 'old-password-1')" true
T1=$(take Office)
[ -n "$T1" ] || lw_fail "station-on said no token"
lw_expect_eq "$T1" "$(file_token Office)" "station-on says the token of the entry it read"
publish Office 'Could not connect' "$T1"
lw_expect_eq "$(outcome Office)" 'Could not connect' "an outcome of the entry's own try shows"
lw_expect_eq "$(reply remove "{\"ssid_hex\":\"$(hexof Office)\"}" ok)" true
lw_expect_eq "$(add Office psk 'new-password-2')" true
lw_expect_eq "$(outcome Office)" 'Not tried yet' "a network removed and added again starts at Not tried yet"
publish Office 'Wrong password'
lw_expect_eq "$(outcome Office)" 'Wrong password' "an outcome published with no token is the current entry's"
lw_expect_eq "$(jsonfilter -i "$run/outcomes.json" -e '@.trying')" false "publish keeps the record's other fields"

# --- edit: place, security, mode, the old password gone from the file ---------------------------------------------------------
rm -f "$run/outcomes.json" "$db"
add Alpha psk 'alpha-secret-1' >/dev/null
add Bravo sae 'bravo-secret-2' >/dev/null
add Charlie psk-sae 'charlie-secret-3' >/dev/null
add Delta open >/dev/null
TA=$(file_token Alpha); TB=$(file_token Bravo); TC=$(file_token Charlie)
[ -n "$TA" ] && [ "$TA" != "$TB" ] && [ "$TB" != "$TC" ] || lw_fail "add gave no distinct tokens: $TA $TB $TC"
lw_expect_eq "$(printf '%s' "$TA" | tr -d '0-9a-f' | wc -c | tr -d ' ')" 0 "a token is hex"
lw_expect_eq "$(printf '%s' "$TA" | wc -c | tr -d ' ')" 16 "a token is 8 bytes"
[ -n "$(file_token Delta)" ] || lw_fail "an open network has no token"
publish Bravo 'Wrong password' "$TB"
inode=$(metadata "$db" | cut -d: -f4)
lw_expect_eq "$(edit Bravo 'bravo-secret-NEW')" ok
lw_expect_eq "$(names)" 'Alpha,Bravo,Charlie,Delta,' "edit keeps the place in the order"
lw_expect_eq "$(jsonfilter -i "$db" -e '@[1].security')" sae "edit keeps the security type"
lw_expect_eq "$(jsonfilter -i "$db" -e '@[1].password')" 'bravo-secret-NEW'
lw_expect_eq "$(metadata "$db" | cut -d: -f1-3)" 0:0:600 "the list is root's, mode 0600"
lw_expect_eq "$(metadata "${db%/*}" | cut -d: -f1-3)" 0:0:700 "its directory is 0700"
[ "$(metadata "$db" | cut -d: -f4)" != "$inode" ] || lw_fail "edit overwrote the list in place instead of renaming"
lw_expect_no_grep "$db" 'bravo-secret-2'
[ ! -e "$db.new" ] || lw_fail "edit left its staged file"
[ "$(file_token Bravo)" != "$TB" ] || lw_fail "edit kept the old token"
lw_expect_eq "$(file_token Alpha)|$(file_token Charlie)" "$TA|$TC" "the other entries keep their tokens"
lw_expect_eq "$(outcome Bravo)" 'Not tried yet' "after an edit the outcome is Not tried yet (R118f)"
lw_expect_eq "$(outcome Alpha)" 'Not tried yet' "an entry nobody tried"
lw_expect_eq "$(call read '{}' | jsonfilter -e '@.networks[1].password')" saved
call read '{}' >"$T/read"
lw_expect_no_grep "$T/read" 'bravo-secret'
lw_expect_no_grep "$T/read" "$TB"
lw_expect_no_grep "$T/read" '"token"'
lw_expect_no_grep "$T/edit-reply" 'bravo-secret'

# --- a try that took the old password publishes under the old token (R122a, D430) -------------------------------------------
OLD=$(take Charlie)
lw_expect_eq "$OLD" "$TC"
lw_expect_eq "$(edit Charlie 'charlie-secret-NEW')" ok
publish Charlie 'Could not connect' "$OLD"
lw_expect_eq "$(outcome Charlie)" 'Not tried yet' "a test outcome published with the old token after an edit is not shown"
NEW=$(take Charlie)
[ "$NEW" != "$OLD" ] || lw_fail "the try after the edit took the old token"
publish Charlie 'Test passed' "$NEW"
lw_expect_eq "$(outcome Charlie)" 'Test passed' "the outcome of a try with the new password shows"
# the other order: the try reads after the edit, so it reads the new password with the new token
lw_expect_eq "$(edit Charlie 'charlie-secret-NEWER')" ok
AFTER=$(take Charlie)
lw_expect_eq "$AFTER" "$(file_token Charlie)" "a try after the edit has the new token"
lw_expect_eq "$(outcome Charlie)" 'Not tried yet' "and the edit took the earlier outcome away"
# In use and Trying now show whatever the token: a try that took the old token can still become the network in use
publish Alpha 'Trying now'
lw_expect_eq "$(outcome Alpha)" 'Trying now'
OLD=$(take Alpha)
lw_expect_eq "$(publish Alpha 'Trying now' "$OLD"; outcome Alpha)" 'Trying now' "Trying now shows"
/usr/bin/ucode "$engine" publish "$(hexof Alpha)" 'Worked last time' "$OLD"
lw_expect_eq "$(edit Alpha 'alpha-secret-NEW')" ok "an edit while nothing is in use or tried"
publish Alpha 'In use' "$OLD"
lw_expect_eq "$(outcome Alpha)" 'In use' "a try with the old token that became the network in use shows In use"
lw_expect_eq "$(edit Alpha 'alpha-secret-NEWER')" in-use "and its Edit is refused from then on"
publish Alpha 'Worked last time' "$OLD"
lw_expect_eq "$(outcome Alpha)" 'Not tried yet' "after the leave the old password's outcome does not show"
lw_expect_eq "$(call read '{}' | jsonfilter -e '@.networks[0].outcome')" 'Not tried yet'

# --- the refusals; each leaves the list as it was (R118f) --------------------------------------------------------------------
cp "$db" "$T/list-before"
refused() { # WORD NAME PASSWORD WHY
    lw_expect_eq "$(edit "$2" "$3")" "$1" "$4"
    cmp "$db" "$T/list-before" || lw_fail "$4: the list changed"
}
refused not-found Nobody 'long-enough-1' "a network that is not in the list"
refused open-network Delta 'long-enough-1' "an open network has no password to change (D431)"
refused password-length Bravo 'short' "a password under 8 characters"
refused password-length Bravo '' "an empty password"
refused password-length Bravo "$(printf 'x%.0s' $(seq 64))" "a password over 63 characters"
refused password-characters Bravo 'hasło-zażółć-9' "a password with letters outside ASCII"
printf '{"ssid_hex":"%s","password_hex":"zz"}\n' "$(hexof Bravo)" | "$action" edit >"$T/edit-reply"
lw_expect_eq "$(jsonfilter -i "$T/edit-reply" -e '@.error')" password-characters "a password that is not hex"
printf '{"ssid_hex":"%s","password":"plain-text-1"}\n' "$(hexof Bravo)" | "$action" edit >"$T/edit-reply"
lw_expect_eq "$(jsonfilter -i "$T/edit-reply" -e '@.error')" invalid-request "a plain password in the request"
printf '{"ssid_hex":"4e6574002d32","password_hex":"%s"}\n' "$(hexof long-enough-1)" | "$action" edit >"$T/edit-reply"
lw_expect_eq "$(jsonfilter -i "$T/edit-reply" -e '@.error')" invalid-name "an invalid name"
printf '{"password_hex":"%s"}\n' "$(hexof long-enough-1)" | "$action" edit >"$T/edit-reply"
lw_expect_eq "$(jsonfilter -i "$T/edit-reply" -e '@.error')" empty-name "no name"
cmp "$db" "$T/list-before" || lw_fail "a refused request changed the list"
# in use, being tried, and a test that waits for its scan: the old password stays
TB=$(take Bravo)
publish Bravo 'In use' "$TB"
refused in-use Bravo 'long-enough-1' "the network in use"
lw_expect_eq "$(outcome Bravo)" 'In use'
publish Bravo 'Worked last time' "$TB"
publish Bravo 'Trying now'
refused in-use Bravo 'long-enough-1' "the network being tried"
publish Bravo 'Wrong password' "$TB"
printf '{"state":"running","ssid_hex":"%s","at":1}\n' "$(hexof Bravo)" >"$run/test.json"
refused in-use Bravo 'long-enough-1' "a test of the network, before its Trying now"
printf '{"state":"running","ssid_hex":"%s","at":1}\n' "$(hexof Charlie)" >"$run/test.json"
lw_expect_eq "$(edit Bravo 'bravo-secret-AGAIN')" ok "a test of another network does not stop the edit"
printf '{"state":"done","result":"failed","ssid_hex":"%s","at":2}\n' "$(hexof Bravo)" >"$run/test.json"
lw_expect_eq "$(edit Bravo 'bravo-secret-AGAIN2')" ok "a finished test does not stop it"
rm -f "$run/test.json"
cp "$db" "$T/list-before"
printf 'ssid=%s\nmanual=1\n' "$(hexof Bravo)" >/tmp/lw-link.backup
refused in-use Bravo 'long-enough-1' "the network of the router's own record of use"
rm -f /tmp/lw-link.backup
cp "$db" "$T/list-before"
# a list that cannot be read is refused, not rebuilt
printf bad >"$db"
lw_expect_eq "$(edit Bravo 'long-enough-1')" list-unreadable "an unreadable list"
lw_expect_eq "$(cat "$db")" bad "left as it was"

# --- a list file written before tokens existed still reads, and edit gives its entry a token ------------------------------
rm -f "$db" "$run/outcomes.json"
cat >"$db" <<JSON
[
	{ "ssid_hex": "$(hexof Legacy)", "security": "psk", "password": "legacy-secret-1" },
	{ "ssid_hex": "$(hexof Plain)", "security": "open", "password": "" }
]
JSON
chmod 600 "$db"
lw_expect_eq "$(call read '{}' | jsonfilter -e '@.readable')" true "a list without tokens is readable"
lw_expect_eq "$(names)" 'Legacy,Plain,'
lw_expect_eq "$(outcome Legacy)" 'Not tried yet'
LT=$(take Legacy)
[ -n "$LT" ] || lw_fail "station-on said no token for an entry without one"
publish Legacy 'Wrong password' "$LT"
lw_expect_eq "$(outcome Legacy)" 'Wrong password' "an entry without a token shows the outcome of its own try"
publish Plain 'Not in range'
lw_expect_eq "$(outcome Plain)" 'Not in range' "and one published without a token"
lw_expect_eq "$(edit Legacy 'legacy-secret-NEW')" ok "edit of an entry without a token"
[ -n "$(file_token Legacy)" ] || lw_fail "edit gave the old entry no token"
lw_expect_eq "$(outcome Legacy)" 'Not tried yet' "the old password's outcome is gone"
lw_expect_eq "$(add Added psk 'added-secret-1')" true "add to a list without tokens"
lw_expect_eq "$(names)" 'Legacy,Plain,Added,'

# --- an outcome published for a name that is not in the list shows beside no entry, also not a later one ----------------------
publish Ghost 'Wrong password'
lw_expect_eq "$(add Ghost psk 'ghost-secret-1')" true
lw_expect_eq "$(outcome Ghost)" 'Not tried yet' "an outcome of a name that was not saved is not the new entry's"

# --- names that left the list leave the record, which the engine reads only up to 4096 bytes ---------------------------------
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30; do
    publish "Gone-network-with-a-long-name-$i" 'Could not connect'
done
publish Plain 'Not in range'
! grep -qF 'Gone-network' "$run/outcomes.json" && ! grep -qF "$(hexof Gone-network)" "$run/outcomes.json" ||
    lw_fail "outcomes of names not in the list stay in the record"
lw_expect_eq "$(outcome Plain)" 'Not in range' "a saved network's outcome stays"

# --- nothing in the replies, the logs or the run directory holds a password ---------------------------------------------------
for p in legacy-secret bravo-secret alpha-secret; do
    lw_expect_no_grep "$T/syslog" "$p"
    ! grep -rqF -- "$p" "$run" || lw_fail "a password is in the run directory: $p"
done
echo ok

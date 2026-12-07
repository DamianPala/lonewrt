# smallfs: 4
# R118a, R118e, R120: encode readable fixtures with the same hex fields used by rpcd.
. /fw/tests/lib.sh
lw_setup
action=/usr/libexec/lw-wifi-backup-action
db=/etc/lw-wifi-backup/networks.json
run=/var/run/lw-wifi-backup

encode_fixture() {
    ucode -e '
        import { stdin } from "fs";
        const request = json(stdin.read("all"));
        if ("name" in request) {
            request.ssid_hex = hexenc(request.name);
            delete request.name;
        }
        if ("password" in request) {
            request.password_hex = type(request.password) == "string"
                ? hexenc(request.password) : request.password;
            delete request.password;
        }
        print(sprintf("%J\n", request));
    '
}
call() {
    if [ "$1" = add ]; then
        printf '%s\n' "$2" | encode_fixture | "$action" "$1"
    else
        printf '%s\n' "$2" | "$action" "$1"
    fi
}
result() { call "$1" "$2" | jsonfilter -e "@.$3"; }
add() { result add "$1" "${2:-error}"; }

lw_expect_eq "$(result read '{}' readable)" true
lw_expect_eq "$(add '{"name":"","security":"wep","password":"ć"}')" empty-name
lw_expect_eq "$(add '{"name":"123456789012345678901234567890123","security":"wep"}')" long-name
lw_expect_eq "$(add '{"ssid_hex":"4142gg","security":"open"}')" invalid-name
lw_expect_eq "$(add '{"ssid_hex":"414","security":"open"}')" invalid-name
lw_expect_eq "$(add '{"ssid_hex":"4142\u0000f","security":"open"}')" invalid-name
lw_expect_eq "$(add '{"name":"Net","security":"open","password":false}')" password-length
lw_expect_eq "$(add '{"name":"Net","security":"wep","password":"ć"}')" password-length
lw_expect_eq "$(add '{"name":"Net","security":"wep","password":"abcdefghć"}')" password-characters
lw_expect_eq "$(add '{"name":"Net","security":"psk","password":"abcdefgh\u0000Z"}')" password-characters
lw_expect_eq "$(add '{"name":"Net","security":"enterprise","password":"abcdefgh"}')" enterprise
for security in wep tkip; do
    lw_expect_eq "$(add "{\"name\":\"Net\",\"security\":\"$security\",\"password\":\"abcdefgh\"}")" legacy-security
done
lw_expect_eq "$(add '{"name":"Net","security":"psk","password":"Fake Key !\"\\"}' ok)" true
lw_expect_eq "$(add '{"name":"Net","security":"wep","password":"ć"}')" duplicate-name
lw_expect_eq "$(add '{"name":"  cafés \"a\" \\ ","security":"open"}' ok)" true
lw_expect_eq "$(add '{"name":"12345678901234567890123456789012","security":"open"}' ok)" true
lw_expect_eq "$(add '{"ssid_hex":"ff01","security":"open"}' ok)" true
metadata() {
    ucode -e 'import { stat } from "fs"; const s = stat(ARGV[0]);
        printf("%d:%d:%o:%d", s.uid, s.gid, s.mode, s.inode);' "$1"
}
lw_expect_eq "$(metadata "${db%/*}" | cut -d: -f1-3)" 0:0:700
lw_expect_eq "$(metadata "$db" | cut -d: -f1-3)" 0:0:600
lw_expect_eq "$(jsonfilter -i "$db" -e '@[3].ssid_hex')" ff01
call read '{}' >"$T/reply" 2>&1
lw_expect_no_grep "$T/reply" 'Fake Key'
lw_expect_no_grep "$T/syslog" 'Fake Key'
lw_expect_eq "$(jsonfilter -i "$T/reply" -e '@.networks[1].name')" '  cafés "a" \ '
lw_expect_eq "$(jsonfilter -i "$T/reply" -e '@.networks[0].password')" saved
lw_expect_eq "$(jsonfilter -i "$T/reply" -e '@.networks[1].outcome')" 'Not tried yet'

inode=$(metadata "$db" | cut -d: -f4)
lw_expect_eq "$(result move '{"ssid_hex":"4e6574","direction":"up"}' ok)" true
lw_expect_eq "$(result move '{"ssid_hex":"ff01","direction":"down"}' ok)" true
lw_expect_eq "$(metadata "$db" | cut -d: -f4)" "$inode"
lw_expect_eq "$(result move '{"ssid_hex":"4e6574","direction":"down"}' ok)" true
lw_expect_eq "$(jsonfilter -i "$db" -e '@[1].ssid_hex')" 4e6574
[ "$(metadata "$db" | cut -d: -f4)" != "$inode" ] || lw_fail 'list was overwritten in place'
lw_expect_eq "$(result move '{"ssid_hex":"4e6574","direction":"up"}' ok)" true
lw_expect_eq "$(jsonfilter -i "$db" -e '@[0].ssid_hex')" 4e6574
lw_expect_eq "$(add '{"name":"Fifth","security":"open"}' ok)" true
lw_expect_eq "$(add '{"name":"","security":"wep"}')" list-full

# A filesystem error while staging a replacement keeps the committed record.
cp "$db" "$T/old"
mkdir "$db.new"
lw_expect_eq "$(result remove '{"ssid_hex":"4e6574"}' error)" write-failed
cmp "$db" "$T/old"
rmdir "$db.new"

mkdir -p "$run"
printf '%s\n' '{"trying":true,"active":"4e6574","outcomes":{"4e6574":"In use"}}' >"$run/outcomes.json"
lw_expect_eq "$(result read '{}' trying)" true
lw_expect_eq "$(call read '{}' | jsonfilter -e '@.networks[0].outcome')" 'In use'
lw_expect_eq "$(result remove '{"ssid_hex":"4e6574"}' ok)" true
lw_expect_eq "$(cat "$run/remove-requested")" 4e6574

rm "$db"
pids=
for n in 1 2 3 4 5; do
    call add "{\"name\":\"writer$n\",\"security\":\"open\"}" >"$T/writer$n" &
    pids="$pids $!"
done
for pid in $pids; do wait "$pid"; done
for n in 1 2 3 4 5; do
    lw_expect_eq "$(jsonfilter -i "$T/writer$n" -e '@.ok')" true
done
lw_expect_eq "$(jsonfilter -i "$db" -e '@[*].ssid_hex' | wc -l)" 5
printf bad >"$db"
lw_expect_eq "$(result read '{}' readable)" false

# A real ENOSPC during the replacement write must leave the previous JSON intact.
mv "${db%/*}" "$T/corrupt-store"
ln -s /smallfs "${db%/*}"
cp "$T/old" "$db"
lw_expect_eq "$(result remove '{"ssid_hex":"4669667468"}' error)" write-failed
cmp "$db" "$T/old"
echo ok

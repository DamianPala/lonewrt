# R118e/R120: recover a killed writer under the same lock as every mutation.
. /fw/tests/lib.sh
lw_setup
. /usr/lib/lw/wifi-backup.sh
action=/usr/libexec/lw-wifi-backup-action
db=/etc/lw-wifi-backup/networks.json
staged=$db.new
mkdir -p "${db%/*}" "$T/bin"
printf '%s\n' '[{"ssid_hex":"4f6c64","security":"open","password":""}]' >"$db"
cp "$db" "$T/old"
printf '%s\n' 'abandoned fixture' >"$staged"
"$action" read >"$T/read"
[ ! -e "$staged" ] || lw_fail 'read left an abandoned flash file'

cat >"$T/bin/sync" <<'STUB'
#!/bin/sh
set -eu
staged=/etc/lw-wifi-backup/networks.json.new
[ -e "$staged" ] || { echo after >>"$LW_TEST/sync-calls"; exit 0; }
echo before >>"$LW_TEST/sync-calls"
! flock -n /var/run/lw-wifi-backup/list.lock true || exit 1
if [ -e "$LW_TEST/interrupt" ]; then
    grep -q 'Kill-Test-Key' "$staged" || exit 1
    kill -KILL "$PPID"
fi
STUB
chmod +x "$T/bin/sync"
export PATH="$T/bin:$PATH"

add() {
    printf '%s\n' '{"ssid_hex":"4e6577","security":"psk","password_hex":"4b696c6c2d546573742d4b6579"}' |
        "$action" add
}

for recovery in read write boot; do
    touch "$T/interrupt"
    add >"$T/reply" 2>"$T/stderr"
    lw_expect_eq "$(jsonfilter -i "$T/reply" -e '@.error')" write-failed
    [ -f "$staged" ] || lw_fail 'writer did not stop after staging and before rename'
    cmp "$db" "$T/old"
    rm "$T/interrupt"
    case "$recovery" in
        read) "$action" read >"$T/read" ;;
        write) printf '%s\n' '{}' | "$action" add >"$T/reply" ;;
        boot) lw_wifi_backup_cleanup ;;
    esac
    [ ! -e "$staged" ] || lw_fail "$recovery kept staged credentials"
    cmp "$db" "$T/old"
done

: >"$T/sync-calls"
add >"$T/reply"
lw_expect_eq "$(jsonfilter -i "$T/reply" -e '@.ok')" true
lw_expect_eq "$(cat "$T/sync-calls")" "$(printf 'before\nafter\n')"
lw_expect_eq "$(jsonfilter -i "$db" -e '@[1].ssid_hex')" 4e6577
echo ok

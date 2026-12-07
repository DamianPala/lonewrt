# R118e, R131, R131d, R109c: the rpcd plugin the Backup Wi-Fi page calls. It lists `now` beside the five
# calls of B1; `remove` of the network in use starts `lw-wifi-backup removed`, detached, and any other
# remove starts nothing; `now` runs the worker of the button and turns its word into one JSON reply with
# the refusal word the page maps to a sentence; `read` returns the click's outcome without anything else
# of the worker's file. B3's worker and lifecycle are the stand-ins of tests/stubs.
. /fw/tests/lib.sh
lw_setup
plugin=/usr/libexec/rpcd/lw-wifi-backup
run=/var/run/lw-wifi-backup
db=/etc/lw-wifi-backup/networks.json
BK=$T/bk
mkdir -p "$run" "$BK"
LW_WIFI_BACKUP=/fw/tests/stubs/lw-wifi-backup-stub
export LW_WIFI_BACKUP

call() { printf '%s\n' "$2" | "$plugin" call "$1"; }
calls() { cat "$BK/calls" 2>/dev/null || :; }
wait_for() {
    _n=0
    until "$@"; do
        _n=$((_n + 1))
        [ "$_n" -lt 20 ] || lw_fail "timeout waiting for: $*"
        sleep 1
    done
}

# the method table: the five calls of B1 and the button
"$plugin" list >"$T/list"
for m in read add remove move scan now; do
    grep -q "\"$m\"" "$T/list" || lw_fail "the plugin does not list $m"
done
rc=0
"$plugin" call bogus </dev/null >/dev/null 2>&1 || rc=$?
lw_expect_eq "$rc" 2 "an unknown call is a usage error"

# a list of two networks, the second in use
printf '{"ssid_hex":"5361766564","security":"open"}\n' | /usr/libexec/lw-wifi-backup-action add >/dev/null
printf '{"ssid_hex":"4f74686572","security":"open"}\n' | /usr/libexec/lw-wifi-backup-action add >/dev/null
printf '%s\n' '{"trying":false,"active":"5361766564","outcomes":{"5361766564":"In use"}}' >"$run/outcomes.json"

# R118e: removing a network that is not in use starts nothing
lw_expect_eq "$(call remove '{"ssid_hex":"4f74686572"}' | jsonfilter -e '@.ok')" true "remove of an idle network"
sleep 1
lw_expect_eq "$(calls | grep -c removed || :)" 0 "removed was not started for an idle network"
[ ! -e "$run/remove-requested" ] || lw_fail "a marker for a network that was not in use"

# R118e: removing the network in use takes it out and starts `removed` in the background
lw_expect_eq "$(call remove '{"ssid_hex":"5361766564"}' | jsonfilter -e '@.ok')" true "remove of the network in use"
wait_for grep -q removed "$BK/calls"
lw_expect_eq "$(calls | grep -c ' removed$' || :)" 1 "removed was started once"
lw_expect_eq "$(jsonfilter -i "$run/outcomes.json" -e '@.outcomes["5361766564"]')" 'Worked last time' "the stand-in left the network"
lw_expect_eq "$(jsonfilter -i "$db" -e '@[*]' | wc -l)" 0 "the list is empty"

# the reply does not wait for the detached call (the caller is rpcd, which reads to the end of the output)
printf '{"ssid_hex":"5361766564","security":"open"}\n' | /usr/libexec/lw-wifi-backup-action add >/dev/null
printf '%s\n' '{"trying":false,"active":"5361766564","outcomes":{"5361766564":"In use"}}' >"$run/outcomes.json"
cat >"$T/slow-bk" <<'EOF'
#!/bin/sh
sleep 30
EOF
chmod +x "$T/slow-bk"
start=$(date +%s)
LW_WIFI_BACKUP=$T/slow-bk call remove '{"ssid_hex":"5361766564"}' >"$T/slow-reply"
[ "$(($(date +%s) - start))" -lt 10 ] || lw_fail "remove waited for the detached removed"
lw_expect_eq "$(jsonfilter -i "$T/slow-reply" -e '@.ok')" true "the reply of a remove with a slow removed"
pkill -f "$T/slow-bk" 2>/dev/null || :

# a failed remove starts nothing
printf 'x' >"$db"
rm -f "$run/remove-requested" "$BK/calls"
call remove '{"ssid_hex":"5361766564"}' >"$T/fail-reply"
lw_expect_eq "$(jsonfilter -i "$T/fail-reply" -e '@.ok')" false "remove of an unreadable list"
sleep 1
lw_expect_eq "$(calls | grep -c removed || :)" 0 "no removed after a failed remove"
rm -f "$db"

# R131: `now` turns the worker's words into one reply, and nothing else of its output
worker=$T/now-stub
for word in started busy lte active error; do
    printf '#!/bin/sh\necho %s\nexit 0\n' "$word" >"$worker"
    chmod +x "$worker"
    LW_WIFI_BACKUP_NOW=$worker call now '{}' >"$T/now-$word"
    case $word in
        started)
            lw_expect_eq "$(jsonfilter -i "$T/now-$word" -e '@.ok')" true "now: started ok"
            lw_expect_eq "$(jsonfilter -i "$T/now-$word" -e '@.result')" started "now: started word"
            ;;
        *)
            lw_expect_eq "$(jsonfilter -i "$T/now-$word" -e '@.ok')" false "now: $word is a refusal"
            lw_expect_eq "$(jsonfilter -i "$T/now-$word" -e '@.error')" "$word" "now: $word word"
            ;;
    esac
done
printf '#!/bin/sh\necho "something else"\nexit 9\n' >"$worker"
LW_WIFI_BACKUP_NOW=$worker call now '{}' >"$T/now-odd"
lw_expect_eq "$(jsonfilter -i "$T/now-odd" -e '@.error')" error "now: an unknown word is an error"
printf '#!/bin/sh\nexit 127\n' >"$worker"
LW_WIFI_BACKUP_NOW=$worker call now '{}' >"$T/now-none"
lw_expect_eq "$(jsonfilter -i "$T/now-none" -e '@.error')" error "now: no word is an error"
LW_WIFI_BACKUP_NOW=$T/missing call now '{}' >"$T/now-missing"
lw_expect_eq "$(jsonfilter -i "$T/now-missing" -e '@.error')" error "now: a missing worker is an error"

# R131c: `now` returns while the tries go on in the background (the worker detaches; the plugin does not wait)
printf '#!/bin/sh\n(sleep 20 >/dev/null 2>&1 </dev/null &)\necho started\n' >"$worker"
start=$(date +%s)
LW_WIFI_BACKUP_NOW=$worker call now '{}' >"$T/now-bg"
[ "$(($(date +%s) - start))" -lt 10 ] || lw_fail "now waited for the background tries"
pkill -f 'sleep 20' 2>/dev/null || :

# R131: read gives the click's outcome, and only its three fields
rm -f "$run/click.json"
lw_expect_eq "$(call read '{}' | jsonfilter -e '@.click.state')" none "no click yet"
printf '{"state":"running","at":1800000000,"secret":"x"}\n' >"$run/click.json"
call read '{}' >"$T/read-run"
lw_expect_eq "$(jsonfilter -i "$T/read-run" -e '@.click.state')" running "a click that runs"
lw_expect_eq "$(jsonfilter -i "$T/read-run" -e '@.click.at')" 1800000000 "its time"
lw_expect_eq "$(jsonfilter -i "$T/read-run" -e '@.click.result')" "" "no result yet"
lw_expect_no_grep "$T/read-run" secret
for res in in_use none error; do
    printf '{"state":"done","result":"%s","at":1800000001}\n' "$res" >"$run/click.json"
    lw_expect_eq "$(call read '{}' | jsonfilter -e '@.click.result')" "$res" "done with $res"
done
printf '{"state":"done","result":"<b>x</b>","at":1}\n' >"$run/click.json"
lw_expect_eq "$(call read '{}' | jsonfilter -e '@.click.result')" "" "an unknown result is dropped"
printf 'not json' >"$run/click.json"
lw_expect_eq "$(call read '{}' | jsonfilter -e '@.click.state')" none "a click file that does not parse is no click"
echo ok

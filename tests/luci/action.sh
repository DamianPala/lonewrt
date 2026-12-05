# The program behind the LuCI page, /usr/libexec/lw-presence-action (SPEC R87 to R87i, R84, R84c, R79b,
# D255): every action on a made-up history, bad arguments refused, `off` only with `confirm`, class calls
# one at a time, the shape of the JSON. All MACs and names are made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

ACT=/usr/libexec/lw-presence-action
J=$T/summary.json

# act ARGS...: the program's stdout in $OUT, its exit code in $RC, its stderr in $ERR
act() {
    RC=0
    OUT=$("$ACT" "$@" 2>"$T/act.err") || RC=$?
    ERR=$(cat "$T/act.err")
}
# jq PATH: one value of the last summary (jsonfilter)
jq() { jsonfilter -i "$J" -e "$1"; }
# newer_than_ref FILE: the file was written after `touch $T/ref`
changed() { [ -n "$(find "$1" -newer "$T/ref" 2>/dev/null)" ]; }

# the history: a TV (home), a guest stay with two phones from the 4th 15:00 to the 7th 10:00, a laptop
pr_world() {
    pr_setup "$1"
    lw-presence class "$TV" home
    pr_load <<EOF
up 0 00:00 12 00:00
on $TV 0 00:00 12 00:00
on $GA:a 2 15:00 5 10:00
on $GB 2 15:05 5 10:00
on $GL 3 00:00 3 12:00
EOF
    pr_at 12 0 0
    mkdir -p /etc/lw-notify
    # an owner's name with a quote, a backslash and a non-ASCII letter (R83d): it must stay one string
    printf '%s\t%s\n' "$(echo "$GA" | sed 's/../&:/g; s/:$//')" 'Ann "A" \ phone é' >/etc/lw-notify/devnames
    lw-presence _cache
}

# --- presence off: the switch only, nothing is read ------------------------------------------------
pr_setup 0
act summary
lw_expect_eq "$RC" 0 "summary exit"
lw_expect_eq "$OUT" '{"presence":"off"}' "presence off reads nothing"

# --- not ready: a short answer, the build starts, the next answer is the page ------------------------
pr_world 1
lw-presence class "$TV" guest # another key: no cache any more (the tests make it in the foreground)
rm -rf /tmp/lw-presence/cache
act summary
lw_expect_eq "$RC" 0 "not ready: exit 0"
lw_expect_eq "$OUT" '{"presence":"on","ready":false}' "not ready: the preparing state"
n=0
while ! lw-presence ready; do
    n=$((n + 1))
    [ "$n" -le 30 ] || lw_fail "the cache build that ready starts never finished"
    sleep 1
done
act summary
pr_expect_has "$OUT" '^\{"presence":"on","ready":true,' "ready: the page"

# --- the build for this history failed: the page says the data cannot be read, nothing waits (decision of the slice) ---
pr_world 1
cp /tmp/lw-presence/cache/key /tmp/lw-presence/cache.failed
rm -rf /tmp/lw-presence/cache
act summary
lw_expect_eq "$RC" 0 "failed build: exit 0"
lw_expect_eq "$OUT" '{"presence":"on","error":"read"}' "failed build: cannot be read, no preparing state"
sleep 1
rc=0
lw-presence ready || rc=$?
lw_expect_eq "$rc" 2 "ready says the build failed"
[ ! -d /tmp/lw-presence/cache ] || lw_fail "a build was started for a history whose build failed"
act csv stays
lw_expect_eq "$RC" 1 "failed build: csv exit 1"
pr_expect_has "$ERR" 'cannot be read' "and a reason"
rm -f /tmp/lw-presence/cache.failed

# --- the shape of the JSON ---------------------------------------------------------------------------
pr_world 1
act summary
printf '%s\n' "$OUT" >"$J"
lw_expect_eq "$RC" 0 "summary exit"
lw_expect_eq "$(printf '%s\n' "$OUT" | wc -l)" 1 "one line"
lw_expect_eq "$(jq '@.presence')" on "presence"
lw_expect_eq "$(jq '@.ready')" true "ready"
lw_expect_eq "$(jq '@.today')" 2026-03-14 "today in the router's zone"
lw_expect_eq "$(jq '@.now.state')" empty "now: state"
lw_expect_eq "$(jq '@.now.since')" "2026-03-07 09:55" "now: since, to the minute"
lw_expect_eq "$(jq '@.nights.total')" 3 "nights in 12 months"
lw_expect_eq "$(jq '@.nights.current.month')" 2026-03 "this month"
lw_expect_eq "$(jq '@.nights.current.nights')" 3 "its nights"
lw_expect_eq "$(jq '@.nights.current.stays')" 1 "its stays"
lw_expect_eq "$(jq '@.nights.busiest')" 2026-03 "busiest month"
lw_expect_eq "$(jq '@.stays[0].start')" "2026-03-04 15:00" "the stay: from"
lw_expect_eq "$(jq '@.stays[0].end')" "2026-03-07 09:55" "the stay: to"
lw_expect_eq "$(jq '@.stays[0].nights')" 3 "the stay: nights"
lw_expect_eq "$(jq '@.stays[0].phones')" 3 "the stay: phones"
lw_expect_eq "$(jq '@.stays[0].ongoing')" false "the stay: over"
lw_expect_eq "$(jq '@.months[*].month' | tr '\n' ' ')" "2025-04 2025-05 2025-06 2025-07 2025-08 2025-09 2025-10 2025-11 2025-12 2026-01 2026-02 2026-03 " \
    "12 months, the current one last"
lw_expect_eq "$(jq '@.months[0].data')" false "a month without a sample"
lw_expect_eq "$(jq '@.months[0].days[29]')" nodata "its 30 days"
lw_expect_eq "$(jq '@.months[11].data')" true "a month with samples"
lw_expect_eq "$(jq '@.months[11].days[3]')" stay "4 Mar is a stay day"
lw_expect_eq "$(jq '@.months[11].days[30]')" future "31 Mar is not yet"
lw_expect_eq "$(jq '@.months[11].days[*]' | wc -l)" 31 "every day of the month"
lw_expect_eq "$(jq '@.hours.first')" 2026-02-13 "hour grid: first day"
lw_expect_eq "$(jq '@.hours.last')" 2026-03-14 "hour grid: last day"
lw_expect_eq "$(jq '@.hours.days[*].levels' | wc -l)" 30 "30 days of hours"
lw_expect_eq "$(jq '@.hours.days[21].date')" 2026-03-06 "a day of the grid"
lw_expect_eq "$(jq '@.hours.days[21].levels')" 444444444444444444444444 "its 24 levels"
lw_expect_eq "$(jq '@.alerts.arrived')" false "alert switch off by default"
lw_expect_eq "$(jq '@.alerts.empty')" false "alert switch off by default"
lw_expect_eq "$(jq '@.alerts.telegram')" true "the image has Telegram keys"
lw_expect_eq "$(jq '@.devices[*].mac' | head -n 1)" "00:11:22:00:00:01" "devices: upper case MAC, newest seen first"
lw_expect_eq "$(jq '@.devices[*].setting' | tr '\n' ' ')" "home auto auto auto " "devices: settings"
lw_expect_eq "$(jq '@.devices[0].class')" home "devices: class"
lw_expect_eq "$(jq '@.devices[0].always')" true "the TV is always there"
lw_expect_eq "$(jq '@.devices[0].now')" true "and there now"
lw_expect_eq "$(jq '@.devices[1].link')" wifi "devices: link"
lw_expect_eq "$(jq '@.devices[1].first')" "2026-03-04 15:00" "devices: first seen (router time)"
lw_expect_eq "$(jq '@.devices[1].last')" "2026-03-07 09:55" "devices: last seen"
# the name goes through as one string with its quote, backslash and non-ASCII letter intact
lw_expect_eq "$(jq '@.devices[1].name')" 'Ann "A" \ phone é' "a name with JSON characters"
lw_expect_eq "$(jq '@.devices[1].mac')" "A2:AA:AA:00:00:01" "its MAC"
# the keys the page uses and no traffic figure (D236)
for k in presence ready today now nights stays months hours gaps devices alerts; do
    [ -n "$(jq "@.$k")" ] || lw_fail "no key $k"
done
pr_expect_no "$OUT" 'bytes|traffic|inet|lan_gb' "no traffic figure in the page data (D236)"

# the no-data hours are cut to the 30 days of the grid
pr_world 1
pr_at 14 0 0 # two days of nothing after the last sample: the router was off
lw-presence _cache
act summary
printf '%s\n' "$OUT" >"$J"
lw_expect_eq "$(jq '@.now.state')" nodata "now: the newest sample is old"
lw_expect_eq "$(jq '@.today')" 2026-03-16 "today moved"
lw_expect_eq "$(jq '@.hours.last')" 2026-03-16 "the grid moved"

# no Telegram keys: the page data say so (R87e)
pr_world 1
uci delete lonewrt.notify.token
uci commit lonewrt
act summary
printf '%s\n' "$OUT" >"$J"
lw_expect_eq "$(jq '@.alerts.telegram')" false "no Telegram keys"

# an ongoing stay and a home device active now (R87a)
pr_setup
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 3 00:00
on $TV:a 0 00:00 3 00:00
on $GA 1 15:00 3 00:00
EOF
pr_at 2 23 55
lw-presence _cache
act summary
printf '%s\n' "$OUT" >"$J"
lw_expect_eq "$(jq '@.now.state')" someone "someone there"
lw_expect_eq "$(jq '@.now.phones')" 1 "one phone"
lw_expect_eq "$(jq '@.now.active[0]')" "Unknown device (…00:01)" "the active home device"
lw_expect_eq "$(jq '@.stays[0].ongoing')" true "an ongoing stay"

# the page cannot read the data: the error state, exit 0, never a hang (R87i)
pr_world 1
mv /usr/sbin/lw-presence /usr/sbin/lw-presence.real
cat >/usr/sbin/lw-presence <<'EOF'
#!/bin/sh
case $1 in ready) exit 0 ;; *) echo "broken" >&2; exit 1 ;; esac
EOF
chmod 755 /usr/sbin/lw-presence
act summary
lw_expect_eq "$RC" 0 "read error: exit 0"
lw_expect_eq "$OUT" '{"presence":"on","error":"read"}' "read error: the error state"
mv -f /usr/sbin/lw-presence.real /usr/sbin/lw-presence

# --- CSV (R87g) -----------------------------------------------------------------------------------------
pr_world 1
for kind in stays hours; do
    act csv "$kind"
    lw_expect_eq "$RC" 0 "csv $kind: exit"
    lw-presence query csv "$kind" "$T/ref.$kind.csv" >/dev/null
    lw_expect_eq "$(printf '%s\n' "$OUT" | md5sum)" "$(md5sum <"$T/ref.$kind.csv")" "csv $kind is the file of the bot"
done
act csv stays
pr_expect_has "$OUT" '^[a-z_,]+$' "the header line"
pr_expect_no "$OUT" 'Ann|00:11|a2:aa' "no name and no MAC in the CSV (R86e)"
ls /tmp/lw-presence-csv.* >/dev/null 2>&1 && lw_fail "the CSV temp directory was left"
act csv both
lw_expect_eq "$RC" 2 "csv: only stays or hours"
act csv
lw_expect_eq "$RC" 2 "csv: needs a kind"
rm -rf /tmp/lw-presence/cache
act csv hours
lw_expect_eq "$RC" 1 "csv with the cache not made: exit 1, no hang"
lw_expect_eq "$OUT" "" "and nothing on stdout"
pr_expect_has "$ERR" 'being prepared' "and a reason"

# --- the switch (R84, R84c) -----------------------------------------------------------------------------
pr_world 1
lw-presence class "$GA" guest
act presence off
lw_expect_eq "$RC" 2 "off without confirm is refused"
pr_expect_has "$ERR" '^usage:' "with the usage line"
act presence off yes
lw_expect_eq "$RC" 2 "off with another word is refused"
act presence off confirm extra
lw_expect_eq "$RC" 2 "off with more words is refused"
lw_expect_eq "$(uci get lw_state.settings.presence)" 1 "nothing changed"
[ -d /etc/lw-presence ] || lw_fail "the history is gone after refused calls"
act presence off confirm
lw_expect_eq "$RC" 0 "off confirm: exit"
lw_expect_eq "$OUT" '{"ok":true,"presence":"off"}' "off confirm: reply"
lw_expect_eq "$(uci get lw_state.settings.presence)" 0 "the switch is off"
[ ! -e /etc/lw-presence ] || lw_fail "the history is still on flash (R84c)"
for f in /tmp/lw-presence/*; do
    case $f in */\*|*.lock) ;; *) lw_fail "RAM data left (R84c): $f" ;; esac
done
if grep -q 'lw-presence sample' /etc/crontabs/root; then lw_fail "the cron line is still there (R84)"; fi
act summary
lw_expect_eq "$OUT" '{"presence":"off"}' "the page now shows the switch only"
touch "$T/ref"
sleep 1
act presence off confirm
lw_expect_eq "$OUT" '{"ok":true,"presence":"off"}' "off again: reply"
changed /etc/config/lw_state && lw_fail "off when off wrote flash (R87i)"
act presence on
lw_expect_eq "$OUT" '{"ok":true,"presence":"on"}' "on: reply"
lw_expect_eq "$(uci get lw_state.settings.presence)" 1 "the switch is on"
grep -q 'lw-presence sample' /etc/crontabs/root || lw_fail "no cron line after on (R84)"
touch "$T/ref"
sleep 1
act presence on
lw_expect_eq "$OUT" '{"ok":true,"presence":"on"}' "on again: reply"
changed /etc/config/lw_state && lw_fail "on when on wrote flash (R87i)"
lw_expect_eq "$(lw-presence query classes | wc -l)" 0 "a new recording starts with no device and no setting (R84c)"
act presence maybe
lw_expect_eq "$RC" 2 "an unknown word"
act presence
lw_expect_eq "$RC" 2 "no word"

# --- the alert switches (R85, R87e, R87i) ---------------------------------------------------------------
pr_world 1
touch "$T/ref"
sleep 1
act alert arrived on
lw_expect_eq "$OUT" '{"ok":true,"alert":"arrived","value":"on"}' "alert arrived on: reply"
lw_expect_eq "$(uci get lw_state.settings.alert_arrived)" 1 "stored"
lw_expect_eq "$(uci get lw_state.settings.alert_empty)" 0 "the other one is untouched"
changed /etc/config/lw_state || lw_fail "a change did not reach flash"
touch "$T/ref"
sleep 1
act alert arrived on
lw_expect_eq "$RC" 0 "the same again: exit"
changed /etc/config/lw_state && lw_fail "an unchanged alert wrote flash (R87i)"
act alert empty on
lw_expect_eq "$(uci get lw_state.settings.alert_empty)" 1 "the second switch"
act summary
printf '%s\n' "$OUT" >"$J"
lw_expect_eq "$(jq '@.alerts.arrived')" true "the page reads it back"
lw_expect_eq "$(jq '@.alerts.empty')" true "and the other"
act alert arrived off
act alert empty off
lw_expect_eq "$(uci get lw_state.settings.alert_arrived)$(uci get lw_state.settings.alert_empty)" 00 "both off"
for bad in "alert" "alert arrived" "alert arrived maybe" "alert both on" "alert arrived on extra" "alert ARRIVED on" "alert arrived on;id" ""; do
    # shellcheck disable=SC2086
    act $bad
    lw_expect_eq "$RC" 2 "bad alert call: '$bad'"
done
lw_expect_eq "$(uci get lw_state.settings.alert_arrived)$(uci get lw_state.settings.alert_empty)" 00 "refused calls changed nothing"
pr_setup 0
act alert arrived on
lw_expect_eq "$OUT" '{"ok":false,"error":"presence-off"}' "no alert switch while presence is off (R84a)"
lw_expect_eq "$(uci get lw_state.settings.alert_arrived)" 0 "and nothing stored"

# --- one lock for every writer of lw_state (D328): another writer holds it with a change staged; this
# write gives up in time, reverts nothing of the other's, and its value never reaches a later commit
pr_world 1
LW_STATE_LOCK=$T/lw-state.lock
LW_STATE_WAIT=1
export LW_STATE_LOCK LW_STATE_WAIT
(
    flock -x 4
    : >"$T/b-has-lock"
    /sbin/uci set lw_state.settings.sentinel=1
    sleep 5
    /sbin/uci commit lw_state
) 4>"$LW_STATE_LOCK" &
holder=$!
n=0
while [ ! -e "$T/b-has-lock" ]; do
    n=$((n + 1))
    [ "$n" -le 5 ] || lw_fail "the other writer did not get the lock"
    sleep 1
done
act alert arrived on
lw_expect_eq "$OUT" '{"ok":false,"error":"save"}' "an alert write without the lock: refused"
lw_expect_eq "$(uci -q changes lw_state)" "lw_state.settings.sentinel='1'" "the other writer's staged change stays"
LW_PRESENCE_ACTION_WAIT=1 act presence off confirm
lw_expect_eq "$OUT" '{"ok":false,"error":"off"}' "presence off without the lock: refused"
lw_expect_eq "$(uci get lw_state.settings.presence)" 1 "presence off without the lock: the switch is not changed"
lw_expect_eq "$(uci -q changes lw_state)" "lw_state.settings.sentinel='1'" "and the other writer's change still stays"
wait "$holder"
lw_expect_eq "$(uci -q changes lw_state)" "" "after the other writer's commit nothing is staged"
lw_expect_eq "$(uci get lw_state.settings.sentinel)" 1 "the other writer's change is stored"
lw_expect_eq "$(uci get lw_state.settings.alert_arrived)" 0 "the refused alert never reached the commit"
unset LW_STATE_LOCK LW_STATE_WAIT

# --- the class setting (R79b) -----------------------------------------------------------------------------
pr_world 1
act class A2:AA:AA:00:00:01 guest
lw_expect_eq "$OUT" '{"ok":true,"class":"guest"}' "class: reply"
lw_expect_eq "$(awk -v m="$GA" '$1 == m { print $2 }' /etc/lw-presence/classes)" guest "stored for the lower-case MAC"
act class a2:aa:aa:00:00:01 auto
lw_expect_eq "$(awk -v m="$GA" '$1 == m { print $2 }' /etc/lw-presence/classes)" "" "auto removes the line"
act class 00:cc:00:00:00:01 home
lw_expect_eq "$(lw-presence query classes | awk -F'\t' '$2 == "00:cc:00:00:00:01" { print $5 "/" $6 }')" "home/home" "the laptop is a home device now"
for bad in "class" "class a2:aa:aa:00:00:01" "class a2:aa:aa:00:00:01 maybe" "class a2:aa:aa:00:00 home" "class a2aaaa000001 home" \
    "class zz:aa:aa:00:00:01 home" "class a2:aa:aa:00:00:01:02 home" "class a2:aa:aa:00:00:01 home extra" "class a2:aa:aa:00:00:01 HOME" \
    "class *:*:*:*:*:* home" "class a2:aa:aa:00:00:0 home"; do
    # shellcheck disable=SC2086
    act $bad
    lw_expect_eq "$RC" 2 "bad class call: '$bad'"
done
act class 'a2:aa:aa:00:00:01
:' home
lw_expect_eq "$RC" 2 "a MAC with a line break"
act class 'a2:aa:aa:00:00:01;touch /tmp/pwn' home
lw_expect_eq "$RC" 2 "a MAC with a command behind it"
# shellcheck disable=SC2016 # the text is the attack, it must reach the program unexpanded
act class 'a2:aa:aa:00:00:01$(touch /tmp/pwn)' home
lw_expect_eq "$RC" 2 "a MAC with a substitution behind it"
[ ! -e /tmp/pwn ] || lw_fail "an argument reached a shell"
lw_expect_eq "$(cat /etc/lw-presence/classes)" "001122000001 home
00cc00000001 home" "refused calls changed nothing"
act class a2:aa:aa:00:00:01 guest
pr_setup 0
act class a2:aa:aa:00:00:01 guest
lw_expect_eq "$OUT" '{"ok":false,"error":"presence-off"}' "no class change while presence is off"

# --- one writing call at a time ----------------------------------------------------------------------------
# a wrapper that logs the start and the end of each lw-presence run shows whether two ran at once
pr_world 1
mv /usr/sbin/lw-presence /usr/sbin/lw-presence.real
cat >/usr/sbin/lw-presence <<EOF
#!/bin/sh
case \$1 in
    class)
        echo "start \$\$" >>$T/calls.log
        sleep 1
        /usr/sbin/lw-presence.real "\$@"
        rc=\$?
        echo "end \$\$" >>$T/calls.log
        exit \$rc
        ;;
esac
exec /usr/sbin/lw-presence.real "\$@"
EOF
chmod 755 /usr/sbin/lw-presence
: >"$T/calls.log"
for m in 01 02 03 04; do "$ACT" class "aa:bb:cc:dd:ee:$m" home >/dev/null 2>&1 & done
wait
lw_expect_eq "$(grep -c '^start' "$T/calls.log")" 4 "four class calls ran"
lw_expect_eq "$(awk '{ print $1 }' "$T/calls.log" | tr '\n' ' ')" "start end start end start end start end " "one at a time, none overlapped"
lw_expect_eq "$(grep -c . /etc/lw-presence/classes)" 5 "and every one was stored (with the TV's line)"
# a call that cannot get the lock says so and changes nothing
: >"$T/calls.log"
LOCK=/tmp/lw-presence-action.lock
( flock -x 8; sleep 4 ) 8>"$LOCK" &
holder=$!
sleep 1
RC=0
OUT=$(LW_PRESENCE_ACTION_WAIT=1 "$ACT" class aa:bb:cc:dd:ee:09 home) || RC=$?
lw_expect_eq "$OUT" '{"ok":false,"error":"busy"}' "the lock is held: busy"
lw_expect_eq "$RC" 0 "busy is an answer, not a crash"
grep -q aabbccddee09 /etc/lw-presence/classes && lw_fail "a call that did not get the lock changed a setting"
wait "$holder"
act class aa:bb:cc:dd:ee:09 home
lw_expect_eq "$OUT" '{"ok":true,"class":"home"}' "after the lock is free"
act alert arrived on
lw_expect_eq "$RC" 0 "alerts take the same lock"
mv -f /usr/sbin/lw-presence.real /usr/sbin/lw-presence

# the cache build that a class change starts detached never holds the lock of the next call
pr_world 1
unset LW_PRESENCE_CACHE_FG
echo 3 >"$T/pr/nice-delay"
act class a2:aa:aa:00:00:01 guest
lw_expect_eq "$OUT" '{"ok":true,"class":"guest"}' "class with a detached cache build"
flock -n "$LOCK" true || lw_fail "the detached build still holds the lock of the action program"
rc=0
lw-presence ready || rc=$?
lw_expect_eq "$rc" 3 "the build is still running: the previous cache answers"
# the figures of the previous cache carry "stale":true, so the page keeps asking (R83j, R87i)
act summary
lw_expect_eq "$RC" 0 "a stale summary: exit 0"
pr_expect_has "$OUT" '^\{"presence":"on","ready":true,"stale":true,"today":' "a stale summary says so"
printf '%s\n' "$OUT" >"$J"
lw_expect_eq "$(jq '@.stale')" true "stale is a JSON true"
lw_expect_eq "$(jq '@.devices[*].mac' | wc -l | tr -d ' ')" 4 "and still holds the figures"
act csv stays
lw_expect_eq "$RC" 0 "the CSV is served from the previous cache"
n=0
while ! lw-presence ready; do
    n=$((n + 1))
    [ "$n" -le 30 ] || lw_fail "the detached build never finished"
    sleep 1
done
act summary
pr_expect_has "$OUT" '^\{"presence":"on","ready":true,"today":' "after the build the summary is final"
pr_expect_no "$OUT" '"stale"' "and carries no stale"
rm -f "$T/pr/nice-delay"

# R83j: a device set back to Auto shows Auto with the class Auto gives, not the old Home, while the new
# cache is made (the laptop has a factory address and no evidence: Auto makes it a guest)
pr_world 1
unset LW_PRESENCE_CACHE_FG
act class 00:cc:00:00:00:01 home
n=0
while ! lw-presence ready; do
    n=$((n + 1))
    [ "$n" -le 30 ] || lw_fail "the detached build never finished"
    sleep 1
done
act summary
pr_expect_has "$OUT" '"mac":"00:CC:00:00:00:01","name":"[^"]*","base":"[^"]*","owner":"[^"]*","link":"wifi","setting":"home","class":"home"' "setup: the laptop is Home"
echo 3 >"$T/pr/nice-delay"
act class 00:cc:00:00:00:01 auto
act summary
pr_expect_has "$OUT" '"stale":true' "setup: the previous cache answers"
pr_expect_has "$OUT" '"mac":"00:CC:00:00:00:01","name":"[^"]*","base":"[^"]*","owner":"[^"]*","link":"wifi","setting":"auto","class":"guest"' "the laptop is Auto (guest) at once"
n=0
while ! lw-presence ready; do
    n=$((n + 1))
    [ "$n" -le 30 ] || lw_fail "the detached build never finished"
    sleep 1
done
rm -f "$T/pr/nice-delay"
export LW_PRESENCE_CACHE_FG=1

# --- bad calls in general -----------------------------------------------------------------------------------
for bad in "" "frobnicate" "summary extra" "SUMMARY" "summary;id" "csv stays extra" "presence on extra"; do
    # shellcheck disable=SC2086
    act $bad
    lw_expect_eq "$RC" 2 "bad call: '$bad'"
    lw_expect_eq "$OUT" "" "bad call prints nothing on stdout: '$bad'"
    pr_expect_has "$ERR" '^usage: lw-presence-action ' "usage line: '$bad'"
done

# R84c/R87i: both off-to-on and already-on retries propagate failed provisioning.
pr_setup 0
mkdir "$T/pr/bin"
cat >"$T/pr/bin/mkdir" <<'HOOK'
#!/bin/sh
case "$*" in *'/etc/lw-presence'*) exit 1 ;; esac
exec /bin/busybox mkdir "$@"
HOOK
chmod +x "$T/pr/bin/mkdir"
old_path=$PATH
PATH="$T/pr/bin:$PATH"
act presence on
lw_expect_eq "$OUT" '{"ok":false,"error":"on"}' "failed provisioning"
lw_expect_eq "$(uci -q get lw_state.settings.presence)" 0 "no enabled switch before provisioning"
uci set lw_state.settings.presence=1
uci commit lw_state
act presence on
lw_expect_eq "$OUT" '{"ok":false,"error":"on"}' "retry reconciles even with the switch on"
PATH=$old_path
act presence on
lw_expect_eq "$OUT" '{"ok":true,"presence":"on"}' "retry provisions successfully"
[ -d /etc/lw-presence ] || lw_fail "retry did not provision flash"
grep -q 'lw-presence sample' /etc/crontabs/root || lw_fail "retry did not install cron"

# D328: UI reads use committed state, and explicit retries discard abandoned deltas.
uci set lw_state.settings.presence=0
act summary
pr_expect_has "$OUT" '^\{"presence":"on"' "summary ignores an abandoned staged off"
act presence on
lw_expect_eq "$OUT" '{"ok":true,"presence":"on"}' "on reconciles committed on"
lw_expect_eq "$(uci -q changes lw_state)" "" "already-on discarded the delta"
act summary
pr_expect_has "$OUT" '^\{"presence":"on"' "summary remains on after successful on"
act presence off confirm
uci set lw_state.settings.presence=1
act presence off confirm
lw_expect_eq "$OUT" '{"ok":true,"presence":"off"}' "off reconciles committed off"
lw_expect_eq "$(uci -q changes lw_state)" "" "already-off discarded the delta"
act summary
lw_expect_eq "$OUT" '{"presence":"off"}' "summary remains off after successful off"
echo ok

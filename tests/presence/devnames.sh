# R117, D397, D404, R50, R50a, R83d (SPEC): the owner's name of a device through the program of the LuCI
# page, `lw-presence-action name MAC [TEXT]`. The names are the bot's: one file, /etc/lw-notify/devnames,
# one cleaning rule (R50), one lock (/tmp/lw-devnames.lock). On a made-up history:
#   - set, change, the same again (no write), clear (an empty or a missing text), a text of only spaces
#   - the 24 characters of the bot: ASCII, Polish letters (2 bytes), an emoji (4 bytes, one character,
#     R117); 25 characters keep the first 24; controls dropped, spaces collapsed, "@@T" defused
#   - the page data: `owner` is the owner's name, `base` the name without it (never an older owner name)
#   - refusals: an unknown device, a device gone from the 30 days, presence off, the lock held, a bad call
#   - 64 names (R50a): a new one pushes the oldest out, a name set again does not
#   - the bot's write and the page's write in turn (last wins), presence off keeps the names (D404)
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

ACT=/usr/libexec/lw-presence-action
NAMES=/etc/lw-notify/devnames
TAB=$(printf '\t')
J=$T/summary.json

colon() { echo "$1" | sed 's/../&:/g; s/:$//'; }
act() {
    RC=0
    OUT=$("$ACT" "$@" 2>"$T/act.err") || RC=$?
}
jq() { jsonfilter -i "$J" -e "$1"; }
# dev MAC FIELD: a field of the device in the last summary
summary() { act summary && printf '%s\n' "$OUT" >"$J"; }
dev() { jq "@.devices[@.mac='$1'].$2"; }
changed() { [ -n "$(find "$1" -newer "$T/ref" 2>/dev/null)" ]; }
# rep TEXT N: TEXT written N times
rep() {
    _r=
    _n=$2
    while [ "$_n" -gt 0 ]; do
        _r=$_r$1
        _n=$((_n - 1))
    done
    printf '%s' "$_r"
}
stored() { awk -F'\t' -v m="$1" '$1 == m { print $2 }' "$NAMES" 2>/dev/null; }

A=$(colon "$GA") # a guest phone with a DHCP name
B=$(colon "$GB") # a guest phone without one
AU=$(echo "$A" | tr a-f A-F)

world() {
    pr_setup 1
    rm -rf /etc/lw-notify
    printf '1900000000 %s 192.168.1.20 Pixel-7 *\n' "$A" >/tmp/dhcp.leases
    pr_load <<EOF
up 0 00:00 12 00:00
on $GA 2 15:00 5 10:00
on $GB 2 15:05 5 10:00
on $GL 3 00:00 3 12:00
EOF
    pr_at 12 0 0
    lw-presence _cache
}

# --- what the page gets: no owner's name yet -------------------------------------------------------------
world
summary
lw_expect_eq "$(dev "$AU" name)" "Pixel-7" "the DHCP name"
lw_expect_eq "$(dev "$AU" base)" "Pixel-7" "base: the DHCP name"
lw_expect_eq "$(dev "$AU" owner)" "" "owner: none"
B_UP=$(echo "$B" | tr a-f A-F)
lw_expect_eq "$(dev "$B_UP" base)" "Unknown device (…00:02)" "base: the end of the MAC"
lw_expect_eq "$(dev "$B_UP" name)" "Unknown device (…00:02)" "the name of a device with no name"

# --- set, change, the same again, clear ------------------------------------------------------------------
act name "$A" "Kitchen TV"
lw_expect_eq "$RC" 0 "set: exit"
lw_expect_eq "$OUT" '{"ok":true,"name":"Kitchen TV"}' "set: reply"
lw_expect_eq "$(cat "$NAMES")" "$A${TAB}Kitchen TV" "set: the bot's file"
summary
lw_expect_eq "$(dev "$AU" name)" "Kitchen TV" "the page data: the owner's name wins (R83d)"
lw_expect_eq "$(dev "$AU" owner)" "Kitchen TV" "owner"
lw_expect_eq "$(dev "$AU" base)" "Pixel-7" "base stays the DHCP name"
act name "$AU" "TV"
lw_expect_eq "$OUT" '{"ok":true,"name":"TV"}' "change, upper-case MAC: reply"
lw_expect_eq "$(cat "$NAMES")" "$A${TAB}TV" "change: one line for the device"
touch "$T/ref"
sleep 1
act name "$A" "TV"
lw_expect_eq "$OUT" '{"ok":true,"name":"TV"}' "the same again: reply"
changed "$NAMES" && lw_fail "the same name again wrote the file (R87i)"
act name "$A"
lw_expect_eq "$OUT" '{"ok":true,"name":""}' "clear: reply"
[ ! -s "$NAMES" ] || lw_fail "clear: the name is still in the file: $(cat "$NAMES")"
summary
lw_expect_eq "$(dev "$AU" owner)" "" "cleared: no owner's name"
lw_expect_eq "$(dev "$AU" name)" "Pixel-7" "cleared: the DHCP name again, not the old owner's name"
lw_expect_eq "$(dev "$AU" base)" "Pixel-7" "cleared: the placeholder"
act name "$B" "Kate"
act name "$B" ""
lw_expect_eq "$OUT" '{"ok":true,"name":""}' "an empty text clears too"
summary
lw_expect_eq "$(dev "$B_UP" name)" "Unknown device (…00:02)" "cleared: the end of the MAC again"
act name "$B" "Kate"
act name "$B" "  "
lw_expect_eq "$OUT" '{"ok":true,"name":""}' "a text of spaces clears"
touch "$T/ref"
sleep 1
act name "$B"
lw_expect_eq "$OUT" '{"ok":true,"name":""}' "clearing what is not there: reply"
changed "$NAMES" && lw_fail "clearing a device without a name wrote the file"

# --- the bot's rule: 24 characters, controls, spaces, the time marker -----------------------------------
ASCII24=abcdefghijklmnopqrstuvwx
act name "$A" "${ASCII24}"
lw_expect_eq "$(stored "$A")" "$ASCII24" "24 ASCII characters stay"
act name "$A" "${ASCII24}y"
lw_expect_eq "$(stored "$A")" "$ASCII24" "25 ASCII characters: the first 24"
PL24=$(rep "ąęśćżźół" 3)
act name "$A" "$PL24"
lw_expect_eq "$(stored "$A")" "$PL24" "24 Polish letters (2 bytes each) stay: characters, not bytes"
act name "$A" "${PL24}ń"
lw_expect_eq "$(stored "$A")" "$PL24" "25 Polish letters: the first 24"
EM24=$(rep "😀" 24)
act name "$A" "$EM24"
lw_expect_eq "$(stored "$A")" "$EM24" "24 emoji (outside the BMP) stay: one character each"
act name "$A" "${EM24}😀"
lw_expect_eq "$(stored "$A")" "$EM24" "25 emoji: the first 24"
lw_expect_eq "$OUT" "{\"ok\":true,\"name\":\"$EM24\"}" "the reply carries the stored name"
act name "$A" "$(rep "ą😀a" 9)"
lw_expect_eq "$(stored "$A")" "$(rep "ą😀a" 8)" "mixed widths: 27 characters give the first 24"
act name "$A" "  Living   room  "
lw_expect_eq "$(stored "$A")" "Living room" "spaces collapsed and trimmed"
act name "$A" "$(printf 'a\nb\001c')"
lw_expect_eq "$(stored "$A")" "abc" "line breaks and controls dropped"
act name "$A" "x@@Ty"
lw_expect_eq "$(stored "$A")" "x@ @Ty" "no time marker (R39f)"
lw_expect_eq "$(grep -c . "$NAMES")" 1 "still one line"

# --- a name from outside stays one string and one line (R89a) --------------------------------------------
HOSTILE='<b>x</b> "q" \ &amp;'
act name "$A" "$HOSTILE"
lw_expect_eq "$RC" 0 "a hostile name: exit"
printf '%s\n' "$OUT" >"$J"
lw_expect_eq "$(jq '@.ok')" true "a hostile name: ok"
lw_expect_eq "$(jq '@.name')" "$HOSTILE" "the reply holds it as one string"
lw_expect_eq "$(stored "$A")" "$HOSTILE" "and the file the same"
summary
lw_expect_eq "$(dev "$AU" owner)" "$HOSTILE" "the page data hold it as one string"

# --- refusals leave the file as it was --------------------------------------------------------------------
act name "$A" "Kept"
cp "$NAMES" "$T/names.before"
act name de:ad:be:ef:00:01 "Ghost"
lw_expect_eq "$OUT" '{"ok":false,"error":"unknown-device"}' "an unknown device"
lw_expect_eq "$RC" 0 "refusal: exit 0"
cmp -s "$NAMES" "$T/names.before" || lw_fail "an unknown device changed the file"
# every device is gone from the 30 days: the page's list is empty, the stored name stays
pr_at 60 0 0
lw-presence _cache
act name "$A" "Late"
lw_expect_eq "$OUT" '{"ok":false,"error":"unknown-device"}' "a device gone from the 30 days"
cmp -s "$NAMES" "$T/names.before" || lw_fail "a gone device changed the file"
pr_at 12 0 0
lw-presence _cache
for bad in "name" "name zz:aa:aa:00:00:01 x" "name a2:aa:aa:00:00 x" "name a2aaaa000001 x" "name $A a b" "name *:*:*:*:*:* x"; do
    # shellcheck disable=SC2086
    act $bad
    lw_expect_eq "$RC" 2 "bad name call: '$bad'"
done
cmp -s "$NAMES" "$T/names.before" || lw_fail "refused calls changed the file"
# the lock of the bot is held: gives up in time, nothing written
(
    flock -x 7
    : >"$T/holds"
    sleep 4
) 7>/tmp/lw-devnames.lock &
holder=$!
n=0
while [ ! -e "$T/holds" ]; do
    n=$((n + 1))
    [ "$n" -le 5 ] || lw_fail "the test did not get the names lock"
    sleep 1
done
LW_NAMES_WAIT=1 act name "$A" "Locked"
lw_expect_eq "$OUT" '{"ok":false,"error":"busy"}' "the lock held: busy"
cmp -s "$NAMES" "$T/names.before" || lw_fail "a busy lock still changed the file"
wait "$holder"
act name "$A" "Free again"
lw_expect_eq "$(stored "$A")" "Free again" "after the lock is free"
# flash cannot be written: the directory of the store cannot be made, the file is as it was
touch /etc/not-a-directory
LW_NOTIFY_DIR=/etc/not-a-directory/lw-notify act name "$A" "No room"
lw_expect_eq "$OUT" '{"ok":false,"error":"save"}' "a failed write: save"
lw_expect_eq "$(stored "$A")" "Free again" "and the store is as it was"
rm -f /etc/not-a-directory

# --- 64 names (R50a) ---------------------------------------------------------------------------------------
world
mkdir -p /etc/lw-notify
i=1
while [ "$i" -le 64 ]; do
    printf '10:00:00:00:00:%02x\tOld %s\n' "$i" "$i"
    i=$((i + 1))
done >"$NAMES"
lw_expect_eq "$(grep -c . "$NAMES")" 64 "a full store"
act name "$A" "Newest"
lw_expect_eq "$OUT" '{"ok":true,"name":"Newest"}' "a name in a full store"
lw_expect_eq "$(grep -c . "$NAMES")" 64 "still 64 names"
lw_expect_eq "$(tail -n 1 "$NAMES")" "$A${TAB}Newest" "the newest is last"
grep -q 'Old 1$' "$NAMES" && lw_fail "the oldest name stayed"
grep -q 'Old 2$' "$NAMES" || lw_fail "the second oldest went too"
act name 10:00:00:00:00:10 "Elsewhere"
lw_expect_eq "$OUT" '{"ok":false,"error":"unknown-device"}' "a name of a device the page does not know does not push one out"
act name "$A" "Newer"
lw_expect_eq "$(grep -c . "$NAMES")" 64 "a name set again"
grep -q 'Old 2$' "$NAMES" || lw_fail "a name set again pushed another out"

# --- the bot and the page write in turn: one store, the last wins ----------------------------------------
world
# the bot's own call (names.sh as lw-notify has it, with notify.sh'"'"'s two directories)
bot_set() { (set +e; NT_DIR=/etc/lw-notify NT_RUN=/tmp/lw-notify && . /usr/lib/lw/common.sh && . /usr/lib/lw/names.sh && nt_nm_set "$@"); }
bot_set "$A" "Bot name"
lw_expect_eq "$(cat "$NAMES")" "$A${TAB}Bot name" "the bot's name is the page's data"
summary
lw_expect_eq "$(dev "$AU" owner)" "Bot name" "the page shows the bot's name after its next read"
act name "$A" "Page name"
lw_expect_eq "$(cat "$NAMES")" "$A${TAB}Page name" "the page overwrites it"
bot_set "$A" "Bot again"
lw_expect_eq "$(cat "$NAMES")" "$A${TAB}Bot again" "and the bot overwrites that"
act name "$B" "Other"
bot_set "$A" "Bot last"
lw_expect_eq "$(cat "$NAMES")" "$B${TAB}Other
$A${TAB}Bot last" "two devices, the one written last at the end"
# the bot gives up on a lock the page holds
(
    flock -x 7
    : >"$T/holds2"
    sleep 3
) 7>/tmp/lw-devnames.lock &
holder=$!
while [ ! -e "$T/holds2" ]; do sleep 1; done
rc=0
# shellcheck disable=SC2034 # NT_DIR, NT_RUN and LW_NAMES_WAIT are read by names.sh
(set +e; NT_DIR=/etc/lw-notify NT_RUN=/tmp/lw-notify LW_NAMES_WAIT=1 && . /usr/lib/lw/common.sh && . /usr/lib/lw/names.sh && nt_nm_set "$A" "Never") || rc=$?
lw_expect_eq "$rc" 3 "the bot's write waits for the lock and gives up with 3"
wait "$holder"
lw_expect_eq "$(stored "$A")" "Bot last" "and changes nothing"

# --- presence off keeps the names (D404) and takes no new one --------------------------------------------
world
act name "$A" "Kept"
act presence off confirm
lw_expect_eq "$OUT" '{"ok":true,"presence":"off"}' "presence off"
[ ! -e /etc/lw-presence ] || lw_fail "the history is still there"
lw_expect_eq "$(cat "$NAMES")" "$A${TAB}Kept" "the names stay when presence is turned off"
act name "$A" "While off"
lw_expect_eq "$OUT" '{"ok":false,"error":"presence-off"}' "no name while presence is off"
lw_expect_eq "$(cat "$NAMES")" "$A${TAB}Kept" "and the store is as it was"
act presence on
lw_expect_eq "$(cat "$NAMES")" "$A${TAB}Kept" "the names are there when presence is on again"
echo ok

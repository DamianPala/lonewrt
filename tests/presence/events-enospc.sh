# smallfs: 128
# R104w: the file of the alert events changes only by a whole new file, computed in RAM and read back
# before the rename (BusyBox awk can exit 0 after a write error it buffered, R84e): on a file system
# that is really full (/smallfs) a mark as sent, the pruning of the old sent events and the adding of a
# new event leave the file as it was and no temp file; with room they work, and the cap of 50 waiting
# events still drops the oldest.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc
export LW_PRESENCE_FLASH=/smallfs/pres
H=/smallfs/pres

fill() { dd if=/dev/zero of=/smallfs/ballast bs=1k 2>/dev/null || :; }
temps() { ls -A $H | grep -c 'tmp' || :; }
sw() {
    uci set lw_state.settings.alert_arrived="$1"
    uci set lw_state.settings.alert_empty="$2"
    uci commit lw_state
}

pr_setup 1
sw 1 1
lw-presence class "$TV" home
# a guest comes at 10:00 and is there until 14:00: the arrival is an event, the leaving not yet
pr_load <<EOP
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 08:00 4 14:00
on $TV:a 4 08:00 4 14:00
on $GA:a 4 10:00 4 14:00
EOP
lw_expect_eq "$(cut -f2 $H/events)" arrived "the arrival is the one event"
arrival=$(cut -f1 $H/events)

# --- a full file system: a mark as sent changes nothing
fill
before=$(md5sum <$H/events)
lw-presence event-sent "$arrival" 2>/dev/null || :
lw_expect_eq "$(md5sum <$H/events)" "$before" "the events file after a mark that did not fit"
lw_expect_eq "$(temps)" 0 "temp files after the mark"

# --- the leaving comes in while the file system is full: no new event, the file whole
# (the leaving is due at 14:30; an event stays new for an hour, R85c, so the room must come back soon)
pr_load_ram 2>/dev/null <<EOP
up 4 14:00 4 14:45
on $TV:a 4 14:00 4 14:45
EOP
lw_expect_eq "$(md5sum <$H/events)" "$before" "the events file after an event that did not fit"
lw_expect_eq "$(temps)" 0 "temp files after the event"

# --- room again: the same event is made at the next sample, and the mark goes through
rm -f /smallfs/ballast
pr_load_ram <<EOP
up 4 14:45 4 15:00
on $TV:a 4 14:45 4 15:00
EOP
lw_expect_eq "$(cut -f2 $H/events | tr '\n' ' ')" "arrived empty " "both events with room"
lw-presence event-sent "$arrival"
lw_expect_eq "$(grep -c "^$arrival.*sent" $H/events)" 1 "the mark with room"

# --- the pruning of old sent events: nothing changes on a full file system, with room they go
now=$(cat "$T/pr/now")
old=$((now - 5 * 86400))
for i in 1 2 3; do
    printf 'old%s\tarrived\t%s\tsent\t%s\t1\t00:11:22:00:00:09\n' "$i" "$old" "$old" >>$H/events
done
fill
before=$(md5sum <$H/events)
lw-presence flush 2>/dev/null || :
lw_expect_eq "$(md5sum <$H/events)" "$before" "the events file after a prune that did not fit"
lw_expect_eq "$(temps)" 0 "temp files after the prune"
rm -f /smallfs/ballast
lw-presence flush
lw_expect_eq "$(grep -c '^old' $H/events || :)" 0 "the old sent events with room"
lw_expect_eq "$(grep -c . $H/events)" 2 "the other events stay"

# --- the cap of 50 waiting events: the adding that goes over drops the oldest. The functions of the
# script, without its command switch at the end.
sed '/^case ${1:-} in$/,$d' /usr/sbin/lw-presence >"$T/pr-lib.sh"
# shellcheck source=/dev/null
. "$T/pr-lib.sh"
: >$H/events
for i in $(seq 1 50); do
    printf 'fake%02d\tarrived\t%s\tpending\t%s\t1\t00:11:22:00:00:09\n' "$i" "$now" "$now" >>$H/events
done
pr_events_add "$(printf 'fresh\tarrived\t%s\tpending\t%s\t1\t00:11:22:00:00:09' "$now" "$now")"
lw_expect_eq "$(grep -c . $H/events)" 50 "the events after the cap"
lw_expect_eq "$(head -n 1 $H/events | cut -f1)" fake02 "the oldest went"
lw_expect_eq "$(tail -n 1 $H/events | cut -f1)" fresh "the new one stays"
lw_expect_grep "$T/syslog" "lw-presence: more than 50 presence alerts waiting, the oldest were dropped"
lw_expect_eq "$(temps)" 0 "temp files at the end"
echo ok

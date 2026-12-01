# The switch, the sample pass, the writes to flash and the sysupgrade hook (SPEC R78 to R78d, R83,
# R83a, R84, R84c; D222 to D273): on and off, the delete and its interruption, no sample before the
# clock is set, the 6-hour write, a power cut, the clean stop, and the hook that runs before the list
# of kept files is built.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

CRON_LINE='1-59/5 * * * * /usr/sbin/lw-presence sample'
cron_count() { grep -c 'lw-presence sample' /etc/crontabs/root || :; }
# shellcheck disable=SC2012  # the OpenWrt fixture lacks stat, and this reads one known path
mode_of() { ls -ld "$1" | cut -c1-10; }

# the cron line follows the switch: on adds it once, off removes it
pr_setup 0
lw_expect_eq "$(cron_count)" 0 "no cron line with presence 0"
lw-presence on
lw_expect_eq "$(uci -q get lw_state.settings.presence)" 1 "presence is stored as 1"
lw_expect_eq "$(grep 'lw-presence sample' /etc/crontabs/root)" "$CRON_LINE" "the cron line (minute offset 1)"
lw-presence on
lw_expect_eq "$(cron_count)" 1 "on twice leaves one cron line"
lw_expect_eq "$(mode_of /etc/lw-presence)" drwx------ "the flash directory's mode"
lw_expect_eq "$(mode_of /tmp/lw-presence)" drwx------ "the RAM directory's mode"
lw-presence status | grep -q '^presence=on$' || lw_fail "status says on"

# cron lines of other jobs stay
echo '*/5 * * * * /usr/sbin/wwan-recover' >>/etc/crontabs/root
lw-presence cron-sync
lw_expect_eq "$(grep -c wwan-recover /etc/crontabs/root)" 1 "another job's line stays"

# a sample: the stubs' sources, one wifi interface down, one missing, the cable port; the clock is set
pr_ap wlan0 "$GA:1000:50" "$TV:5000:90000"
pr_ap wlan1 @DOWN
printf '3\t00:cc:00:00:00:01\tno\t12.5\n3\t00:cc:00:00:00:02\tyes\t0.0\n4\t00:cc:00:00:00:03\tno\t10.1\n3\t00:cc:00:00:00:04\tno\t310.00\n' >"$T/pr/macs"
cat >"$T/pr/nlbw.json" <<JSON
{"columns":["mac","conns","rx_bytes","rx_pkts","tx_bytes","tx_pkts"],"data":[["00:cc:00:00:00:01",3,100000,7,50,9]]}
JSON
pr_at 0 0 0
lw-presence sample
lw_expect_eq "$(tail -n 1 /tmp/lw-presence/raw)" "$PR_D0 $GA:p 00cc00000001:p $TV:p" \
    "the first sample: wifi, cable (local, other port and old entries left out)"
lw_expect_eq "$(lw-presence cable)" "00:cc:00:00:00:01" "the cable function"
pr_ap wlan0 "$GA:100000:50" "$TV:5100:90300"
printf '{"columns":["mac","conns","rx_bytes","rx_pkts","tx_bytes","tx_pkts"],"data":[["00:cc:00:00:00:01",3,100100,7,50,9]]}\n' >"$T/pr/nlbw.json"
pr_at 0 0 5
lw-presence sample
lw_expect_eq "$(tail -n 1 /tmp/lw-presence/raw)" "$((PR_D0 + 1)) $GA:a 00cc00000001:p $TV:p" \
    "the second: the phone moved more than the floor, the TV and the cable device did not"

# a source that fails: no sample, one syslog line on the change, one when it answers again
: >"$T/syslog"
echo @FAIL >"$T/pr/ap/wlan1.json"
pr_at 0 0 10
lw-presence sample
pr_at 0 0 15
lw-presence sample
lw_expect_eq "$(grep -c 'does not answer' "$T/syslog")" 1 "one syslog line for a failing source"
lw_expect_eq "$(wc -l </tmp/lw-presence/raw | tr -d ' ')" 2 "no sample while a source fails"
# a source that hangs: the pass ends at its time limit, no sample
echo @HANG >"$T/pr/ap/wlan1.json"
pr_at 0 0 17
t0=$(cut -d. -f1 /proc/uptime)
lw-presence sample
t1=$(cut -d. -f1 /proc/uptime)
[ $((t1 - t0)) -le 8 ] || lw_fail "a hanging source held the pass for $((t1 - t0)) s"
lw_expect_eq "$(wc -l </tmp/lw-presence/raw | tr -d ' ')" 2 "no sample while a source hangs"
lw_expect_eq "$(grep -c 'does not answer' "$T/syslog")" 1 "still one syslog line"
rm "$T/pr/ap/wlan1.json"
pr_at 0 0 20
lw-presence sample
lw_expect_eq "$(grep -c 'answer again' "$T/syslog")" 1 "one syslog line when it answers again"
lw_expect_eq "$(wc -l </tmp/lw-presence/raw | tr -d ' ')" 3 "a sample again"
if grep -E '[0-9a-f]{2}:[0-9a-f]{2}:[0-9a-f]{2}:[0-9a-f]{2}' "$T/syslog"; then lw_fail "a MAC in the syslog"; fi
# the sample after a missed one: the old counters do not count (a device is active only against the
# sample just before it)
pr_ap wlan0 "$GA:900000:50" "$TV:5200:90600"
pr_at 0 0 30
lw-presence sample
lw_expect_eq "$(tail -n 1 /tmp/lw-presence/raw)" "$((PR_D0 + 6)) $GA:p 00cc00000001:p $TV:p" \
    "no activity against a sample that is not the one before"

# no sample before the clock is set (R78), and none with presence off
rm /var/state/dnsmasqsec
pr_at 0 0 35
lw-presence sample
lw_expect_eq "$(tail -n 1 /tmp/lw-presence/raw | cut -d' ' -f1)" "$((PR_D0 + 6))" "no sample before the clock is set"
: >/var/state/dnsmasqsec
uci set lw_state.settings.presence=0
uci commit lw_state
pr_at 0 0 40
lw-presence sample
lw_expect_eq "$(tail -n 1 /tmp/lw-presence/raw | cut -d' ' -f1)" "$((PR_D0 + 6))" "no sample with presence off"
uci set lw_state.settings.presence=1
uci commit lw_state

# the write to flash every 6 hours: nothing before, a month file after; the RAM log goes
pr_setup 1
lw-presence on
lw-presence class "$TV" home
pr_ap wlan0 "$TV:100"
i=0
while [ $i -le 70 ]; do
    pr_now $((PR_E0 + 60 + i * 300))
    lw-presence sample
    i=$((i + 1))
done
ls /etc/lw-presence/*.gz >/dev/null 2>&1 && lw_fail "a write to flash before 6 hours"
pr_now $((PR_E0 + 60 + 72 * 300))
lw-presence sample
[ -f /etc/lw-presence/202603.gz ] || lw_fail "no month file after 6 hours"
lw_expect_eq "$(zcat /etc/lw-presence/202603.gz | head -n 3)" "V 1
P $PR_D0 s $TV+
A $PR_D0 s" "the first lines of the month file"
lw_expect_eq "$(zcat /etc/lw-presence/202603.gz | tail -n 1)" "T $((PR_D0 + 72))" "the trailer names the last sample"
[ ! -s /tmp/lw-presence/log.202603 ] || lw_fail "the RAM log kept what is on flash"
lw_expect_eq "$(cat /etc/lw-presence/first)" "$PR_D0" "the first slot is on flash"

# a power cut: what came after the write is lost, what was before stays, and the gap shows
for i in 73 74 75 76; do
    pr_now $((PR_E0 + 60 + i * 300))
    lw-presence sample
done
rm -r /tmp/lw-presence
pr_now $((PR_E0 + 60 + 84 * 300))
lw-presence sample
pr_now $((PR_E0 + 60 + 85 * 300))
# the raw samples of the alert rules come back from flash at the first sample after the cut
lw_expect_eq "$(sed -n 1p /tmp/lw-presence/raw)" "$PR_D0 $TV:p" "the raw samples rebuilt from flash: the first"
lw_expect_eq "$(wc -l </tmp/lw-presence/raw | tr -d ' ')" 73 "the raw samples rebuilt from flash: the 72 written ones (slot 71 was never taken) and the new one"
lw_expect_eq "$(tail -n 2 /tmp/lw-presence/raw | cut -d' ' -f1 | tr '\n' ' ')" "$((PR_D0 + 72)) $((PR_D0 + 84)) " "the raw samples: the cut shows"
lw_expect_eq "$(pr_q gaps)" "" "a gap of under an hour is no gap in the hour list"
lw_expect_eq "$(lw-presence status | tail -n 1 | cut -f2-3)" "$PR_E0	$((PR_E0 + 84 * 300))" "first and newest sample after the cut"
lw_expect_eq "$(pr_q now | head -n 1 | cut -f2)" empty "the state now"

# the clean stop writes everything (R83a): the RAM log goes to the month file, with a trailer
lw-presence stop
lw_expect_eq "$(zcat /etc/lw-presence/202603.gz | tail -n 1)" "T $((PR_D0 + 84))" "the trailer after the stop"
lw_expect_eq "$(zcat /etc/lw-presence/202603.gz | grep -c '^E ')" 1 "the cut left one end-of-run line"
zcat /etc/lw-presence/202603.gz | grep -qx "T $((PR_D0 + 72))" || lw_fail "the write after the cut dropped the end of the slots before it"
# the same state read after a restart of the whole RAM
rm -r /tmp/lw-presence
lw_expect_eq "$(lw-presence status | tail -n 1 | cut -f2-3)" "$PR_E0	$((PR_E0 + 84 * 300))" "the history from flash alone"

# off deletes everything of presence (R84c): history, RAM, class settings, events, the cron line
pr_setup 1
lw-presence on
pr_ap wlan0 "$TV:100"
pr_at 0 0 0
lw-presence sample
lw-presence class "$GA" guest
lw-presence class "$TV" home
mkdir -p /etc/lw-presence
echo "k	arrived	1	pending" >/etc/lw-presence/events
lw-presence flush
[ -f /etc/lw-presence/202603.gz ] || lw_fail "setup: no month file"
lw-presence off
lw_expect_eq "$(uci -q get lw_state.settings.presence)" 0 "presence stored as 0"
lw_expect_eq "$(cron_count)" 0 "no cron line after off"
[ ! -e /etc/lw-presence ] || lw_fail "flash data left after off: $(ls /etc/lw-presence)"
for f in /tmp/lw-presence/*; do
    case $f in */\* | *.lock) ;; *) lw_fail "RAM data left after off: $f" ;; esac
done
[ ! -e /etc/lw-presence.deleting ] || lw_fail "the delete mark stays after a finished delete"
lw_expect_eq "$(uci -q get lw_state.settings.alert_arrived)" 0 "other settings stay"
# a sample with presence off writes nothing
pr_at 0 0 5
lw-presence sample
[ ! -e /etc/lw-presence ] && [ ! -s /tmp/lw-presence/raw ] || lw_fail "a sample after off"

# an off whose switch cannot be stored (another writer holds the state lock, D328) is dropped before
# anything is deleted (R84c): it fails, the switch stays on, the history stays, no mark is left, and the
# next start deletes nothing
pr_setup 1
lw-presence on
pr_ap wlan0 "$TV:100"
pr_at 0 0 0
lw-presence sample
lw-presence flush
LW_STATE_LOCK=/tmp/lw-state.lock
LW_STATE_WAIT=1
export LW_STATE_LOCK LW_STATE_WAIT
( flock -x 4; sleep 3 ) 4>"$LW_STATE_LOCK" &
holder=$!
sleep 1
rc=0
lw-presence off || rc=$?
lw_expect_eq "$rc" 1 "an off that cannot store the switch fails"
wait "$holder"
lw_expect_eq "$(uci -q get lw_state.settings.presence)" 1 "the switch stays on"
[ -f /etc/lw-presence/202603.gz ] || lw_fail "the history was deleted by an off that failed"
[ ! -e /etc/lw-presence.deleting ] || lw_fail "the failed off left its mark"
unset LW_STATE_WAIT
lw-presence start
lw_expect_eq "$(uci -q get lw_state.settings.presence)" 1 "the next start keeps presence on"
[ -f /etc/lw-presence/202603.gz ] || lw_fail "the next start deleted the history"
lw_expect_eq "$(cron_count)" 1 "and the cron line"
# a start that cannot finish an interrupted delete says so, and the mark stays for the next one
: >/etc/lw-presence.deleting
LW_STATE_WAIT=1
export LW_STATE_WAIT
( flock -x 4; sleep 3 ) 4>"$LW_STATE_LOCK" &
holder=$!
sleep 1
rc=0
lw-presence start || rc=$?
lw_expect_eq "$rc" 1 "a start that cannot store the switch fails"
wait "$holder"
[ -e /etc/lw-presence.deleting ] || lw_fail "the mark of an interrupted delete went with a failed start"
[ -f /etc/lw-presence/202603.gz ] || lw_fail "a failed start deleted before the switch was stored"
unset LW_STATE_WAIT LW_STATE_LOCK
rm -f /etc/lw-presence.deleting

# failed off with an already existing marker: the marker is kept (R84c, an earlier confirmed delete still
# has to finish), the switch stays on and the history stays
LW_STATE_LOCK=/tmp/lw-state.lock
LW_STATE_WAIT=1
export LW_STATE_LOCK LW_STATE_WAIT
: >/etc/lw-presence.deleting
( flock -x 4; sleep 3 ) 4>"$LW_STATE_LOCK" &
holder=$!
sleep 1
rc=0
lw-presence off || rc=$?
lw_expect_eq "$rc" 1 "an off that cannot store the switch fails, with a marker already there"
wait "$holder"
[ -e /etc/lw-presence.deleting ] || lw_fail "a failed off removed a marker that was there before it"
[ -f /etc/lw-presence/202603.gz ] || lw_fail "a failed off with an old marker deleted the history"
lw_expect_eq "$(uci -q get lw_state.settings.presence)" 1 "the switch stays on after a failed off with an old marker"
rm -f /etc/lw-presence.deleting

# R84c/D328: only committed off authorizes a wipe. An abandoned UCI delta does not.
unset LW_STATE_WAIT LW_STATE_LOCK
lw-presence start
lw-presence class "$TV" home
uci set lw_state.settings.presence=0
lw-presence start
lw_expect_eq "$(cat /etc/lw-presence/classes)" "$TV home" "startup ignores a staged off"
uci revert lw_state

# A failed RAM wipe is retried by startup and by on, even when there is no legacy marker.
mkdir -p /tmp/rmbin
cat >/tmp/rmbin/rm <<'EOF'
#!/bin/sh
case "$*" in *retry-record*) exit 1 ;; esac
exec /bin/busybox rm "$@"
EOF
chmod +x /tmp/rmbin/rm
: >/tmp/lw-presence/retry-record
rc=0
PATH=/tmp/rmbin:$PATH lw-presence off || rc=$?
lw_expect_eq "$rc" 1 "off fails if a RAM record cannot be removed"
lw_expect_eq "$(uci -q get lw_state.settings.presence)" 0 "committed off authorizes the retry"
[ ! -e /etc/lw-presence.deleting ] || lw_fail "new transactions created a deletion marker"
rc=0
PATH=/tmp/rmbin:$PATH lw-presence start || rc=$?
lw_expect_eq "$rc" 1 "startup retries the wipe"
rc=0
PATH=/tmp/rmbin:$PATH lw-presence on || rc=$?
lw_expect_eq "$rc" 1 "on cannot outrun the wipe"
lw_expect_eq "$(uci -q get lw_state.settings.presence)" 0 "a failed cleanup keeps presence off"
lw-presence on
[ ! -e /tmp/lw-presence/retry-record ] || lw_fail "the retry left a RAM record"
[ ! -e /etc/lw-presence/classes ] || lw_fail "the retry left class settings"

# R84c: the first destructive unlink requires a successful durability barrier.
lw-presence class "$TV" home
cat >/tmp/rmbin/fsync <<'EOF'
#!/bin/sh
case "$*" in /etc/config/lw_state*) exit 1 ;; esac
exec /bin/busybox fsync "$@"
EOF
chmod +x /tmp/rmbin/fsync
rc=0
PATH=/tmp/rmbin:$PATH lw-presence off || rc=$?
lw_expect_eq "$rc" 1 "off fails when it cannot sync the committed switch"
lw_expect_eq "$(cat /etc/lw-presence/classes)" "$TV home" "durability failure leaves classes intact"
lw-presence start
[ ! -e /etc/lw-presence/classes ] || lw_fail "startup did not finish the durable wipe"

# an interrupted delete finishes at the next start (R84c): the mark is there, the data are there
pr_setup 1
lw-presence on
pr_ap wlan0 "$TV:100"
pr_at 0 0 0
lw-presence sample
lw-presence flush
: >/etc/lw-presence.deleting
lw-presence start
lw_expect_eq "$(uci -q get lw_state.settings.presence)" 0 "the interrupted delete turns presence off"
[ ! -e /etc/lw-presence ] || lw_fail "the interrupted delete left $(ls /etc/lw-presence)"
[ ! -e /etc/lw-presence.deleting ] || lw_fail "the mark stays"
lw_expect_eq "$(cron_count)" 0 "and the cron line is gone"
# a delete that never began is not one: no mark, the data stay on start
pr_setup 1
lw-presence on
pr_ap wlan0 "$TV:100"
pr_at 0 0 0
lw-presence sample
lw-presence flush
lw-presence start
[ -f /etc/lw-presence/202603.gz ] || lw_fail "start deleted data without a mark"
lw_expect_eq "$(cron_count)" 1 "start keeps the cron line"

# the init script: start and stop go to the program
lw_expect_eq "$(sh -n /etc/init.d/lw-presence && echo ok)" ok "init script syntax"
pr_now $((PR_E0 + 60 + 300))
lw-presence sample
/etc/init.d/lw-presence stop
lw_expect_eq "$(zcat /etc/lw-presence/202603.gz | tail -n 1)" "T $((PR_D0 + 1))" "the init stop writes the RAM history"

# the sysupgrade hook (R83a): `sysupgrade -l` lists the kept files after running the hook, so the
# newest samples are on flash and in the list, and the flush deletes no file
pr_setup 1
lw-presence on
pr_ap wlan0 "$TV:100"
pr_at 0 0 0
lw-presence sample
pr_at 0 0 5
lw-presence sample
echo old >/etc/lw-presence/202501.gz
[ ! -e /etc/lw-presence/202603.gz ] || lw_fail "setup: the month is already on flash"
sysupgrade -l >"$T/kept" 2>"$T/kept.err" || lw_fail "sysupgrade -l failed: $(cat "$T/kept.err")"
grep -qx /etc/lw-presence/202603.gz "$T/kept" || lw_fail "the month file is not in the kept list: $(cat "$T/kept")"
grep -qx /etc/lw-presence/202501.gz "$T/kept" || lw_fail "the old month file is not in the kept list"
lw_expect_eq "$(zcat /etc/lw-presence/202603.gz | tail -n 1)" "T $((PR_D0 + 1))" "the hook wrote the newest sample first"
[ -f /etc/lw-presence/202501.gz ] || lw_fail "the hook deleted a file"
# the hook with presence never started: no directory, no failure
rm -r /etc/lw-presence /tmp/lw-presence
sysupgrade -l >"$T/kept" 2>&1 || lw_fail "sysupgrade -l failed with no data: $(cat "$T/kept")"

# a read during a history write (R83 read consistency): the write holds the data lock, the read waits
# for it and answers as before; a write that lasts longer than the wait gives "busy" and exit 1
pr_setup 1
lw-presence on
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 2 00:00
on $TV 0 00:00 2 00:00
EOF
pr_at 2 0 0
want=$(pr_q now)
( flock -x 8; sleep 3 ) 8>/tmp/lw-presence/data.lock &
sleep 1
t0=$(cut -d. -f1 /proc/uptime)
got=$(pr_q now)
t1=$(cut -d. -f1 /proc/uptime)
wait
lw_expect_eq "$got" "$want" "a read during a write answers after it"
[ $((t1 - t0)) -ge 1 ] || lw_fail "the read did not wait for the write"
export LW_PRESENCE_READ_WAIT=1
( flock -x 8; sleep 4 ) 8>/tmp/lw-presence/data.lock &
sleep 1
rc=0
pr_q now >/dev/null 2>"$T/busy.err" || rc=$?
wait
unset LW_PRESENCE_READ_WAIT
lw_expect_eq "$rc" 1 "a write that outlasts the wait"
grep -q 'data are busy' "$T/busy.err" || lw_fail "no busy message: $(cat "$T/busy.err")"
lw_expect_eq "$(pr_q now)" "$want" "the read after the write"

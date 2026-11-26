# The cache of the read interface (SPEC R83 read speed, session decision): the class table and the
# checkpoint of pass 2 made from the flushed history, joined with the RAM lines at each read. The
# proof is that every view gives the same output through the cache as one run over the whole stream
# (`lw-presence _direct`), on a history that is partly on flash (two months) and partly in RAM; then
# `query multi`, the key (a missing or stale cache is made again by the read), and the detached build
# that a pass starts without holding its lock.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

colon() { echo "$1" | sed 's/../&:/g; s/:$//'; }
# same VIEW ARGS... : the cache and the whole-stream run print the same
same() {
    _c=$(lw-presence query "$@") || lw_fail "query $* failed"
    _d=$(lw-presence _direct "$@") || lw_fail "_direct $* failed"
    lw_expect_eq "$_c" "$_d" "cache = direct for: $*"
}

pr_setup
mkdir -p /etc/lw-notify
printf '%s\t%s\n' "$(colon "$GB")" "Anna's phone" >/etc/lw-notify/devnames
printf '1900000000 %s 192.168.1.20 tvroom *\n' "$(colon "$TV")" >/tmp/dhcp.leases
lw-presence class "$HUB" home
# on flash: 2026-03-02 to the end of day 32 minus half an hour (the plan's days are 24 h, so after
# the clock change they start at 01:00 local); the power fails on day 10 afternoon to day 11 morning,
# a TV session, a guest stay in March, one across the month change, a short visit, a laptop. The
# write ends in the middle of an hour in which a home device is active both before and after it.
pr_load <<EOF
up 0 00:00 10 12:00
up 11 08:00 32 23:30
on $TV 0 00:00 32 23:30
on $HUB 0 00:00 32 23:30
on $TV:a 3 20:00 3 22:00
on $HUB:a 12 07:00 12 09:00
on $HUB:a 32 23:00 32 23:10
on $GA:a 5 10:00 8 10:00
on $GB 7 12:00 9 12:00
on $GL 20 10:00 22 12:00
on $GC:a 29 10:00 31 11:00
on $GA 31 14:00 31 14:30
EOF
# in RAM: the days after the write, with a new stay that goes on and a home device that is active now
pr_load_ram <<EOF
up 32 23:30 36 00:00
on $TV 32 23:30 36 00:00
on $HUB 32 23:30 36 00:00
on $HUB:a 32 23:40 32 23:50
on $GA:a 34 08:00 35 20:00
on $GB 35 08:00 36 00:00
on $TV:a 35 10:00 35 11:00
on $HUB:a 35 23:00 36 00:00
EOF
pr_at 35 23 55
[ -s /tmp/lw-presence/log.202604 ] || lw_fail "setup: no RAM lines after the write"

# every view, through the cache and over the whole stream
same classes
same classes 0
same classes 3
same calendar
same calendar 2026-03
same calendar 2026-04
same calendar 2026-02
same calendar 2026-03 3
same stays
same stays 30
same stays 2026-03
same stays 2026-04
same hours
same hours 1
same hours 5
same hours 60
same gaps
same gaps 2026-03-10
same gaps 2026-03-10 2026-03-12
same nights
same now
same status
for d in 2026-03-03 2026-03-06 2026-03-10 2026-03-29 2026-04-01 2026-04-03 2026-04-04 2026-04-05 2026-04-06 2026-04-09 2025-12-31; do
    same day "$d"
done
lw-presence query csv stays /tmp/c1.csv >/tmp/c1.out
lw-presence _direct csvstays /tmp/c2.csv >/tmp/c2.out
cmp -s /tmp/c1.csv /tmp/c2.csv || lw_fail "the stays csv differs"
cmp -s /tmp/c1.out /tmp/c2.out || lw_fail "the stays csv report differs"
lw-presence query csv hours /tmp/c1.csv >/tmp/c1.out
lw-presence _direct csvhours /tmp/c2.csv >/tmp/c2.out
cmp -s /tmp/c1.csv /tmp/c2.csv || lw_fail "the hours csv differs"
cmp -s /tmp/c1.out /tmp/c2.out || lw_fail "the hours csv report differs"
lw_expect_eq "$(grep '^2026-04-04,00,' /tmp/c1.csv)" "2026-04-04,00,0.5,0,1" "one home device in the hour the write ends in, counted once"
# the made-up history is not trivial: these views have content
pr_expect_has "$(pr_q stays)" '^S	stay	' "stays"
lw_expect_eq "$(pr_q stays | wc -l | tr -d ' ')" 5 "four stays and a visit (the newest one goes on)"
pr_expect_has "$(pr_q calendar 2026-04)" '^D	2026-04-05	stay$' "a day of the stay in RAM"
pr_expect_has "$(pr_q day 2026-04-05)" "^R	$(colon "$GA")	guest	" "a device row from the RAM stream"
pr_expect_has "$(pr_q day 2026-03-08)" "^R	$(colon "$GA")	guest	" "a device row from the first month on flash"
pr_expect_has "$(pr_q hours 5)" '^H	2026-04-06	' "the hours of the newest day"
pr_expect_has "$(pr_q gaps)" '^G	2026-03-12 12	2026-03-13 07	20$' "the power failure"
pr_expect_has "$(pr_q classes 0)" "^V	$(colon "$GL")	" "a device of the flushed history"
pr_expect_has "$(pr_q now)" '^N	someone	' "someone is there now"

# query multi: the blocks are the single views behind a header line, in the order asked
specs='calendar:2026-03:2 stays:2026-03 gaps:2026-03-01:2026-04-30 now nights classes:0 hours:7 status calendar stays'
lw-presence query multi $specs >"$T/multi.out" || lw_fail "query multi failed"
: >"$T/multi.exp"
for s in $specs; do
    # shellcheck disable=SC2046
    h=$(echo "$s" | tr ':' ' ')
    echo "## $h" >>"$T/multi.exp"
    # shellcheck disable=SC2086
    lw-presence query $h >>"$T/multi.exp"
done
cmp -s "$T/multi.out" "$T/multi.exp" || lw_fail "multi differs from the single views: $(diff "$T/multi.out" "$T/multi.exp" | head -n 10)"
lw_expect_eq "$(grep -c '^## ' "$T/multi.out")" 10 "ten blocks"
lw_expect_eq "$(grep -c '^M	' "$T/multi.out")" 15 "the month lines: two + twelve + one"

# a cold read (no cache) makes it, and gives the same
before=$(pr_q calendar 2026-03; pr_q now)
rm -r /tmp/lw-presence/cache
lw_expect_eq "$(pr_q calendar 2026-03; pr_q now)" "$before" "a read with no cache"
[ -f /tmp/lw-presence/cache/key ] || lw_fail "the read did not make the cache"
# a stale key: more history on flash, a class setting, a month file that changes size
key1=$(cat /tmp/lw-presence/cache/key)
pr_load_ram <<EOF
up 36 00:00 37 00:00
on $TV 36 00:00 37 00:00
on $GC:a 36 08:00 36 20:00
EOF
pr_at 36 23 55
lw-presence flush
same stays
same day 2026-04-07
[ "$(cat /tmp/lw-presence/cache/key)" != "$key1" ] || lw_fail "the key did not change with the history on flash"
pr_expect_has "$(pr_q day 2026-04-07)" "^R	$(colon "$GC")	guest	" "the device that came with the write is in the day"
lw-presence class "$GL" home
pr_expect_has "$(pr_q classes 0)" "^V	$(colon "$GL")	.*	wifi	home	home	" "a class setting changes the table at once"
same classes 0
same calendar 2026-03
# the same view while the cache is made by another process: the reader waits and gets the whole answer
rm -r /tmp/lw-presence/cache
( pr_q now >"$T/p1.out" ) &
( pr_q stays >"$T/p2.out" ) &
( pr_q calendar 2026-04 >"$T/p3.out" ) &
wait
lw_expect_eq "$(cat "$T/p1.out")" "$(pr_q now)" "parallel reads on a cold cache: now"
lw_expect_eq "$(cat "$T/p2.out")" "$(pr_q stays)" "parallel reads on a cold cache: stays"
lw_expect_eq "$(cat "$T/p3.out")" "$(pr_q calendar 2026-04)" "parallel reads on a cold cache: calendar"

# the pass that does the 6-hour write starts the build detached: it ends at once, holds no lock of its
# own after it, and the next read gets the data (the stub of nice waits before it runs the build)
pr_ap wlan0 "$TV:100" "$GA:100"
printf '1\n' >/tmp/lw-presence/flushed.at
echo 4 >"$T/pr/nice-delay"
export LW_PRESENCE_CACHE_FG=
pr_at 37 0 0
t0=$(cut -d. -f1 /proc/uptime)
lw-presence sample
t1=$(cut -d. -f1 /proc/uptime)
rm "$T/pr/nice-delay"
export LW_PRESENCE_CACHE_FG=1
[ $((t1 - t0)) -le 3 ] || lw_fail "the pass waited $((t1 - t0)) s for the build"
( flock -n 9 ) 9>/tmp/lw-presence/pass.lock || lw_fail "the detached build holds the lock of the pass"
lw_expect_eq "$(zcat /etc/lw-presence/202604.gz | tail -n 1)" "T $(pr_s 37 0 0)" "the pass made the write"
lw_expect_eq "$(lw-presence status | tail -n 1 | cut -f3)" "$(($(pr_s 37 0 0) * 300))" "a read right after it sees the new sample"
same status
same day 2026-04-07
sleep 5   # the detached child ends before the next scenario
[ -f /tmp/lw-presence/cache/key ] || lw_fail "no cache after the detached build"

# off removes the cache with the rest
lw-presence off
[ ! -e /tmp/lw-presence/cache ] || lw_fail "the cache stays after off"

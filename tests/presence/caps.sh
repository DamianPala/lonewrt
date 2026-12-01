# Limits of the stored history and of the CSV files (SPEC R83b, R86e, R83e): 365 days, 1 MB with the
# oldest month first, the hook deleting nothing, the CSV columns and their size cap.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

# one sample makes the month file; the clock is 2026-03-02
start() {
    pr_setup 1
    lw-presence on
    lw-presence class "$TV" home
    pr_load <<EOF
up 0 00:00 0 01:00
on $TV 0 00:00 0 01:00
EOF
    pr_at 0 1 0
}
files() { ls /etc/lw-presence | sed -n 's/^\([0-9]\{6\}\)\.gz$/\1/p' | tr '\n' ' '; }
bigfile() { head -c "$2" /dev/urandom >"/etc/lw-presence/$1.gz"; }

# 365 days (R83b): a month whose last day is more than 365 days old goes, at the flush
start
for m in 202401 202502 202503 202602; do echo old >"/etc/lw-presence/$m.gz"; done
lw-presence flush --hook
lw_expect_eq "$(files)" "202401 202502 202503 202602 202603 " "the hook's write deletes nothing"
lw-presence flush
lw_expect_eq "$(files)" "202503 202602 202603 " "the months older than 365 days are deleted by the ordinary write"

# 1 MB (R83b): the oldest month goes first, the newest month is never deleted
start
for m in 202511 202512 202601 202602; do bigfile "$m" 300000; done
lw-presence flush --hook
lw_expect_eq "$(files)" "202511 202512 202601 202602 202603 " "the hook's write deletes nothing for the cap either"
lw-presence flush
lw_expect_eq "$(files)" "202512 202601 202602 202603 " "above 1 048 576 bytes the oldest month goes"
total=$(ls -ln /etc/lw-presence | awk '$1 != "total" { s += $5 } END { print s }')
[ "$total" -le 1048576 ] || lw_fail "the history is $total bytes after the cap"
start
bigfile 202602 1100000
lw-presence flush
lw_expect_eq "$(files)" "202603 " "a lone old month over the cap goes, the current month is never deleted"

# R83b/R83e: an interrupted write must neither count against history nor survive startup.
start
printf 'V 1\nT %s\n' "$(pr_s -5 0 0)" | gzip > /etc/lw-presence/202602.gz
published=$(wc -c /etc/lw-presence/* | awk 'END { print $1 }')
export LW_PRESENCE_HIST_CAP=$((published + 256))
dd if=/dev/zero of=/etc/lw-presence/devices.tmp.4242 bs=1024 count=1 2>/dev/null
lw-presence flush
lw_expect_eq "$(files)" "202602 202603 " "unpublished scratch cannot evict a month"
rm -rf /tmp/lw-presence
lw-presence start
[ ! -e /etc/lw-presence/devices.tmp.4242 ] || lw_fail "startup left interrupted flash scratch"
unset LW_PRESENCE_HIST_CAP

# the CSV files (R86e): the columns, the stays oldest first, an ongoing stay with no end
pr_setup 1
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 11 00:00
on $TV 0 00:00 11 00:00
on $GA:a 2 10:00 3 10:00
on $GB:a 5 10:00 7 10:00
on $GB 5 10:00 7 10:00
on $GC 5 11:00 6 11:00
on $GA:a 9 10:00 11 00:00
EOF
pr_at 10 12 0
pr_q csv stays /tmp/stays.csv >"$T/f.out"
lw_expect_eq "$(cat /tmp/stays.csv)" "start,end,nights,devices
2026-03-04 10:00,2026-03-05 09:55,1,1
2026-03-07 10:00,2026-03-09 09:55,2,2
2026-03-11 10:00,,1,1" "the stays file"
lw_expect_eq "$(cat "$T/f.out")" "F	stays	$(wc -c </tmp/stays.csv | tr -d ' ')	2026-03-04	0" "the report line: nothing left out"

# the size cap: the newest lines that fit, the header always, and the first date they start with
export LW_PRESENCE_CSV_CAP=70
pr_q csv stays /tmp/stays.csv >"$T/f.out"
lw_expect_eq "$(cat /tmp/stays.csv)" "start,end,nights,devices
2026-03-11 10:00,,1,1" "the newest line that fits"
lw_expect_eq "$(cut -f1,4,5 "$T/f.out")" "F	2026-03-11	1" "the first date kept and the flag"
[ "$(wc -c </tmp/stays.csv)" -le 70 ] || lw_fail "the stays file passes the cap"
unset LW_PRESENCE_CSV_CAP

# the hours file: a level word per hour, the counts, no data empty
pr_setup 1
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 07:00
up 0 08:00 0 10:00
on $TV 0 00:00 0 10:00
on $TV:a 0 05:00 0 05:15
on $GA 0 06:00 0 06:30
on $GB:a 0 08:00 0 08:55
on $GB:a 0 09:00 0 10:00
EOF
pr_at 0 10 0
pr_q csv hours /tmp/hours.csv >"$T/f.out"
lw_expect_eq "$(sed -n '1p;6,10p;11,12p' /tmp/hours.csv)" "date,hour,level,guest_devices,home_devices_active
2026-03-02,04,empty,0,0
2026-03-02,05,0.25,0,1
2026-03-02,06,quiet,1,0
2026-03-02,07,nodata,,
2026-03-02,08,1,1,0
2026-03-02,09,1,1,0" "the hours file"
lw_expect_eq "$(grep -c . /tmp/hours.csv)" 11 "one line per hour from the first sample to the newest, and the header"
lw_expect_eq "$(cut -f1-2 "$T/f.out")" "F	hours" "the report line"
# a home device still active in the newest sample counts in its hours; a csv needs a path
pr_setup 1
lw-presence class "$TV" home
printf '%s\n' "up 0 00:00 0 02:00" "on $TV:a 0 00:00 0 02:00" | pr_load
pr_at 0 2 0
pr_q csv hours /tmp/hours.csv >/dev/null
lw_expect_eq "$(sed -n 3p /tmp/hours.csv)" "2026-03-02,01,1,0,1" "a home device active up to the newest sample"
rc=0
pr_q csv stays >/dev/null 2>&1 || rc=$?
lw_expect_eq "$rc" 2 "csv without a path"
# no data: the header only
pr_setup 1
pr_q csv hours /tmp/hours.csv >"$T/f.out"
lw_expect_eq "$(cat /tmp/hours.csv)" "date,hour,level,guest_devices,home_devices_active" "no history: the header"
# no name or MAC in either file
if grep -Eiq '[0-9a-f]{2}:[0-9a-f]{2}:[0-9a-f]{2}|tvroom' /tmp/stays.csv /tmp/hours.csv; then lw_fail "a MAC or a name in the CSV"; fi

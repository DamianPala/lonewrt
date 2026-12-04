#!/usr/bin/env bash
# The silent overlay guard (R104 to R104q) on the real image: lw-siglog ends with lw-space, which frees
# space in the order of the rules and says so in one syslog line. On x86 the overlay is ext4, not
# UBIFS, so the logic and the order are proven here, not the UBIFS accounting of freed space; and ext4
# keeps 5 % of its blocks for root, so `df` shows 0 free well before the file system is physically
# full. Part 2 therefore judges the physical limit by whether a write works, not by `df`.
#   1. plant a log piece, a rotated log, 20 SMS dumps, presence months, counters and a snapshot; fill
#      the overlay with a ballast until `df` shows under 768 KiB; run lw-siglog: the rotated log is
#      archived as a piece first, free space is back at 1 024 KiB or more, the one lw-space line names
#      the pieces, then the SMS dumps, then presence months, the settings (`uci export`) are
#      unchanged, SSH answers
#   2. plant again and fill the overlay until dd fails (ENOSPC); run lw-siglog: level 2 empties the
#      log in place and removes the old counters, a write works again (also the temp file and rename
#      that wwan-recover saves its state with), the settings are unchanged, SSH answers
# shellcheck disable=SC2016,SC2119 # guest scripts expand in the guest; helper args are optional
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

vm_init
vm_start
must "guest boots" vm_wait_ready
must "the clock says 2026-12-04" vm_sh "date -s '2026-12-04 12:00:00' >/dev/null"
gcheck "the guard is in the image and lw-siglog calls it" \
    'test -x /usr/sbin/lw-space && test -f /usr/lib/lw/space.sh && grep -q /usr/sbin/lw-space /usr/sbin/lw-siglog'
gcheck "no crontab line of its own (it runs at the end of lw-siglog)" \
    '! grep -q lw-space /etc/crontabs/root && grep -q lw-siglog /etc/crontabs/root'
uci_before=$(uci_export_normalized)

# the free KiB of the overlay as the guard reads them (a guest command, expanded in the guest)
AVAIL='df -k /overlay | awk "NR > 1 { v = \$(NF - 2) } END { print v }"'

plant1='
mkdir -p /root/sms-archive /etc/lw-presence /etc/nlbwmon
head -c 102400 /dev/zero | tr "\0" L >/root/openwrt.log.old
mkdir -p /root/log
rm -f /root/log/*
head -c 102400 /dev/zero | tr "\0" Z >/root/log/log-000001.gz
rm -f /root/sms-archive/*.json
i=1
while [ $i -le 20 ]; do
    f=/root/sms-archive/dump-$i.json
    head -c 16384 /dev/zero | tr "\0" S >$f
    touch -d "2026-11-$(printf %02d $i) 12:00:00" $f
    i=$((i + 1))
done
for m in 202501 202502 202503 202504 202505 202506; do head -c 102400 /dev/zero | tr "\0" P >/etc/lw-presence/$m.gz; done
echo current | gzip >/etc/lw-presence/202612.gz
for d in 20250101 20250201 20250301 20250401; do head -c 102400 /dev/zero | tr "\0" N >/etc/nlbwmon/$d.db.gz; done
echo current >/etc/nlbwmon/20261201.db.gz
head -c 102400 /dev/zero | tr "\0" R >/root/wwan-recover-snapshot.txt.old
sync'

# part 2 starts from what part 1 left: one old month, four old counters, a snapshot, a log of 200 KB (under
# the 256 KB of log_size, so logread does not rotate it and no rotated log is there to archive, R29c)
plant2='
rm -f /root/sms-archive/*.json /etc/lw-presence/2025*.gz /etc/nlbwmon/2025*.db.gz
head -c 102400 /dev/zero | tr "\0" P >/etc/lw-presence/202501.gz
for d in 20250101 20250201 20250301 20250401; do head -c 102400 /dev/zero | tr "\0" N >/etc/nlbwmon/$d.db.gz; done
head -c 102400 /dev/zero | tr "\0" R >/root/wwan-recover-snapshot.txt.old
: >/root/openwrt.log
head -c 204800 /dev/zero | tr "\0" G >>/root/openwrt.log
sync'

# --- 1: under 768 KiB, level 1 until 1 024 KiB
must "plant what the guard may remove" vm_sh "$plant1" 120
# under 600 KiB: the pieces (about 104 KiB) and the 15 SMS dumps (240 KiB) then free at most about 945 KiB,
# so the guard must reach the presence step to get to 1 024 KiB; over 350 KiB, so it needs at most 4 of the 6
# old months of 100 KiB and 202506 stays
must "fill the overlay until under 600 KiB free" vm_sh \
    "a=\$($AVAIL); dd if=/dev/zero of=/root/ballast bs=1k count=\$((a - 450)) 2>/dev/null; sync
     a=\$($AVAIL); echo \"free \$a KiB\"; [ \$a -lt 600 ] && [ \$a -gt 350 ]" 180
must "lw-siglog runs" vm_sh 'lw-siglog' 150
gnote 'logread -e lw-space'
gcheck "free space is back at 1 024 KiB or more" "a=\$($AVAIL); echo \"free \$a KiB\"; [ \$a -ge 1024 ]"
gcheck "one line: the log pieces (the planted one, and the archived rotated log if it was still there), then the SMS dumps, then presence months, in that order" \
    'logread -e lw-space | grep -E "lw-space: overlay low \([0-9]+ KiB free\), removed pieces=[12] sms=15 presence=[0-9]{6}(,[0-9]{6})*, now [0-9]+ KiB free$"'
gcheck "no rotated log and no piece is left, the 5 newest SMS dumps stay" \
    '[ ! -e /root/openwrt.log.old ] && ! ls /root/log/log-*.gz >/dev/null 2>&1 && [ "$(ls /root/sms-archive/*.json | wc -l)" = 5 ] && [ -e /root/sms-archive/dump-20.json ] && [ ! -e /root/sms-archive/dump-15.json ]'
gcheck "the oldest presence month went first; the current month and the newest stay" \
    '[ ! -e /etc/lw-presence/202501.gz ] && [ -e /etc/lw-presence/202612.gz ] && [ -e /etc/lw-presence/202506.gz ]'
gcheck "the counters, the snapshot and the active log were not touched at level 1" \
    '[ -s /root/wwan-recover-snapshot.txt.old ] && [ -e /etc/nlbwmon/20250101.db.gz ] && [ -s /root/openwrt.log ]'
check "the settings are unchanged (uci export)" bash -c '[ "$1" = "$2" ]' _ "$uci_before" "$(uci_export_normalized)"
check "SSH answers on LAN" vm_py banner --run "$RUN"
vm_sh 'rm -f /root/ballast' >/dev/null

# --- 2: the overlay physically full
must "plant what level 2 removes" vm_sh "$plant2" 120
must "fill the overlay until dd fails" vm_sh 'dd if=/dev/zero of=/root/ballast bs=4k 2>/dev/null; sync; echo filled' 300
gcheck "a write fails (ENOSPC)" '! dd if=/dev/zero of=/root/probe bs=1k count=300 2>/dev/null; rm -f /root/probe; true'
must "lw-siglog runs on a full overlay" vm_sh 'lw-siglog' 150
gnote 'logread -e lw-space'
gcheck "level 2 ran: the log, then the counters" \
    'logread -e lw-space | grep -E "lw-space: overlay low .*removed presence=[0-9]{6} log nlbwmon=[1-4]( snapshot\.old)?, now" | grep -q .'
gcheck "the oldest counters went, the current counters and the current month stay" \
    '[ ! -e /etc/nlbwmon/20250101.db.gz ] && [ -e /etc/nlbwmon/20261201.db.gz ] && [ -e /etc/lw-presence/202612.gz ]'
gcheck "the active log was emptied in place and logread still writes to it" \
    '[ "$(wc -c </root/openwrt.log)" -lt 200000 ] && logger -t lwvm-after "after the guard" && sleep 2 && grep -q "after the guard" /root/openwrt.log'
gcheck "a write works again" 'dd if=/dev/zero of=/root/probe bs=1k count=300 2>/dev/null && rm -f /root/probe'
gcheck "the state of wwan-recover can be saved (temp file and rename), no temp file stays" \
    '. /usr/lib/lw/common.sh; echo state | lw_write_atomic /etc/lw-space-probe && [ "$(cat /etc/lw-space-probe)" = state ] && rm -f /etc/lw-space-probe; ! ls /etc | grep -q "lw-space-probe"'
check "the settings are unchanged after level 2 (uci export)" bash -c '[ "$1" = "$2" ]' _ "$uci_before" "$(uci_export_normalized)"
check "SSH answers on LAN" vm_py banner --run "$RUN"
vm_sh 'rm -f /root/ballast /root/probe' >/dev/null

finish

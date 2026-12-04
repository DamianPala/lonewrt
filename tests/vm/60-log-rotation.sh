#!/usr/bin/env bash
# Persistent log with rotation and archive (R29, R104o): syslog goes to /root/openwrt.log, which logread
# turns into openwrt.log.old at 256 KB (log_size 256), and lw-space turns each rotated file into one gzip
# piece in /root/log/. The log is flooded with 6400 lines of about 200 bytes (1.3 MB) through logger, in
# chunks of 800 lines (under the limit, so a chunk rotates at most once); lw-space runs after each chunk,
# as the end of lw-siglog does every 5 minutes. The pieces and the live log together hold every line, once
# and in order, and all of it survives a reboot.
# shellcheck disable=SC2016,SC2119 # guest scripts expand in the guest; helper args are optional
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

LIMIT=262144
CHUNK=800
CHUNKS=8
LINES=$((CHUNK * CHUNKS))

# the guest command: the numbers of the flood lines in the history (pieces in order, then the live log),
# which must be 0 to LINES - 1 once each and in order
HISTORY="zcat /root/log/log-*.gz | cat - /root/openwrt.log |
    sed -n 's/.*lwvm-flood: lwvm-flood \\([0-9]*\\) .*/\\1/p' |
    awk '\$1 != NR - 1 { bad = 1 } END { print NR \" lines\"; exit (NR != $LINES || bad) }'"

vm_init
vm_start
must "guest boots" vm_wait_ready
gcheck "logread writes /root/openwrt.log with a 256 KB limit" \
    'ps w | grep "[l]ogread -f -F"; ps w | grep -q "[l]ogread -f -F /root/openwrt.log .*-S 256"'

c=0
while [ "$c" -lt "$CHUNKS" ]; do
    first=$((c * CHUNK))
    last=$((first + CHUNK - 1))
    must "flood syslog with lines $first to $last" vm_sh \
        "pad=\$(printf '%0180d' 0); i=$first
         while [ \$i -le $last ]; do echo \"lwvm-flood \$i \$pad\"; i=\$((i + 1)); done |
             logger -t lwvm-flood" 120
    check "line $last reaches the persistent log within 60 s" \
        vm_wait_for "grep -q 'lwvm-flood $last ' /root/openwrt.log /root/openwrt.log.old" 60
    must "lw-space archives what rotated" vm_sh 'lw-space' 60
    c=$((c + 1))
done
gnote 'ls -l /root/openwrt.log* /root/log/'
gcheck "rotated: at least 4 gzip pieces in /root/log/, no rotated file left, no temp file" \
    'n=$(ls /root/log/log-[0-9][0-9][0-9][0-9][0-9][0-9].gz | wc -l)
     echo "$n pieces"; [ "$n" -ge 4 ] && [ ! -e /root/openwrt.log.old ] && [ ! -e /root/openwrt.log.old.arch ] && ! ls /root/log | grep -q tmp'
gcheck "every piece holds a log of 256 KB, and openwrt.log is below it" \
    "for f in /root/log/log-*.gz; do s=\$(zcat \$f | wc -c); echo \"\$f \$s\"
         [ \$s -ge $LIMIT ] && [ \$s -le $((LIMIT + 4096)) ] || exit 1; done
     [ \$(wc -c </root/openwrt.log) -le $((LIMIT + 4096)) ]"
gcheck "zcat of the pieces and the live log: all $LINES flood lines, once each, in order" "$HISTORY"

must "reboot" vm_reboot
gcheck "the pieces survive the reboot and the history is the same" \
    "[ \$(ls /root/log/log-*.gz | wc -l) -ge 4 ] && $HISTORY"
gcheck "the new boot appends to openwrt.log" 'tail -n 5 /root/openwrt.log | grep -qv lwvm-flood'

finish

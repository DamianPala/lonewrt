# smallfs: 64
# R104s: when the write of the device names to a full overlay fails, the next try waits an hour (in
# RAM): until then no `nlbw` call and no write, however many passes come; a stop of the service
# ("force") still tries at once; a write that went through ends the wait.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
lw_setup
export LW_NOTIFY_DIR=/smallfs/notify LW_NOTIFY_CLOCK="$T/uptime" LW_NOTIFY_WALL="$T/wall" \
    LW_NOTIFY_NAMES_BACKOFF=3600
# shellcheck source=src/files/usr/lib/lw/common.sh
. /usr/lib/lw/common.sh
# shellcheck source=src/files/usr/lib/lw/notify.sh
. /usr/lib/lw/notify.sh
# shellcheck source=src/files/usr/lib/lw/devices.sh
. /usr/lib/lw/devices.sh

mkdir -p /smallfs/notify "$NT_RUN" "$T/bin" /var/state
echo synced >/var/state/dnsmasqsec
date -u -d '2026-12-04 10:00:00' +%s >"$T/wall"
# nlbw answers nothing and counts the calls: every call is a due write that was not held back
printf '#!/bin/sh\necho call >>%s/nlbw-calls\nexit 1\n' "$T" >"$T/bin/nlbw"
chmod 755 "$T/bin/nlbw"
PATH=$T/bin:$PATH
calls() { if [ -f "$T/nlbw-calls" ]; then wc -l <"$T/nlbw-calls" | tr -d ' '; else echo 0; fi; }
temps() { find /smallfs -name '*.tmp.*' | wc -l | tr -d ' '; }

echo 'aa:bb:cc:00:00:01 Anna-iPhone' >"$NT_NAMES"
: >"$NT_RUN/names_dirty"
dd if=/dev/zero of=/smallfs/ballast bs=1k 2>/dev/null || :

rc=0
nt_names_save 2>/dev/null || rc=$?
lw_expect_eq "$rc" 1 "the write on a full overlay fails"
lw_expect_eq "$(calls)" 1 "nlbw calls of the first try"
[ -f "$NT_RUN/names_dirty" ] || lw_fail "the list is no longer marked as changed"
[ -f "$NT_RUN/names_backoff" ] || lw_fail "no wait after the failure"
[ ! -e "$NT_NAMES_FLASH" ] || lw_fail "a names file on a full overlay"

# 200 passes of 15 s, 50 minutes: nothing is tried
i=0
while [ "$i" -lt 200 ]; do
    lw_uptime_add 15
    nt_names_save || lw_fail "a pass in the wait returned an error"
    nt_names_save read || lw_fail "a pass in the wait (read) returned an error"
    i=$((i + 1))
done
lw_expect_eq "$(calls)" 1 "nlbw calls in 50 minutes"
lw_expect_eq "$(temps)" 0 "temp files"

# an hour after the failure it tries once more, and fails the same way
lw_uptime_add 700
rc=0
nt_names_save 2>/dev/null || rc=$?
lw_expect_eq "$rc" 1 "the try after the wait"
lw_expect_eq "$(calls)" 2 "nlbw calls after the wait"
lw_uptime_add 60
nt_names_save || lw_fail "a pass in the second wait returned an error"
lw_expect_eq "$(calls)" 2 "nlbw calls in the second wait"

# space comes back: the wait still holds, a stop of the service writes at once
rm -f /smallfs/ballast
nt_names_save
[ ! -e "$NT_NAMES_FLASH" ] || lw_fail "written within the wait"
nt_names_save force || lw_fail "the write on a stop failed"
lw_expect_eq "$(tail -n +2 "$NT_NAMES_FLASH")" 'aa:bb:cc:00:00:01 Anna-iPhone' "names on flash after the stop"
[ ! -e "$NT_RUN/names_dirty" ] || lw_fail "still marked as changed after a good write"
[ ! -e "$NT_RUN/names_backoff" ] || lw_fail "the wait outlived a good write"

# no wait now: the next change is written when it is due, a day after the last write
echo 'aa:bb:cc:00:00:02 Ben-laptop' >>"$NT_NAMES"
: >"$NT_RUN/names_dirty"
date -u -d '2026-12-05 11:00:00' +%s >"$T/wall"
nt_names_save read
lw_expect_eq "$(tail -n +2 "$NT_NAMES_FLASH" | wc -l | tr -d ' ')" 2 "names on flash after the next change"
echo ok

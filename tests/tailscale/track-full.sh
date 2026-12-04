# smallfs: 64
# R104u: ts_track removes the old flags of a sign-in before it writes the new one, so the messages of
# the new round are due even while the flag cannot be written; a write that fails is not tried again
# for an hour (RAM): a full overlay costs no `rm` of the records and no `sync` at every pass of the
# service. The retry after the wait removes nothing, so a message the bot marked in the wait is not due
# again. The records live on the real small file system (R104k).
# shellcheck source=tests/tailscale/ts.inc
. /fw/tests/tailscale/ts.inc
ts_setup
export LW_TS_DIR=/smallfs/ts LW_TS_TRACK_BACKOFF=3600
SENT=/smallfs/ts/lw-sent
mkdir -p "$SENT" "$T/bin"
# a `sync` that counts: the service calls it after every record it writes
printf '#!/bin/sh\necho sync >>%s/sync-calls\n' "$T" >"$T/bin/sync"
chmod 755 "$T/bin/sync"
PATH=$T/bin:$PATH
export PATH
syncs() { if [ -f "$T/sync-calls" ]; then wc -l <"$T/sync-calls" | tr -d ' '; else echo 0; fi; }
temps() { find /smallfs -name '*.tmp.*' | wc -l | tr -d ' '; }

# the records of an earlier sign-in, which ended; the old flags are links of one file, so removing
# them gives no room back and the write of the new flag fails as on a full overlay
echo out >"$SENT/signin"
echo sent >/smallfs/old-flag
for f in added route expired; do ln /smallfs/old-flag "$SENT/$f"; done
dd if=/dev/zero of=/smallfs/ballast bs=1k 2>/dev/null || :

# the router is added again, and the flash is full
ts_added $((BASE + 100 * 86400))
ts_once 2>/dev/null
lw_expect_eq "$(cat "$SENT/signin")" out "the sign-in flag on a full overlay"
for f in added route expired; do
    [ ! -e "$SENT/$f" ] || lw_fail "the old flag $f is still there"
done
lw_expect_eq "$(lw-tailscale due | tr '\n' ' ')" "added " "the added message is due while the flag cannot be written"
lw_expect_eq "$(temps)" 0 "temp files"
[ -e /tmp/lw-tailscale/track-fail ] || lw_fail "no wait after the failed write"
before=$(syncs)
fail_at=$(cat /tmp/lw-tailscale/track-fail)

# 100 passes of 30 s, 50 minutes: no write, no sync, the old flags stay
i=0
while [ "$i" -lt 100 ]; do
    lw_uptime_add 30
    ts_once 2>/dev/null
    i=$((i + 1))
done
lw_expect_eq "$(syncs)" "$before" "sync calls in the wait"
lw_expect_eq "$(cat /tmp/lw-tailscale/track-fail)" "$fail_at" "the wait was not extended by the passes"

# after the wait the write is tried once more, and fails again
lw_uptime_add 700
ts_once 2>/dev/null
[ "$(cat /tmp/lw-tailscale/track-fail)" != "$fail_at" ] || lw_fail "no new try after the wait"

# space comes back and the bot marks the added message in the wait; the retry writes the flag and
# removes nothing, so the message is not due a second time
rm -f /smallfs/ballast
lw-tailscale mark added
lw_uptime_add 60
ts_once
lw_expect_eq "$(cat "$SENT/signin")" out "the flag within the wait"
lw_uptime_add 3600
ts_once
lw_expect_eq "$(cat "$SENT/signin")" in "the flag after the wait"
lw_expect_eq "$(cat "$SENT/added")" sent "the mark of the wait"
[ ! -e /tmp/lw-tailscale/track-fail ] || lw_fail "the wait outlived the write"
lw_expect_eq "$(lw-tailscale due | tr '\n' ' ')" "" "nothing due after the retry"

# the end of a sign-in: the new flag, then the old one goes
echo sent >"$SENT/expired"
ts_backend NeedsLogin
ts_once
lw_expect_eq "$(cat "$SENT/signin")" out "the flag when the sign-in ended"
[ ! -e "$SENT/expired" ] || lw_fail "the expired flag is still there after the new one was written"
echo ok

# R14h, R110d: the watcher's mark of a 4G loss for LuCI, /var/run/lw-linkwatch/lost, one line `EPOCH NTP UPTIME`
# (the wall time it found the loss, 1 when NTP had set the clock, the uptime second). An IPv4-only session
# is marked at the loss; a session with an IPv6 call only once IPv6 is lost too (a family result `none` of
# this loss, at the latest at the escalation, R49d). The mark goes when the session is healthy again or the
# incident ends with IPv6 kept (a restore in place is healthy again), stays across a respawn like
# `escalated`, is replaced in one step and is not made in automatic mode (EDGE).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/linkwatch/helpers.inc
. /fw/tests/linkwatch/helpers.inc
MARK=/var/run/lw-linkwatch/lost
SID=17/3203210528
W=1800000000
export LW_LINK_WALL=$T/wall

wall() { echo "$1" >"$T/wall"; }
ntp_on() { mkdir -p /var/state && echo synced >/var/state/dnsmasqsec; }
ntp_off() { rm -f /var/state/dnsmasqsec; }
mark() { cat "$MARK" 2>/dev/null || echo none; }
# at_nap N: the mark as the N-th nap sees it, in $T/seen.N (hooks stack, each one counts the naps itself)
at_nap() {
    [ -x "$T/on-sleep" ] || printf '#!/bin/sh\nn=$(cat /lwtest/naps 2>/dev/null || echo 0)\nn=$((n + 1))\necho $n >/lwtest/naps\n' >"$T/on-sleep"
    printf '[ "$n" != %s ] || { %s; }\n' "$1" "$2" >>"$T/on-sleep"
    chmod +x "$T/on-sleep"
}
see() { at_nap "$1" "cat $MARK >/lwtest/seen.$1 2>/dev/null || echo none >/lwtest/seen.$1; ls $MARK.* >/lwtest/tmp.$1 2>/dev/null || :"; }
seen() { cat "$T/seen.$1"; }
setup() {
    lk_setup
    rm -f "$T/on-sleep" "$T/naps" "$T"/seen.* "$T"/tmp.* /tmp/lw-edge
    wall $W
    ntp_on
}

# an IPv4-only session that cannot be restored: marked at the loss, before the first nap, with the
# wall time, the NTP flag and the uptime second; the mark stays through the escalation
setup
lk_lost
echo '"Call failed"' >"$T/uqmi/q-start"
see 1
see 5
lw-linkwatch once
lw_expect_eq "$(seen 1)" "$W 1 1000" "mark at the loss, IPv4-only session"
lw_expect_eq "$(seen 5)" "$W 1 1000" "mark kept while the restore fails"
lw_expect_eq "$(cat "$T/tmp.1")" "" "leftover temp files of the replace"
lw_expect_eq "$(mark)" "$W 1 1000" "mark after the escalation"
lw_expect_eq "$(grep -c '^ifup wwan$' "$EVENTS")" 1 "ifup wwan events"
lw_expect_eq "$(ls -A /var/run/lw-linkwatch | grep -c '^lost')" 1 "files of the mark"

# the flag says whether NTP had set the clock when the loss was found
setup
ntp_off
lk_lost
echo '"Call failed"' >"$T/uqmi/q-start"
lw-linkwatch once
lw_expect_eq "$(mark)" "$W 0 1000" "mark before NTP"

# a respawn of the watcher while the session stays lost: the mark stays as it was (the new process
# makes no new incident, like `escalated`), whatever the wall clock says now
setup
lk_lost
echo '"Call failed"' >"$T/uqmi/q-start"
lw-linkwatch once
wall $((W + 90))
: >"$CALLS"
lw-linkwatch once
lw-linkwatch once
lw_expect_eq "$(mark)" "$W 1 1000" "mark after a respawn of the watcher"

# healthy again: the mark goes with `escalated`
lk_healthy
lw-linkwatch once
lw_expect_eq "$(mark)" none "mark after the session is healthy"
[ ! -e /var/run/lw-linkwatch/escalated ] || lw_fail "escalated stayed"

# restored in place: no mark afterwards
setup
lk_lost
lw-linkwatch once
lw_expect_eq "$(mark)" none "mark after a restore in place"
lw_expect_eq "$(lk_calls_of --start-network)" 1 "start-network calls"

# the session stops being ours in the middle of the incident (R49h): R14h removes the mark only when
# the session is healthy again or IPv6 is kept, so it stays until a pass finds the new one healthy
setup
lk_lost
echo '"Call failed"' >"$T/uqmi/q-start"
printf '{"up":true,"l3_device":"wwan0","data":{"cid_4":"19","pdh_4":"3203210528"}}\n' >"$T/next.json"
at_nap 2 "cp /lwtest/next.json /lwtest/ifstatus/wwan.json"
see 1
lw-linkwatch once
lw_expect_eq "$(seen 1)" "$W 1 1000" "mark before the session changed"
lw_expect_eq "$(mark)" "$W 1 1000" "mark after the session changed"
lk_healthy
lw-linkwatch once
lw_expect_eq "$(mark)" none "mark once the new session is healthy"

# automatic mode (EDGE): no mark
setup
: >/tmp/lw-edge
lk_lost
echo '"Call failed"' >"$T/uqmi/q-start"
lw-linkwatch once
lw_expect_eq "$(mark)" none "mark in automatic mode"
rm -f /tmp/lw-edge

# a marker directory that is a link: nothing is written behind it
setup
mkdir -p /tmp/elsewhere
ln -s /tmp/elsewhere /var/run/lw-linkwatch
lk_lost
echo '"Call failed"' >"$T/uqmi/q-start"
lw-linkwatch once
lw_expect_eq "$(ls -A /tmp/elsewhere)" "" "files written through a link"

# a session with an IPv6 call, no family result: not marked before the decision, and the decision
# is IPv6 kept, so never
dual() {
    setup
    lk_dual
    lk_lost
    echo '"Call failed"' >"$T/uqmi/q-start"
}
dual
see 4
see 9
lw-linkwatch once
lw_expect_eq "$(seen 4)" none "mark with an IPv6 call and no family result"
lw_expect_eq "$(seen 9)" none "mark at the last nap before the escalation"
lw_expect_eq "$(mark)" none "mark after IPv6 was kept"
lw_expect_eq "$(grep -c '^ifup' "$EVENTS" || true)" 0 "ifup events with IPv6 kept"

# the IPv6 call answered: kept, no mark
dual
lk_v6result $SID - 1005 answer
lw-linkwatch once
lw_expect_eq "$(mark)" none "mark with an answering IPv6 call"

# the family check finds IPv6 silent after the 3rd nap: the mark comes with that decision, not before,
# and carries the time of the first sight of the loss
dual
at_nap 3 "echo '$SID - 1006 none' >/var/run/lw-family/ipv6"
mkdir -p /var/run/lw-family
see 3
see 4
lw-linkwatch once
lw_expect_eq "$(seen 3)" none "mark before the decision that IPv6 is lost"
lw_expect_eq "$(seen 4)" "$W 1 1000" "mark after the decision that IPv6 is lost"
lw_expect_eq "$(mark)" "$W 1 1000" "mark after the escalation with IPv6 lost"
lw_expect_eq "$(grep -c '^ifup wwan$' "$EVENTS")" 1 "ifup events with IPv6 lost"

# silence that only shows after the last look of the loop: the mark is written at the escalation, before
# the ifup, at the latest
dual
at_nap 10 "echo '$SID - 1019 none' >/var/run/lw-family/ipv6"
mkdir -p /var/run/lw-family
see 9
lw-linkwatch once
lw_expect_eq "$(seen 9)" none "mark before the escalation"
lw_expect_eq "$(mark)" "$W 1 1000" "mark with IPv6 silent"

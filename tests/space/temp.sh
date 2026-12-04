# R104d: the guard removes the temp files `<name>.tmp.<pid>` that a failed write left behind, in the
# places the image writes with them, and only a stale one: the writer's pid is gone, or the file is
# older than 10 minutes. A file of a live writer that is new stays. Names and places outside the
# list stay whatever they look like.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/space/helpers.inc
. /fw/tests/space/helpers.inc

sp_setup
sp_plant
sleep 300 &
live=$!
dead=$(sh -c 'echo $$')
kill -0 "$dead" 2>/dev/null && lw_fail "pid $dead is alive, the test has no dead pid"

mkdir -p /root/log
places="/etc/wwan-recover.state /root/sms-archive/20261101-120000.json /root/log/log-000007 /etc/lw-notify/seen
/etc/lw-notify/queue/000002-key /etc/lw-presence/devices /etc/lw-build /root/wwan-recover-snapshot.txt"
for p in $places; do
    echo gone >"$p.tmp.$dead"
    echo new >"$p.tmp.$live"
done
echo gone >/etc/lw-presence/.tmp.$dead
echo new >/etc/lw-presence/.tmp.$live
# older than 10 minutes, with a live pid
echo old >/etc/lw-notify/names.tmp.$live
touch -d '2026-01-01 00:00:00' /etc/lw-notify/names.tmp.$live
echo old2 >/etc/lw-presence/.tmp.7
touch -d '2026-01-01 00:00:00' /etc/lw-presence/.tmp.7
# nine minutes old with a live pid stays
echo young >/etc/lw-notify/outage.tmp.$live
touch -d "@$(($(date +%s) - 540))" /etc/lw-notify/outage.tmp.$live
# not temp files of this kind, or not in a place of the list
echo x >/etc/lw-notify/seen.tmp.abc
echo x >/etc/lw-notify/seen.tmp
echo x >/etc/lw-notify/tmp.$dead
echo x >/etc/config/network.tmp.$dead
echo x >/etc/dropbear/key.tmp.$dead
echo x >/etc/tailscale/tailscaled.state.tmp.$dead
echo x >/root/other.tmp.$dead
echo x >/etc/nlbwmon/20250101.tmp.$dead
sp_hashes >"$T/keep.before"

lw_df_free 500 1100
lw-space
for p in $places; do
    [ ! -e "$p.tmp.$dead" ] || lw_fail "the temp file of a dead writer stays: $p.tmp.$dead"
    [ -e "$p.tmp.$live" ] || lw_fail "the new temp file of a live writer went: $p.tmp.$live"
done
[ ! -e /etc/lw-presence/.tmp.$dead ] || lw_fail "the hidden temp file of a dead writer stays"
[ -e /etc/lw-presence/.tmp.$live ] || lw_fail "the hidden new temp file of a live writer went"
[ ! -e /etc/lw-notify/names.tmp.$live ] || lw_fail "a temp file older than 10 minutes stays"
[ ! -e /etc/lw-presence/.tmp.7 ] || lw_fail "a hidden temp file older than 10 minutes stays"
[ -e /etc/lw-notify/outage.tmp.$live ] || lw_fail "a temp file of 9 minutes with a live pid went"
for f in /etc/lw-notify/seen.tmp.abc /etc/lw-notify/seen.tmp /etc/lw-notify/tmp.$dead /etc/config/network.tmp.$dead \
    /etc/dropbear/key.tmp.$dead /etc/tailscale/tailscaled.state.tmp.$dead /root/other.tmp.$dead /etc/nlbwmon/20250101.tmp.$dead; do
    [ -e "$f" ] || lw_fail "$f went, it is no temp file of the list"
done
sp_hashes >"$T/keep.after"
cmp -s "$T/keep.before" "$T/keep.after" || lw_fail "an untouchable file changed"
# 8 dead + 1 hidden dead + 2 old (the one of the names file and the hidden one)
lw_expect_eq "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed tmp=11, now 1100 KiB free" "the line"
[ -e /root/log/log-000001.gz ] || lw_fail "the temp files were enough, the log piece went too"
kill "$live" 2>/dev/null || :
echo ok

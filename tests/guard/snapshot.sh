# R141, R141a, R141c, R141d: the snapshot holds every file, link and directory under /etc but what R141a
# leaves out, and each named path, with owners and modes; the record holds the entry count and the checksum;
# a start with too little room, or a df that says nothing, refuses and deletes what it wrote.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup

NL='
'
# the R141 scenario: nothing but /root/lw-guard changes on flash
mkdir -p /etc/emptydir '/etc/dir with space' /etc/dropbear
echo net >"/etc/dir with space/a file"
chmod 0640 "/etc/dir with space/a file"
echo key >/etc/dropbear/authorized_keys
chmod 0600 /etc/dropbear/authorized_keys
echo suid >/etc/suidtest
chmod 4755 /etc/suidtest
ln -s '/etc/dir with space/a file' /etc/linktest
ln -s /nonexistent/target /etc/dangling
touch "/etc/line${NL}break"
mkdir -p /etc/lw-wifi-backup /etc/init.d
echo mark >"$GD.keep" && mkdir -p "$GD" && echo kept >"$GD/mark" && rm -f "$GD.keep"
chmod 0755 /usr/sbin/lw-notify
flash_sig >"$T/flash.before"
expect_g 0 'lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start 5 /usr/sbin/lw-notify
flash_sig >"$T/flash.after"
cmp -s "$T/flash.before" "$T/flash.after" || {
    diff "$T/flash.before" "$T/flash.after" | head -n 10 >&2
    lw_fail "a file on flash outside $GD changed"
}
expect_g 0 'lw-guard: armed, 5 min left, also /usr/sbin/lw-notify' status
[ "$(cat "$GD/mark")" = kept ] || lw_fail "start deleted the mark of the bot's message (R146)"
snap=$GD/snapshot.tar.gz
tar -tzf "$snap" >"$T/names"
lw_expect_grep "$T/names" '^etc/config/network$'
lw_expect_grep "$T/names" '^usr/sbin/lw-notify$'
lw_expect_grep "$T/names" '^etc/dir with space/a file$'
lw_expect_grep "$T/names" '^etc/linktest$'
lw_expect_grep "$T/names" '^etc/dangling$'
# R141a: the image's own state stays out; its init scripts and the Tailscale settings go in
for p in etc/config/lw_state etc/lw-presence/202601.gz etc/lw-notify/seen etc/lw-link.outage etc/lw-build \
    etc/lw-wifi-backup/networks.json etc/wwan-recover.state etc/nlbwmon/20260101.db.gz etc/tailscale/tailscaled.state; do
    lw_expect_no_grep "$T/names" "^$p\$"
done
lw_expect_grep "$T/names" '^etc/init.d/lw-linkwatch$'
lw_expect_grep "$T/names" '^etc/init.d/lw-guard$'
lw_expect_grep "$T/names" '^etc/config/guardtest-old$'
# a name with a line break is not in the guard's lists, so nothing can name it wrongly
lw_expect_no_grep "$T/names" '^etc/line$'
lw_expect_no_grep "$T/names" '^break$'
# directories are in the list of the snapshot, empty ones too, with owners and modes
man=$T/manifest
tar -xzOf "$snap" "root/lw-guard/manifest" >"$man"
lw_expect_grep "$man" '^d 0755 0 0 /etc/emptydir$'
lw_expect_grep "$man" '^d 0755 0 0 /etc/dir with space$'
lw_expect_grep "$man" '^f 0640 0 0 /etc/dir with space/a file$'
lw_expect_grep "$man" '^f 0600 0 0 /etc/dropbear/authorized_keys$'
lw_expect_grep "$man" '^f 4755 0 0 /etc/suidtest$'
lw_expect_grep "$man" '^l 0 0 0 /etc/linktest$'
lw_expect_grep "$man" '^f 0755 0 0 /usr/sbin/lw-notify$'
lw_expect_grep "$man" '^f 0644 0 0 /etc/config/guardtest-old$'
lw_expect_no_grep "$man" 'lw_state'
lw_expect_no_grep "$man" '/etc/lw-'
lw_expect_no_grep "$man" 'line'
# R141d: the count of entries and the SHA-256 of the file
lw_expect_eq "$(state_get entries)" "$(wc -l <"$T/names" | tr -d ' ')" "entries in the record"
lw_expect_eq "$(state_get sha256)" "$(sha256sum <"$snap" | cut -d' ' -f1)" "checksum in the record"
# the record: the boot, the image, the connection, the paths
lw_expect_eq "$(state_get boot)" boot-0 "boot id"
lw_expect_eq "$(state_get ssh)" "$CONN_A" "connection"
lw_expect_eq "$(state_get build)" "$(sha256sum </etc/lw-build | cut -d' ' -f1)" "image"
lw_expect_eq "$(state_get path)" /usr/sbin/lw-notify "named path"
lw_expect_eq "$(state_get wall)" "" "no wall time without a synced clock"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok
[ ! -e "$snap" ] && [ ! -e "$GD/state" ] && [ ! -e "$GD/manifest" ] || lw_fail "files of the guard stay after ok"
[ "$(cat "$GD/mark")" = kept ] || lw_fail "ok deleted the mark"

# --- a directory path is saved with what is in it, its own files owner and mode too
mkdir -p /usr/lib/lw/gdir/sub
echo one >/usr/lib/lw/gdir/one
echo two >"/usr/lib/lw/gdir/sub/two words"
chmod 0711 /usr/lib/lw/gdir/one
expect_g 0 'lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start 5 /usr/lib/lw/gdir /usr/lib/lw/gdir/one
tar -xzOf "$snap" "root/lw-guard/manifest" >"$man"
lw_expect_grep "$man" '^d 0755 0 0 /usr/lib/lw/gdir$'
lw_expect_grep "$man" '^d 0755 0 0 /usr/lib/lw/gdir/sub$'
lw_expect_grep "$man" '^f 0711 0 0 /usr/lib/lw/gdir/one$'
lw_expect_grep "$man" '^f 0644 0 0 /usr/lib/lw/gdir/sub/two words$'
lw_expect_eq "$(grep -c '/usr/lib/lw/gdir/one$' "$man")" 1 "a path named twice is listed once"
lw_expect_eq "$(sed -n "s/^path=//p" "$GD/state" | tr "\n" " ")" "/usr/lib/lw/gdir /usr/lib/lw/gdir/one " "named paths"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok

# --- R141c: free space. Too little after the snapshot: refused, what was written deleted, the mark kept
refused() { # refused LINE DF...
    _rl=$1
    shift
    lw_df_free "$@"
    expect_g 1 "$_rl" start 5
    [ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] && [ ! -e "$GD/snapshot.tar.gz.tmp" ] && [ ! -e "$GD/manifest" ] ||
        lw_fail "a refused start left files: $(ls "$GD")"
    [ "$(cat "$GD/mark")" = kept ] || lw_fail "a refused start deleted the mark"
    expect_g 0 'lw-guard: not armed.' status
}
refused 'lw-guard: not enough free flash for the snapshot (500 KiB free). Nothing armed.' 4096 500
lw_expect_eq "$(lw_df_calls)" 2 "df asked before and after the snapshot"
refused 'lw-guard: not enough free flash for the snapshot (1023 KiB free). Nothing armed.' 1023
lw_expect_eq "$(lw_df_calls)" 1 "df asked once when the room is short before the snapshot"
refused 'lw-guard: the snapshot failed: df gave no free space. Nothing armed.' fail
refused 'lw-guard: the snapshot failed: df gave no free space. Nothing armed.' garbage
refused 'lw-guard: the snapshot failed: df gave no free space. Nothing armed.' empty
refused 'lw-guard: the snapshot failed: df gave no free space. Nothing armed.' 4096 fail
refused 'lw-guard: the snapshot failed: df gave no free space. Nothing armed.' 4096 garbage
# 1 024 KiB left is enough
lw_df_free 4096 1024
expect_g 0 'lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start 5
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok
# paths that hold more than the free space less 1 024 KiB are refused before anything is written
lw_df_free 4096
du -sk /usr/lib | cut -f1 >"$T/du"
[ "$(cat "$T/du")" -gt 3072 ] || lw_fail "the test needs a bigger /usr/lib than $(cat "$T/du") KiB"
expect_g 1 'lw-guard: not enough free flash for the snapshot (4096 KiB free). Nothing armed.' start 5 /usr/lib
lw_expect_eq "$(lw_df_calls)" 1 "df calls before a refusal for the paths"
[ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] || lw_fail "a start refused for the size of the paths left files"
echo ok

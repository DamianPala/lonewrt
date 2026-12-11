# R141b, R144, R144c: putting back writes and removes only below real directories. A link in the path of a
# saved parent (put there by the change, or already there at start) never lets a write or a removal leave the
# saved paths; a parent that cannot be made a real directory costs its children, recorded as a failure; and the
# order of the named paths decides nothing: a parent goes back before its children.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc

# outside_sig: what a place outside the saved paths looks like, content, owner, mode, inode and time
outside_sig() {
    ls -ldni --full-time "$@"
    for _o in "$@"; do [ -f "$_o" ] && cat "$_o"; done
    return 0
}
# scratch_clean: the places of the scenarios before it, which guard_setup does not reset
scratch_clean() {
    rm -f "$T/rm-fail"
    rm -rf /etc/guard-dir /etc/rm-dir /root/guard-dir-original /root/rm-dir-original /root/outside /root/outside2 \
        /root/outside3 /usr/lib/guard-parent /usr/lib/guard-parent-moved /usr/lib/order-parent \
        /usr/lib/order-parent-moved /usr/lib/order-two /usr/lib/link-dir /usr/lib/link-to-real /usr/lib/real-dir
}
STARTED='lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'

# --- a named path with a link in its ancestry is refused at start, nothing is armed
scratch_clean
guard_setup
mkdir -p /root/outside /usr/lib/real-dir
echo precious >/root/outside/item
ln -s /root/outside /usr/lib/link-dir
ln -s real-dir /usr/lib/link-to-real
echo x >/usr/lib/real-dir/item
for p in /usr/lib/link-dir/item /usr/lib/link-to-real/item; do
    run_g start 5 "$p"
    lw_expect_eq "$RC" 2 "start $p through a link"
    [ ! -e "$GD/state" ] || lw_fail "a guard was armed for $p"
done
# the named path itself may be a link: it is saved as one
expect_g 0 "$STARTED" start 5 /usr/lib/link-dir
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: changes kept.' ok

# --- (a) the parent of a named file becomes a link to a place outside after start
scratch_clean
guard_setup
mkdir -p /usr/lib/guard-parent /root/outside
echo saved >/usr/lib/guard-parent/item
echo precious >/root/outside/item
chmod 0640 /root/outside/item
expect_g 0 "$STARTED" start 5 /usr/lib/guard-parent/item
mv /usr/lib/guard-parent /usr/lib/guard-parent-moved
ln -s /root/outside /usr/lib/guard-parent
outside_sig /root/outside /root/outside/item >"$T/out.before"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
outside_sig /root/outside /root/outside/item >"$T/out.after"
cmp -s "$T/out.before" "$T/out.after" || lw_fail "a place outside the saved paths was written through a link: $(cat "$T/out.after")"
lw_expect_eq "$(cat /root/outside/item)" precious "the file outside"
[ -L /usr/lib/guard-parent ] || lw_fail "the link in the path of a named file was removed, which no saved entry asks for"
lw_expect_eq "$(state_get phase)" failed "phase when a parent is a link"
lw_expect_eq "$(state_get error)" 'cannot write /usr/lib/guard-parent/item' "error when a parent is a link"
lw_expect_eq "$(reboots)" 1 "restarts when a parent is a link"

# --- (b) a saved directory becomes a link and the link cannot be removed: its child is not written
scratch_clean
guard_setup
guard_stubs
mkdir -p /etc/guard-dir /root/outside2
echo saved >/etc/guard-dir/item
echo precious >/root/outside2/item
chmod 0640 /root/outside2/item
expect_g 0 "$STARTED" start 5
mv /etc/guard-dir /root/guard-dir-original
ln -s /root/outside2 /etc/guard-dir
echo /etc/guard-dir >"$T/rm-fail"
outside_sig /root/outside2 /root/outside2/item >"$T/out.before"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
outside_sig /root/outside2 /root/outside2/item >"$T/out.after"
cmp -s "$T/out.before" "$T/out.after" || lw_fail "a place outside the saved paths was written through a link: $(cat "$T/out.after")"
lw_expect_eq "$(cat /root/outside2/item)" precious "the file outside"
lw_expect_eq "$(state_get phase)" failed "phase when the link cannot be removed"
lw_expect_eq "$(state_get error)" 'cannot write /etc/guard-dir (and 1 more)' "error when the link cannot be removed"
lw_expect_eq "$(reboots)" 1 "restarts when the link cannot be removed"

# the same without the failing rm: the link goes, the directory and its child come back, outside stays
scratch_clean
guard_setup
mkdir -p /etc/guard-dir /root/outside2
echo saved >/etc/guard-dir/item
echo precious >/root/outside2/item
expect_g 0 "$STARTED" start 5
rm -r /etc/guard-dir
ln -s /root/outside2 /etc/guard-dir
outside_sig /root/outside2 /root/outside2/item >"$T/out.before"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
outside_sig /root/outside2 /root/outside2/item >"$T/out.after"
cmp -s "$T/out.before" "$T/out.after" || lw_fail "a place outside the saved paths was written through a link"
[ -d /etc/guard-dir ] && [ ! -L /etc/guard-dir ] || lw_fail "the saved directory is not back as a directory"
lw_expect_eq "$(cat /etc/guard-dir/item)" saved "the child of the directory that was a link"
[ ! -e "$GD/state" ] || lw_fail "the guard is not complete: $(state_get error)"

# --- the extras of a saved directory are removed only below real directories
scratch_clean
guard_setup
guard_stubs
mkdir -p /etc/rm-dir /root/outside3
echo saved >/etc/rm-dir/item
echo precious >/root/outside3/extra
expect_g 0 "$STARTED" start 5
mv /etc/rm-dir /root/rm-dir-original
ln -s /root/outside3 /etc/rm-dir
outside_sig /root/outside3 /root/outside3/extra >"$T/out.before"
echo /etc/rm-dir >"$T/rm-fail"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
outside_sig /root/outside3 /root/outside3/extra >"$T/out.after"
cmp -s "$T/out.before" "$T/out.after" || lw_fail "a place outside the saved paths was changed through a link"


# --- the order of the named paths decides nothing: the child first, the whole tree gone before undo
scratch_clean
guard_setup
mkdir -p /usr/lib/order-parent/sub
echo saved >/usr/lib/order-parent/sub/item
chmod 0750 /usr/lib/order-parent/sub/item /usr/lib/order-parent/sub /usr/lib/order-parent
expect_g 0 "$STARTED" start 5 /usr/lib/order-parent/sub /usr/lib/order-parent
mv /usr/lib/order-parent /usr/lib/order-parent-moved
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
lw_expect_eq "$(cat /usr/lib/order-parent/sub/item)" saved "a child named before its parent"
lw_expect_eq "$(ls -ldn /usr/lib/order-parent/sub/item | awk '{print $1}')" -rwxr-x--- "its mode"
lw_expect_eq "$(ls -ldn /usr/lib/order-parent | awk '{print $1}')" drwxr-x--- "the mode of the parent"
lw_expect_eq "$(ls -ldn /usr/lib/order-parent/sub | awk '{print $1}')" drwxr-x--- "the mode of the child directory"
[ ! -e "$GD/state" ] || lw_fail "the guard is not complete: $(state_get error)"
# the same with the parent first, and a file at the deepest level
scratch_clean
guard_setup
mkdir -p /usr/lib/order-two/a/b
echo deep >/usr/lib/order-two/a/b/item
expect_g 0 "$STARTED" start 5 /usr/lib/order-two /usr/lib/order-two/a/b
rm -r /usr/lib/order-two
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
lw_expect_eq "$(cat /usr/lib/order-two/a/b/item)" deep "a deep file"
echo ok

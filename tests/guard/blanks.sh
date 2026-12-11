# R141, R141b, R144: a name that ends in a space or a tab, or has such a component, is an entry like any other,
# under /etc and as a named path: saved, put back with its mode, and removed when the change added it. The lists of
# the guard keep the blanks (the lines are cut by the guard itself, not by `read`).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup

TAB=$(printf '\t')
STARTED='lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.'

# under /etc: a directory that ends in a space with a child, a file that ends in a space, one that ends in a tab,
# a directory with a blank in the middle of its name that ends in a tab
mkdir -p '/etc/tdir ' "/etc/ttab${TAB}/sub "
echo child >'/etc/tdir /child'
echo spaced >'/etc/lonely '
chmod 0640 '/etc/lonely '
echo tabbed >"/etc/tabbed$TAB"
echo deep >"/etc/ttab${TAB}/sub /deep"
ln -s 'lonely ' '/etc/link to blank '
etc_sig >"$T/sig.before"
expect_g 0 "$STARTED" start 5
tar -tzf "$GD/snapshot.tar.gz" >"$T/names"
lw_expect_grep "$T/names" '^etc/tdir /child$'
lw_expect_grep "$T/names" '^etc/lonely $'
lw_expect_grep "$T/names" "^etc/tabbed$TAB\$"
tar -xzOf "$GD/snapshot.tar.gz" root/lw-guard/manifest >"$T/manifest"
lw_expect_grep "$T/manifest" '^d 0755 0 0 /etc/tdir $'
lw_expect_grep "$T/manifest" '^f 0640 0 0 /etc/lonely $'

# the change: the saved names go, others that end in a blank come
rm -r '/etc/tdir ' "/etc/ttab${TAB}"
rm '/etc/lonely ' "/etc/tabbed$TAB" '/etc/link to blank '
echo new >'/etc/added '
mkdir -p '/etc/added dir /sub '
echo new >'/etc/added dir /sub /x '
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
[ ! -e "$GD/state" ] || lw_fail "putting back did not finish: $(state_get error)"
etc_sig >"$T/sig.after"
cmp -s "$T/sig.before" "$T/sig.after" || {
    cat "$T/sig.before" "$T/sig.after" | sort | uniq -u >&2
    lw_fail "/etc is not as it was"
}
lw_expect_eq "$(cat '/etc/tdir /child')" child "the child of a directory that ends in a space"
lw_expect_eq "$(ls -ldn '/etc/lonely ' | awk '{print $1}')" -rw-r----- "the mode of a file that ends in a space"
[ ! -e '/etc/added ' ] && [ ! -e '/etc/added dir ' ] || lw_fail "a name that ends in a space, added by the change, stays"

# named paths: a file that ends in a space, a directory that ends in a tab with a blank child, one inside the other
mkdir -p "/usr/lib/lw/ntab${TAB}"
echo one >'/usr/lib/lw/nfile '
chmod 0750 '/usr/lib/lw/nfile '
echo two >"/usr/lib/lw/ntab${TAB}/inner "
expect_g 0 "$STARTED" start 5 '/usr/lib/lw/nfile ' "/usr/lib/lw/ntab${TAB}"
expect_g 0 'lw-guard: armed, 5 min left, also /usr/lib/lw/nfile  /usr/lib/lw/ntab'"$TAB" status
rm '/usr/lib/lw/nfile '
rm -r "/usr/lib/lw/ntab${TAB}"
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
[ ! -e "$GD/state" ] || lw_fail "putting back did not finish: $(state_get error)"
lw_expect_eq "$(cat '/usr/lib/lw/nfile ')" one "a named path that ends in a space"
lw_expect_eq "$(ls -ldn '/usr/lib/lw/nfile ' | awk '{print $1}')" -rwxr-x--- "its mode"
lw_expect_eq "$(cat "/usr/lib/lw/ntab${TAB}/inner ")" two "a named directory that ends in a tab"

# and what the change adds below such a named directory goes
expect_g 0 "$STARTED" start 5 "/usr/lib/lw/ntab${TAB}"
echo x >"/usr/lib/lw/ntab${TAB}/added "
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo
[ ! -e "/usr/lib/lw/ntab${TAB}/added " ] || lw_fail "a file that ends in a space, added to a named directory, stays"
[ -e "/usr/lib/lw/ntab${TAB}/inner " ] || lw_fail "a saved file of a named directory that ends in a tab is gone"
echo ok

# R143, R144: `undo` puts the snapshot back at once, with its own line, and asks for the restart; the types
# of entries (file, link, directory) put back, a changed mode too; a named directory is put back with what
# was in it; nothing outside /etc and the named paths is removed, a link is never followed, a name with a line
# break is never removed (R144).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/guard/helpers.inc
. /fw/tests/guard/helpers.inc
guard_setup
# the image has the bot: an undo by hand still leaves no message for it (R146)
guard_bot_on

NL='
'
mkdir -p /usr/lib/lw/gdir/sub /usr/lib/lw/gdir/empty /etc/tdir
echo one >/usr/lib/lw/gdir/one
echo two >"/usr/lib/lw/gdir/sub/two words"
chmod 0711 /usr/lib/lw/gdir/one
ln -s one /usr/lib/lw/gdir/link
echo f >/etc/t-file
echo c >/etc/tdir/child
ln -s /etc/hosts /etc/t-link
ln -s tdir /etc/t-dirlink
echo secret >/etc/t-mode
chmod 0600 /etc/t-mode
echo other >/usr/lib/lw/other-before
echo root >/root/precious
# a link that the change adds to a named directory, to a directory outside it, and a name that ends in a tab
mkdir -p /root/pt/sub
touch "/etc/tab end$(printf '\t')"
etc_sig >"$T/sig.before"
lw_expect_eq "$(grep -c . "$T/sig.before")" "$(find /etc ! -path '/etc/lw-*' ! -path /etc/config/lw_state ! -path '/etc/config/.lw_state.*' ! -path '/etc/wwan-recover.state*' ! -path '/etc/nlbwmon*' ! -path '/etc/tailscale*' | wc -l | tr -d ' ')" "signature lines"
expect_g 0 'lw-guard: armed for 5 min. Confirm with lw-guard ok from a new connection, or /etc goes back and the router restarts.' start 5 /usr/lib/lw/gdir

# the change
echo after >/root/pt/sub/after
ln -s /root/pt /usr/lib/lw/gdir/plink
echo new >/usr/lib/lw/gdir/added
mkdir /usr/lib/lw/gdir/newdir
echo x >/usr/lib/lw/gdir/newdir/y
rm /usr/lib/lw/gdir/one
rm -r /usr/lib/lw/gdir/empty
echo changed >"/usr/lib/lw/gdir/sub/two words"
rm /usr/lib/lw/gdir/link
echo notalink >/usr/lib/lw/gdir/link
echo after >/usr/lib/lw/other-after
rm /etc/t-file
mkdir /etc/t-file
echo inner >/etc/t-file/inner
rm -r /etc/tdir
echo plain >/etc/tdir
rm /etc/t-link
echo notalink >/etc/t-link
rm /etc/t-dirlink
echo plain >/etc/t-dirlink
chmod 0644 /etc/t-mode
ln -s /root /etc/rootlink
ln -s /usr/lib/lw /etc/lwlink
mkdir -p /etc/added-dir/deep
echo y >/etc/added-dir/deep/y
touch "/etc/line${NL}break"
mkdir "/etc/dir${NL}break"
echo z >"/etc/dir${NL}break/z"
touch '/etc/trailing space '
rm "/etc/tab end$(printf '\t')"
echo changed >/etc/hosts
echo after >/root/after
SSH_CONNECTION=$CONN_B expect_g 0 'lw-guard: putting back now, the router restarts.' undo

lw_expect_eq "$(reboots)" 1 "restarts asked for"
# a name with a line break cannot be carried in the guard's lists: it stays as it is, and the guard says so;
# a name that ends in a space or a tab is an entry like any other (what the change added is removed)
[ -e "/etc/line${NL}break" ] && [ -e "/etc/dir${NL}break/z" ] || lw_fail "a name with a line break was removed"
[ ! -e '/etc/trailing space ' ] || lw_fail "a name that ends in a space stays"
[ -e "/etc/tab end$(printf '\t')" ] || lw_fail "a name that ends in a tab is not back"
syslog_has 'lw-guard: a name with a line break under /etc stays as it is' || lw_fail "the names with a line break are not logged"
rm -r "/etc/line${NL}break" "/etc/dir${NL}break"
etc_sig >"$T/sig.after"
cmp -s "$T/sig.before" "$T/sig.after" || {
    cat "$T/sig.before" "$T/sig.after" | sort | uniq -u >&2
    lw_fail "/etc is not as it was"
}
lw_expect_eq "$(cat /usr/lib/lw/gdir/one)" one "removed file in a named directory"
lw_expect_eq "$(ls -ldn /usr/lib/lw/gdir/one | awk '{print $1}')" -rwx--x--x "its mode"
lw_expect_eq "$(cat "/usr/lib/lw/gdir/sub/two words")" two "changed file in a named directory"
[ -d /usr/lib/lw/gdir/empty ] || lw_fail "a removed empty directory of a named directory is not back"
[ -L /usr/lib/lw/gdir/link ] && [ "$(readlink /usr/lib/lw/gdir/link)" = one ] || lw_fail "a link replaced by a file is not back"
[ ! -e /usr/lib/lw/gdir/added ] && [ ! -e /usr/lib/lw/gdir/newdir ] || lw_fail "what the change added to a named directory stays"
# nothing outside /etc and the named paths is removed or written
lw_expect_eq "$(cat /usr/lib/lw/other-after)" after "a file next to the named directory"
lw_expect_eq "$(cat /usr/lib/lw/other-before)" other "a file next to the named directory"
lw_expect_eq "$(cat /root/after)" after "a file in /root"
lw_expect_eq "$(cat /root/precious)" root "a file in /root"
lw_expect_eq "$(cat /root/pt/sub/after)" after "a file in /root under a link that the change added to a named path"
[ ! -e /etc/rootlink ] && [ ! -e /etc/lwlink ] || lw_fail "a link added to /etc stays"
lw_expect_eq "$(cat /usr/lib/lw/other-after)" after "a link was followed"
# the answer of undo: its line, the log, the cause, no message of the bot
syslog_has 'lw-guard: settings put back by hand' || lw_fail "no log line: $(cat "$T/syslog")"
lw_expect_eq "$(sed -n 's/^cause=//p' /etc/lw-link.restart)" guard "cause of the restart"
[ ! -e "$GD/mark" ] && [ ! -e "$GD/state" ] && [ ! -e "$GD/snapshot.tar.gz" ] || lw_fail "files of the guard stay: $(ls "$GD")"
expect_g 1 'lw-guard: nothing to undo.' undo
lw_expect_eq "$(reboots)" 1 "restarts after a second undo"
echo ok

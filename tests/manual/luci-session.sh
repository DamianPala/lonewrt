#!/usr/bin/env bash
# Temporary LuCI logins on a live router, for the acceptance of a LuCI page by a person or an agent: the login form
# of agent-browser fails at random and root's password is not ours to use. `add` makes two rpcd
# logins, `lwrw` (read *, write *) and `lwro` (read *), with one random password; the password goes to a file only
# you can read and the script prints that file's path, never the password. `remove` deletes exactly those two and
# `status` says whether they are there. Both logins live in /etc/config/rpcd under the section names lwrw and lwro;
# a login of any other name or section is not touched. Root's password, /etc/shadow and every other login are never
# read or changed.
#
# MANUAL, not part of tests/run-all.sh or CI: it talks to a real router by `ssh -o BatchMode=yes root@ROUTER`, so the key
# login must already work. rpcd is restarted by `add` and by `remove`, which ends every open LuCI session of the router
# (yours too). Run `remove` when the acceptance is over; the logins are not meant to stay.
#
# Usage: tests/manual/luci-session.sh add|remove|status ROUTER
#   add     prints the path of the password file (${TMPDIR:-/var/tmp}/lw-luci-session-ROUTER.pw, mode 0600)
#   remove  deletes the two logins, restarts rpcd, deletes the password file
#   status  prints "lwrw: present|absent", "lwro: present|absent" and whether the password file is there
# The password hash is made on the router by `uhttpd -m`; the password reaches the router on ssh's stdin, so it is in
# no command line on this host.
set -euo pipefail

die() {
    echo "luci-session: $*" >&2
    exit 1
}

[ "$#" = 2 ] || die "usage: $0 add|remove|status ROUTER"
action=$1
router=$2
[[ $router =~ ^[A-Za-z0-9][A-Za-z0-9._:-]*$ ]] || die "the router name '$router' is not a host name or an address"

dir=${TMPDIR:-/var/tmp}
pwfile=$dir/lw-luci-session-${router//[^A-Za-z0-9._-]/_}.pw

rssh() { ssh -o BatchMode=yes "root@$router" "$@"; }

# the three scripts are single-quoted on purpose: they run on the router's ash
# shellcheck disable=SC2016
remote_add='
set -eu
IFS= read -r pw
[ -n "$pw" ] || { echo "no password on stdin" >&2; exit 2; }
for u in lwrw lwro; do
    if uci -q get rpcd.$u >/dev/null; then
        echo "rpcd.$u exists already; run remove first" >&2
        exit 3
    fi
done
# a login of that name under another section would make the session ambiguous: stop, do not touch it
if uci show rpcd 2>/dev/null | grep -E "^rpcd\.[^.]+\.username=.(lwrw|lwro).\$" >/dev/null; then
    echo "another rpcd login already has the username lwrw or lwro; not touching it" >&2
    exit 3
fi
hash=$(uhttpd -m "$pw")
[ -n "$hash" ] || { echo "uhttpd -m gave no hash" >&2; exit 4; }
for u in lwrw lwro; do
    uci set rpcd.$u=login
    uci set rpcd.$u.username=$u
    uci set rpcd.$u.password="$hash"
    uci add_list rpcd.$u.read="*"
done
uci add_list rpcd.lwrw.write="*"
uci commit rpcd
/etc/init.d/rpcd restart
echo "lwrw and lwro added"
'

# shellcheck disable=SC2016
remote_remove='
set -eu
gone=0
for u in lwrw lwro; do
    if [ "$(uci -q get rpcd.$u || true)" != login ]; then
        echo "$u: not there"
    elif [ "$(uci -q get rpcd.$u.username || true)" != "$u" ]; then
        echo "$u: rpcd.$u is not ours, left alone"
    else
        uci delete rpcd.$u
        gone=1
        echo "$u: removed"
    fi
done
if [ "$gone" = 1 ]; then
    uci commit rpcd
    /etc/init.d/rpcd restart
fi
'

# shellcheck disable=SC2016
remote_status='
set -eu
for u in lwrw lwro; do
    if [ "$(uci -q get rpcd.$u || true)" = login ] && [ "$(uci -q get rpcd.$u.username || true)" = "$u" ]; then
        echo "$u: present"
    else
        echo "$u: absent"
    fi
done
'

tmp=

cmd_add() {
    local pw
    pw=$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')
    [ "${#pw}" = 32 ] || die "could not make a random password"
    # the file first, in a name nobody else can guess (mktemp: mode 0600); it takes its final name only once the router has the logins
    tmp=$(mktemp "$dir/lw-luci-session.XXXXXX")
    trap 'rm -f "$tmp"' EXIT
    printf '%s\n' "$pw" >"$tmp"
    printf '%s\n' "$pw" | rssh "$remote_add" >&2 || die "add failed on $router (nothing printed above means no ssh key login)"
    mv -f "$tmp" "$pwfile"
    trap - EXIT
    echo "$pwfile"
}

cmd_remove() {
    rssh "$remote_remove" || die "remove failed on $router"
    rm -f "$pwfile"
}

cmd_status() {
    rssh "$remote_status" || die "status failed on $router"
    if [ -f "$pwfile" ]; then echo "password file: $pwfile"; else echo "password file: none"; fi
}

case $action in
    add) cmd_add ;;
    remove) cmd_remove ;;
    status) cmd_status ;;
    *) die "unknown action '$action' (add, remove or status)" ;;
esac

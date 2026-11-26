# sysupgrade hook (SPEC R83a): `sysupgrade` sources every file of /lib/upgrade, then builds the list of
# files to keep by running the functions in $sysupgrade_init_conffiles one after another. Putting the
# flush first writes the RAM history to /etc/lw-presence before that list is built, and the flush
# deletes nothing (its work ends with the rename of the month's file; an old file stays until then).
# shellcheck shell=sh

lw_presence_flush_hook() {
    [ -x /usr/sbin/lw-presence ] && /usr/sbin/lw-presence flush --hook
    return 0
}

sysupgrade_init_conffiles="lw_presence_flush_hook $sysupgrade_init_conffiles"

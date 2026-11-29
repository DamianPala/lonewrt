# R95g: only the run holding the startup lock may publish completion.
. /fw/tests/lib.sh
. /fw/tests/modem/helpers.inc
modem_setup 3,20
marker=/var/run/lw-modem-mode.done

check_completion() {
    wait_log "$1" 20
    wait_gone 'lw-modem-mode' 5
    lw_expect_eq "$(find "$marker" -type f -user root -perm 600)" "$marker" "completion marker"
    [ ! -s "$marker" ] || lw_fail "completion marker was not replaced"
    : >"$T/syslog"
}

mkdir -p /var/run
exec 8>/tmp/lw-modem-mode.lock
flock -n 8
sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_gone 'lw-modem-mode' 5
[ ! -e "$marker" ] || lw_fail "a skipped startup published completion"
flock -u 8

echo 0,0,0 >"$T/modem/zsnt"
echo 40 >"$T/modem/bands"
sh /etc/rc.common /etc/init.d/lw-modem-mode start
check_completion 'modem OK'
[ "$(cat "$T/modem/bands")" = 80004 ] || lw_fail "completion without restoring bands"

printf stale >"$marker"
sh /etc/rc.common /etc/init.d/lw-modem-mode start
check_completion 'modem OK'

printf stale >"$marker"
LW_AT_PORT=/dev/ttyUSB9 LW_MODEM_PORT_WAIT=0 sh /etc/rc.common /etc/init.d/lw-modem-mode start
check_completion 'no AT port'

printf stale >"$marker"
echo 0,0,0 >"$T/modem/zsnt"
lw_at_override 'AT+ZSNT=6,0,0' SILENT
sh /etc/rc.common /etc/init.d/lw-modem-mode start
check_completion 'still differs after 3 attempts'

# R95g: a broken marker path must leave the modem startup check usable.
rm -f "$marker"
mkdir "$marker"
echo 6,0,0 >"$T/modem/zsnt"
echo 40 >"$T/modem/bands"
sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_log 'could not clear completion marker' 10
wait_gone 'lw-modem-mode' 5
lw_expect_eq "$(count "$T/syslog" 'lw-modem-mode: could not clear completion marker')" 1     "one marker cleanup warning"
lw_expect_eq "$(cat "$T/modem/bands")" 80004 "bands restored despite marker cleanup error"
[ -d "$marker" ] && [ -z "$(ls -A "$marker")" ] || lw_fail "a completion marker was published"

# R95g: inability to create the new marker is reported after a completed modem check.
rmdir "$marker"
mkdir -p "$T/bin"
cat >"$T/bin/mktemp" <<'MKTEMP'
#!/bin/sh
case $1 in /var/run/.lw-modem-mode.*) exit 1 ;; esac
exec /bin/mktemp "$@"
MKTEMP
chmod +x "$T/bin/mktemp"
: >"$T/syslog"
echo 40 >"$T/modem/bands"
PATH="$T/bin:$PATH" sh /etc/rc.common /etc/init.d/lw-modem-mode start
wait_log 'could not write completion marker' 10
wait_gone 'lw-modem-mode' 5
lw_expect_eq "$(count "$T/syslog" 'lw-modem-mode: could not write completion marker')" 1     "one marker write warning"
lw_expect_eq "$(cat "$T/modem/bands")" 80004 "bands restored despite marker write error"
[ ! -e "$marker" ] || lw_fail "a completion marker was published"
echo ok

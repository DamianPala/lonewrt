# R146, R144b, R39c: after the change guard put the settings back by the deadline, by a second boot or in vain, the first
# pass with Telegram after the restart sends one message (guard.undone, guard.undone.boot, guard.failed), once, and
# deletes the mark; the router that is going down sends nothing; a message Telegram cannot take waits, also over a
# later `start`; an `undo` by hand sends none; /status names the cause `settings put back by lw-guard`.
# The guard is the image's own /usr/sbin/lw-guard with its countdown, the stand-ins are the same as in the bot's tests.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup 7.50
export LW_GUARD_POLL=1 LW_GUARD_LOG_WAIT=0 LW_GUARD_LOG_FILE= LW_GUARD_FORCE_AFTER=3600
printf 'version=0.12.3\nprofile=test\n' >/etc/lw-build
export SSH_CONNECTION='192.0.2.10 50001 192.0.2.1 22'
GD=/root/lw-guard
passes 2
lw_expect_eq "$(sent)" 0 "messages before the guard"

# wait_reboots N: the guard has asked for N restarts (its countdown is a process of its own)
wait_reboots() {
    _i=0
    while [ "$(reboots_n)" -lt "$1" ] && [ "$_i" -lt 12 ]; do
        sleep 1
        _i=$((_i + 1))
    done
    [ "$(reboots_n)" -ge "$1" ] || lw_fail "the guard did not restart the router ($(reboots_n) of $1)"
}
mark_get() { sed -n "s/^$1=//p" "$GD/mark"; }
# after_restart: the restart happened; the shutdown hook hands the cause over, the router starts again
after_restart() {
    sh /etc/rc.common /etc/init.d/lw-firstboot shutdown
    reboot_sim "${1:-30}"
    boot_cause
}

# --- by the deadline
lw-guard start 3 >/dev/null
echo changed >/etc/config/guard-added
lw_uptime_add 200
wait_reboots 1
sleep 1
lw_expect_eq "$(mark_get kind)|$(mark_get min)" "deadline|3" "the mark after the deadline"
# the router that is going down does not send it
passes 3
lw_expect_eq "$(sent)" 0 "messages before the restart"
[ -f "$GD/mark" ] || lw_fail "the mark went before the restart"
after_restart
passes 2
expect_sent 1
lw_expect_eq "$(last_text)" "⏪ The router put its settings back as they were before a change made over SSH: nobody confirmed the change within 3 min." "guard.undone"
[ ! -e "$GD/mark" ] || lw_fail "the mark stays after the message"
passes 3
expect_sent 1
# /status: the cause of this start
tg_push "$TG_CHAT" /status
pass
case $(last_text) in *'(settings put back by lw-guard)'*) ;; *) lw_fail "/status after the guard's restart: $(last_text)" ;; esac
expect_all_html

# --- an unsent message waits, also over a later start; it goes once Telegram answers
echo down >"$G/net"
rm -f /etc/config/guard-added
printf 'kind=deadline\nmin=7\nboot=boot-0\n' >"$GD/mark"
n=$(sent)
passes 3
lw_expect_eq "$(sent)" "$n" "messages while Telegram is down"
[ -f "$GD/mark" ] || lw_fail "the mark went before Telegram took the message"
lw-guard start 3 >/dev/null
SSH_CONNECTION='192.0.2.10 50002 192.0.2.1 22' lw-guard ok >/dev/null
[ -f "$GD/mark" ] || lw_fail "start or ok deleted the mark (R146)"
echo up >"$G/net"
passes 3
lw_expect_eq "$(sent)" $((n + 1)) "messages after Telegram is back"
lw_expect_eq "$(last_text)" "⏪ The router put its settings back as they were before a change made over SSH: nobody confirmed the change within 7 min." "the waiting message"
[ ! -e "$GD/mark" ] || lw_fail "the mark stays after the message"
passes 3
lw_expect_eq "$(sent)" $((n + 1)) "messages sent twice"

# --- an undo by hand sends none
: >"$T/events"
n=$(sent)
lw-guard start 3 >/dev/null
echo changed >/etc/config/guard-added
lw-guard undo >/dev/null
lw_expect_eq "$(reboots_n)" 1 "restarts of undo"
[ ! -e "$GD/mark" ] || lw_fail "undo wrote a mark"
after_restart
passes 4
lw_expect_eq "$(sent)" "$n" "messages after an undo by hand"
tg_push "$TG_CHAT" /status
pass
case $(last_text) in *'(settings put back by lw-guard)'*) ;; *) lw_fail "/status after undo: $(last_text)" ;; esac

# --- by a second boot
: >"$T/events"
n=$(sent)
lw-guard start 10 >/dev/null
echo changed >/etc/config/guard-added
reboot_sim 12
/etc/init.d/lw-guard start
lw_expect_eq "$(reboots_n)" 0 "restarts at the first boot"
passes 2
reboot_sim 12
/etc/init.d/lw-guard start
lw_expect_eq "$(reboots_n)" 1 "restarts at the second boot"
lw_expect_eq "$(mark_get kind)" boot "the mark after the second boot"
passes 2
lw_expect_eq "$(sent)" "$n" "messages in the boot that put back"
after_restart
passes 2
lw_expect_eq "$(sent)" $((n + 1)) "messages after the second boot"
lw_expect_eq "$(last_text)" "⏪ The router put its settings back as they were before a change made over SSH: it restarted twice before anyone confirmed the change." "guard.undone.boot"
[ ! -e "$GD/mark" ] || lw_fail "the mark stays after the message"
passes 3
lw_expect_eq "$(sent)" $((n + 1)) "messages sent twice"

# --- a putting back that failed
: >"$T/events"
n=$(sent)
lw-guard start 3 >/dev/null
sed -i 's/^sha256=.*/sha256=0/' "$GD/state"
lw_uptime_add 200
wait_reboots 1
sleep 1
lw_expect_eq "$(mark_get kind)" failed "the mark after a failed putting back"
after_restart
passes 2
lw_expect_eq "$(sent)" $((n + 1)) "messages after a failed putting back"
lw_expect_eq "$(last_text)" "⚠️ The router tried to put its settings back after an unconfirmed change over SSH and could not. It restarted anyway; ask whoever made the change to check it." "guard.failed"
[ ! -e "$GD/mark" ] || lw_fail "the mark stays after the message"
expect_all_html
echo ok

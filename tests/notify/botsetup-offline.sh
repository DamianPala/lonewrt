# R37i: the setup never delays or blocks the bot. It waits for the first contact (a service that starts
# before the internet is up does nothing until Telegram answers), and an API that goes away after that
# costs one failed call, not one per pass: nothing is tried again until the next start, and the queue
# goes out before the setup in every pass.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''
echo 0 >"$G/botphoto"
echo none >"$G/chatphoto"

calls() { grep -c "^$1\$" "$G/calls" 2>/dev/null || :; }
# setup_calls: the calls of the setup, one count per method, in one string
setup_calls() {
    for m in setMyCommands getUserProfilePhotos setMyProfilePhoto getChat getChatMember setChatPhoto; do
        calls "$m"
    done | tr -d '\n'
}

# no internet at the start: no call of the setup, however many passes
echo down >"$G/net"
passes 5
lw_expect_eq "$(setup_calls)" 000000 "setup calls with Telegram unreachable"
# the first contact comes: the setup starts one pass after it, not in it
echo up >"$G/net"
pass
lw_expect_eq "$(setup_calls)" 000000 "setup calls in the pass of the first contact"
pass
lw_expect_eq "$(setup_calls)" 100000 "the list after the first contact"

# Telegram goes away after that: the photo stage makes its one call (getUserProfilePhotos) and fails; the link is
# failing, so nothing more is tried, and after the link is back the stage is not run again (once per start)
echo down >"$G/net"
: >"$G/calls"
passes 8
lw_expect_eq "$(setup_calls)" 010000 "setup calls while Telegram is down"
echo up >"$G/net"
: >"$G/calls"
passes 6
lw_expect_eq "$(setup_calls)" 000000 "setup calls after Telegram came back in the same start"
lw_expect_no_grep "$T/syslog" "Telegram refused"

# a message in the queue goes out while the setup is due: the SMS is read in the passes of sms_cmd,
# which are also those of the first stage
reboot_sim 90
ntp_on
: >"$G/calls"
passes 2
lw_expect_eq "$(setup_calls)" 100000 "the list after a restart"
sms_cmd +48000000001 'hello'
expect_sent 1
lw_expect_eq "$(calls sendMessage)" 1 "messages for one SMS"

# an API that never answers: the setup makes one call into the hang (it ends at the time limit of
# R38) and no more, while the loop's own calls go on as before
reboot_sim 90
ntp_on
: >"$G/calls"
pass
lw_expect_eq "$(setup_calls)" 000000 "setup calls in the pass of the first contact after a restart"
echo hang >"$G/net"
passes 3
lw_expect_eq "$(setup_calls)" 100000 "setup calls into a hanging API"
echo ok

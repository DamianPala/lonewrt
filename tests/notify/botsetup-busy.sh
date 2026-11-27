# R37i: the setup never stands in the way of the loop. It makes one call per pass and only when
# nothing else waits: the list read of the modem is done, no message is queued, no presence alert is
# pending. A held answer of the setup (the one call it may have in flight) therefore costs at most that
# one call: an SMS that arrives is sent before it, and the gate is closed while anything waits.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''
echo 0 >"$G/botphoto"
echo none >"$G/chatphoto"

calls() { grep -c "^$1\$" "$G/calls" 2>/dev/null || :; }
# line_of METHOD N: the line number in the call log of the Nth call of METHOD
line_of() { grep -n "^$1\$" "$G/calls" | sed -n "${2}p" | cut -d: -f1; }
# idle: the answer of nt_bs_idle, run in the image's own libraries with the state as it is now
idle() {
    sh -c '. /usr/lib/lw/common.sh; . /usr/lib/lw/lang.sh; . /usr/lib/lw/notify.sh
        . /usr/lib/lw/presence.sh; . /usr/lib/lw/botsetup.sh
        nt_config || :
        nt_bs_idle && echo idle || echo busy'
}

# the gate, by itself
lw_expect_eq "$(idle)" idle "nothing waits"
mkdir -p /tmp/lw-notify
touch /tmp/lw-notify/need_recv
lw_expect_eq "$(idle)" busy "a list read of the modem is due"
rm -f /tmp/lw-notify/need_recv
mkdir -p /etc/lw-notify/queue
echo x >/etc/lw-notify/queue/000001-k
lw_expect_eq "$(idle)" busy "a message is queued"
rm -f /etc/lw-notify/queue/000001-k
# a pending presence alert counts only while presence is on (the alert is dropped otherwise)
mkdir -p /etc/lw-presence
tab=$(printf '\t')
printf 'k1%sarrived%s1%spending%s1%s2%s3\n' "$tab" "$tab" "$tab" "$tab" "$tab" "$tab" >/etc/lw-presence/events
lw_expect_eq "$(idle)" idle "a pending alert with presence off"
[ -e /etc/config/lw_state ] || (umask 077 && : >/etc/config/lw_state)
uci -q set lw_state.settings=settings
uci -q set lw_state.settings.presence=1
uci -q commit lw_state
lw_expect_eq "$(idle)" busy "a presence alert is pending"
uci -q set lw_state.settings.presence=0
uci -q commit lw_state
rm -f /etc/lw-presence/events

# a held answer: the first pass makes contact, the second reads the modem's store (the first read
# only notes what is there) and sets the list. Then an SMS arrives: its count pass makes no call of
# the setup (a list read is due), its list pass sends the SMS and only then makes the setup's call of
# the pass: the bot's photo read, held for 3 s (the limit of a call is 4 s here), and its upload at
# once, two calls in all
passes 2
lw_expect_eq "$(calls setMyCommands)" 1 "the list after the first contact"
setup_n() {
    grep -cE '^(setMyCommands|getUserProfilePhotos|setMyProfilePhoto|getChatMember|getChat|setChatPhoto)$' \
        "$G/calls" || :
}
echo "getUserProfilePhotos 3" >"$G/hold"
sms_put +48000000001 hello
n=$(setup_n)
pass
lw_expect_eq "$(setup_n)" "$n" "a call of the setup while the list read of the modem was due"
pass
expect_sent 1
lw_expect_eq "$(calls getUserProfilePhotos)" 1 "the held call"
[ "$(line_of sendMessage 1)" -lt "$(line_of getUserProfilePhotos 1)" ] ||
    lw_fail "the SMS went out after the held call of the setup"
lw_expect_eq "$(($(setup_n) - n))" 2 "calls of the setup in the pass of the held call"
lw_expect_eq "$(calls setMyProfilePhoto)" 1 "the upload that follows the read"
# the held call took only its pass: the next SMS goes out before the next call of the setup
rm -f "$G/hold"
sms_put +48000000002 again
n=$(setup_n)
pass
lw_expect_eq "$(setup_n)" "$n" "a call of the setup in the count pass of the second SMS"
pass
expect_sent 2
lw_expect_eq "$(($(setup_n) - n))" 1 "calls of the setup in the list pass of the second SMS"
[ "$(line_of sendMessage 2)" -lt "$(line_of getChatMember 1)" ] ||
    lw_fail "the second SMS went out after a later call of the setup"

# the real service loop (not once): an SMS that arrives while the photo pair is under way. The pair
# is slow (3 s each), so the next look at the modem is due when it ends: the loop goes back to it
# before it polls Telegram again, so no getUpdates comes between the pair and the SMS
reboot_sim 90
ntp_on
export LW_NOTIFY_CLOCK=/proc/uptime LW_NOTIFY_POLL=1 LW_NOTIFY_LONGPOLL=1
printf 'getUserProfilePhotos 3\nsetMyProfilePhoto 3\n' >"$G/hold"
echo 0 >"$G/botphoto"
echo none >"$G/chatphoto"
: >"$G/calls"
# one bounded loop in this shell, no helper process: wait for the photo read, insert the SMS, wait for
# it to be forwarded; a missing event fails the test at the deadline, and the service is stopped on
# every way out (trap)
svc=
trap '[ -z "$svc" ] || kill -9 "$svc" 2>/dev/null' EXIT
lw-notify run </dev/null >/dev/null 2>&1 &
svc=$!
deadline=${LW_TEST_BUSY_DEADLINE:-40}
phase=read
w=0
while [ "$phase" != done ]; do
    [ "$w" -lt "$deadline" ] || lw_fail "no $phase within $deadline s (calls: $(tr '\n' ' ' <"$G/calls"))"
    kill -0 "$svc" 2>/dev/null || lw_fail "the service stopped while the test waited for: $phase"
    case $phase in
        read)
            if grep -q '^getUserProfilePhotos$' "$G/calls"; then
                sms_put +48000000003 during
                phase=forward
            fi
            ;;
        forward)
            if grep -q '^sendMessage$' "$G/calls" && [ "$(calls setMyProfilePhoto)" -ge 1 ]; then
                phase=done
            fi
            ;;
    esac
    [ "$phase" = done ] || sleep 1
    w=$((w + 1))
done
kill -9 "$svc" 2>/dev/null || :
wait "$svc" 2>/dev/null || :
svc=
lw_expect_eq "$(calls setMyProfilePhoto)" 1 "the photo pair"
lw_expect_eq "$(awk '/^setMyProfilePhoto$/ { f = 1; next } f && /^getUpdates$/ { bad = 1 } f && /^sendMessage$/ { exit } END { print bad + 0 }' "$G/calls")" \
    0 "a Telegram poll between the photo pair and the SMS"
rm -f "$G/hold"
echo ok

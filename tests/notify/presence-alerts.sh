# R85, R85c, R85f (SPEC), D248, D276: the bot sends the presence alerts the recorder holds
# (`lw-presence events`), each once, in the chat's language, from the facts the event froze, and then
# tells the recorder (`event-sent KEY`): a restart sends none twice, an outage keeps them until
# Telegram answers, a night-time departure arrives at 09:00, an alert switched off meanwhile is dropped.
# The real lw-presence runs on a made-up history (tests/notify/presence.inc); the days count from
# Monday 26 Oct 2026, so day 4 is 30 Oct, the 5th day of the history.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/presence.inc
. /fw/tests/notify/presence.inc

sw() {
    uci set lw_state.settings.alert_arrived="$1"
    uci set lw_state.settings.alert_empty="$2"
    uci commit lw_state
}
pending() { lw-presence events | wc -l | tr -d ' '; }
states() { cut -f2,4 /etc/lw-presence/events; }

ARRIVED_EN='🏠 <b>Someone arrived</b>
2 new devices since 10:00, TV-living-room active.'
EMPTY_EN='🏠 <b>Flat empty again</b>
The last device left at 13:55.'

# the plan of a day with two guest phones and an active TV (as tests/presence/events.sh has it)
day4() {
    pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 08:00 4 18:00
on $TV:a 4 08:00 4 18:00
on $GA:a 4 10:00 4 14:00
on $GL 4 10:00 4 14:00
EOF
}
# alerts_setup [LANG]: alerts on, a name for the TV, the history of day4, the clock at 30 Oct 18:00
alerts_setup() {
    pb_setup "${1:-}"
    sw 1 1
    lease_set "$(pb_colon $TV) 192.168.1.20 TV-living-room"
    lw-presence class "$TV" home
    day4
    pb_clock '2026-10-30 18:00'
    pb_ready
}

# --- two events wait: both go out once, in the order of the events, then the recorder knows
alerts_setup
lw_expect_eq "$(pending)" 2 "two events wait"
n=$(sent)
pass
lw_expect_eq "$(sent)" $((n + 2)) "both alerts sent in one pass"
lw_expect_eq "$(sent_text $((n + 1)))" "$ARRIVED_EN" "Someone arrived"
lw_expect_eq "$(sent_text $((n + 2)))" "$EMPTY_EN" "Flat empty again"
lw_expect_eq "$(mode_of $((n + 1)))" HTML "alert mode"
lw_expect_eq "$(pending)" 0 "nothing waits after the send"
lw_expect_eq "$(states)" "arrived	sent
empty	sent" "the events are marked sent, and kept"
passes 3
lw_expect_eq "$(sent)" $((n + 2)) "no second send"
expect_all_html

# --- the cache of the recorder is not ready: the arrival needs the TV's name, so it waits one pass and the
# departure behind it waits too (the order of the events stays)
alerts_setup
rm -r -f /tmp/lw-presence/cache
n=$(sent)
pass
lw_expect_eq "$(sent)" "$n" "nothing is sent while a fact needs the cache"
lw_expect_eq "$(pending)" 2 "both events wait"
pass
lw_expect_eq "$(sent_text $((n + 1)))" "$ARRIVED_EN" "the arrival first"
lw_expect_eq "$(sent_text $((n + 2)))" "$EMPTY_EN" "then the departure"

# --- a restart of the router: nothing is sent twice (R85c); a restart of the service too
reboot_sim
passes 3
lw_expect_eq "$(sent)" $((n + 2)) "no resend after a restart of the router"
rm -rf /tmp/lw-notify
passes 3
lw_expect_eq "$(sent)" $((n + 2)) "no resend after the service lost its RAM state"

# --- an outage: the events wait, then each goes out once
alerts_setup
n=$(sent)
echo down >"$G/net"
passes 2
echo up >"$G/net"
lw_expect_eq "$(pending)" 2 "the events wait while Telegram is down"
lw_expect_eq "$(sent)" "$n" "nothing sent while down"
pass
lw_expect_eq "$(sent)" $((n + 2)) "sent when Telegram is back"
lw_expect_eq "$(pending)" 0 "none pending"
passes 2
lw_expect_eq "$(sent)" $((n + 2)) "once"

# --- Telegram rejects an alert (HTTP 400): it is marked sent, not tried again
alerts_setup
echo 'has Someone arrived' >"$G/reject400"
n=$(sent)
pass
rm -f "$G/reject400"
passes 2
lw_expect_eq "$(pending)" 0 "a rejected alert is not kept"
lw_expect_eq "$(sent)" $((n + 1)) "only the other alert reached the chat"
case $(cat "$T/syslog") in *'lw-notify: Telegram rejected a presence alert (HTTP 400), not sent again'*) ;; *) lw_fail "no log line for the rejection: $(cat "$T/syslog")" ;; esac

# --- an alert switched off after its event came is dropped, not kept for later (R85e)
alerts_setup
sw 0 1
n=$(sent)
pass
lw_expect_eq "$(sent)" $((n + 1)) "only the message that is still on"
lw_expect_eq "$(sent_text $((n + 1)))" "$EMPTY_EN" "the one that is on"
lw_expect_eq "$(pending)" 0 "the dropped one is marked, not pending"
sw 1 1
passes 2
lw_expect_eq "$(sent)" $((n + 1)) "switching it on again does not bring it back"

# --- presence off: nothing is sent (the events are deleted by the switch, R84c)
alerts_setup
uci set lw_state.settings.presence=0
uci commit lw_state
n=$(sent)
passes 2
lw_expect_eq "$(sent)" "$n" "no alert with presence off"

# --- one new phone and a home device that is not busy: no "active" part
pb_setup
sw 1 0
lease_set "$(pb_colon $TV) 192.168.1.20 TV-living-room"
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 08:00 4 18:00
on $TV 4 08:00 4 18:00
on $GA 4 10:00 4 14:00
EOF
pb_clock '2026-10-30 18:00'
n=$(sent)
pass
lw_expect_eq "$(sent)" $((n + 1)) "one alert"
lw_expect_eq "$(sent_text $((n + 1)))" '🏠 <b>Someone arrived</b>
1 new device since 10:00.' "one phone, no active device"

# --- the night hold: the last phone leaves at 23:40, no guest device before 09:00 the next day: the
# alert comes at 09:00 and names the day (R85b, R85f)
pb_setup
sw 0 1
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 08:00 6 08:55
on $TV 4 08:00 6 08:55
on $GA 4 10:00 5 23:45
EOF
pb_clock '2026-11-01 08:55'
n=$(sent)
passes 2
lw_expect_eq "$(sent)" "$n" "no alert while the night hold lasts"
pr_load <<EOF
up 6 08:55 6 09:20
on $TV 6 08:55 6 09:20
EOF
pb_clock '2026-11-01 09:20'
pass
lw_expect_eq "$(sent)" $((n + 1)) "the alert at 09:00"
lw_expect_eq "$(sent_text $((n + 1)))" '🏠 <b>Flat empty again</b>
The last device left yesterday at 23:40.' "it names the day"
# a phone of the stay that came back before 09:00 cancels the alert (tests/presence/events.sh): none here

# --- an older day is named by its date; Polish texts, days and plurals
alerts_setup pl
n=$(sent)
pass
lw_expect_eq "$(sent_text $((n + 1)))" '🏠 <b>Ktoś przyjechał</b>
2 nowe urządzenia od 10:00, aktywne: TV-living-room.' "Polish arrival"
lw_expect_eq "$(sent_text $((n + 2)))" '🏠 <b>Mieszkanie znów puste</b>
Ostatnie urządzenie rozłączyło się o 13:55.' "Polish departure"
pb_setup pl
sw 0 1
lw-presence class "$TV" home
day4
pb_clock '2026-11-03 10:00'
n=$(sent)
pass
lw_expect_eq "$(sent_text $((n + 1)))" '🏠 <b>Mieszkanie znów puste</b>
Ostatnie urządzenie rozłączyło się 30 paź o 13:55.' "Polish departure on an older day"
pb_setup
sw 0 1
lw-presence class "$TV" home
day4
pb_clock '2026-11-03 10:00'
pass
lw_expect_eq "$(last_text)" '🏠 <b>Flat empty again</b>
The last device left 30 Oct at 13:55.' "English departure on an older day"
# plurals of Polish: 5 devices
pb_setup pl
sw 1 0
lw-presence class "$TV" home
pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 08:00 4 18:00
on $TV 4 08:00 4 18:00
on $GA 4 10:00 4 14:00
on $GB 4 10:00 4 14:00
on $GC 4 10:00 4 14:00
on $GL 4 10:00 4 14:00
on $CLEAN 4 10:00 4 14:00
EOF
pb_clock '2026-10-30 18:00'
pass
expect_last '5 nowych urządzeń od 10:00.'
echo ok

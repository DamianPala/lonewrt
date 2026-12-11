# R127: the chat gets one `Internet via backup Wi-Fi` per failure, with the network's name, since when 4G
# is down and that the router returns to 4G by itself. A move to another network and a rejoin after a
# ladder restart send nothing; the sent mark (key backup of outage-sent) is on flash and survives a
# restart of the bot and of the router. A click's join before the record exists sends the message too,
# once, and the record that opens later does not send it again. A network name is literal text.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''
passes 2

hex_of() { printf '%s' "$1" | hexdump -v -e '/1 "%02x"'; }
# bk_on NAME DOWN NTP: the repair's status with a backup network in use (R128a, B3's lines)
bk_on() {
    printf 'time=%s\nresult=offline\nnetwork=LTE\nradio=unknown\n' "$(cat "$T/wall")" >/tmp/lw-link.status
    printf 'backup=%s\nbackup_since=%s\ndown_since=%s\ndown_ntp=%s\n' "$(hex_of "$1")" \
        "$(cat "$T/wall")" "$2" "$3" >>/tmp/lw-link.status
}
bk_off() { printf 'time=%s\nresult=offline\nnetwork=LTE\nradio=unknown\n' "$(cat "$T/wall")" >/tmp/lw-link.status; }
rec_state() {
    printf 'cycles=%s\nreboots=%s\nclass=hang\npassive=0\nuptime=900\n' "$1" "$2" >/etc/wwan-recover.state
}
sent_has_backup() { grep -l 'Internet via backup Wi-Fi' "$G"/sent/*.text 2>/dev/null | wc -l | tr -d ' '; }

# --- a cycle joins in the failure's second cycle: one message, once
wall_set '2026-11-07 14:20'
start=$(cat "$T/wall")
rec_state 1 0
pass
wall_set '2026-11-07 14:25'
rec_state 2 0
rec_open "$start"
pass
expect_sent 0
bk_on 'Cafe Wi-Fi' "$start" 1
pass
expect_sent 1
lw_expect_eq "$(last_text)" "🟠 Internet via backup Wi-Fi
Network: Cafe Wi-Fi
4G down since today 14:20.
The router returns to 4G by itself." "the message"
lw_expect_grep /etc/lw-notify/outage-sent "^backup=$start$"
passes 5
lw_expect_eq "$(sent_has_backup)" 1 "one message while the network stays"

# --- a move to another backup network: nothing
bk_on 'Other net' "$start" 1
passes 3
lw_expect_eq "$(sent_has_backup)" 1 "a move to another network sends nothing"
# the network is left and joined again in the same failure (a ladder restart in between is below)
bk_off
passes 2
bk_on 'Cafe Wi-Fi' "$start" 1
passes 3
lw_expect_eq "$(sent_has_backup)" 1 "a rejoin sends nothing"

# --- a ladder restart: RAM and the clock go, the record and the mark stay; the rejoin sends nothing
rec_state 3 1
lw_reboot_sim 90
ntp_on
wall_set '2026-11-07 14:55'
passes 3
bk_on 'Cafe Wi-Fi' "$start" 1
passes 3
lw_expect_eq "$(sent_has_backup)" 1 "a rejoin after a ladder restart sends nothing"
lw_expect_grep /etc/lw-notify/outage-sent "^backup=$start$"

# --- the failure ends and a new one begins: its message is sent again
bk_off
rec_close "$start" 1 2400
rm -f /etc/wwan-recover.state
passes 3
n=$(sent)
wall_set '2026-11-07 16:00'
start2=$(cat "$T/wall")
rec_state 1 0
pass
wall_set '2026-11-07 16:05'
rec_state 2 0
rec_open "$start2"
pass
bk_on 'Cafe Wi-Fi' "$start2" 0
pass
lw_expect_eq "$(sent_has_backup)" 2 "a new failure sends its own message"
lw_expect_eq "$(sent)" $((n + 1)) "one message for the new failure"
# the clock was not set when 4G went down: the time carries the mark of R40b
case $(last_text) in *'4G down since ~'*) ;; *) lw_fail "no ~ for an unsynced start: $(last_text)" ;; esac
lw_expect_grep /etc/lw-notify/outage-sent "^backup=$start2$"
lw_expect_grep /etc/lw-notify/outage-sent "^back=$start$"

# --- the router restarts again in this failure: no second message after the restart either
lw_reboot_sim 90
ntp_on
passes 3
bk_on 'Cafe Wi-Fi' "$start2" 0
passes 3
lw_expect_eq "$(sent_has_backup)" 2 "no message after a restart of the router"

# --- a click joins before the record exists (R131b): one message with the time of the click's check,
# and the record that opens later does not send it again
rm -f /etc/lw-link.outage /etc/wwan-recover.state /etc/lw-notify/outage-sent
rm -r -f /tmp/lw-notify
lw_reboot_sim 90
ntp_on
passes 3
n=$(sent)
wall_set '2026-11-08 09:00'
click=$(cat "$T/wall")
bk_on 'Cafe Wi-Fi' "$click" 1
passes 2
lw_expect_eq "$(sent)" $((n + 1)) "a click's join before any record"
case $(last_text) in *'4G down since today 09:00.'*) ;; *) lw_fail "time of the click: $(last_text)" ;; esac
passes 3
lw_expect_eq "$(sent)" $((n + 1)) "the click's message is sent once"
wall_set '2026-11-08 09:10'
rec_state 2 0
rec_open "$(date -u -d '2026-11-08 09:05:00' +%s)"
passes 3
lw_expect_eq "$(sent)" $((n + 1)) "the record that opens later sends nothing"
lw_expect_grep /etc/lw-notify/outage-sent "^backup=$(date -u -d '2026-11-08 09:05:00' +%s)$"

# --- a click, then the run that opens the record moves to another network (its 4G-down time is the
# record's) before the bot looks: still one message. A click whose failure ended does not cover the next.
rm -f /etc/lw-link.outage /etc/wwan-recover.state /etc/lw-notify/outage-sent
rm -r -f /tmp/lw-notify
lw_reboot_sim 90
ntp_on
passes 3
n=$(sent)
wall_set '2026-11-08 12:00'
bk_on 'Cafe Wi-Fi' "$(cat "$T/wall")" 1
passes 2
wall_set '2026-11-08 12:10'
s=$(date -u -d '2026-11-08 12:05:00' +%s)
rec_state 2 0
rec_open "$s"
bk_on 'Other net' "$s" 1
passes 3
lw_expect_eq "$(sent)" $((n + 1)) "a move as the record opens sends nothing"
lw_expect_grep /etc/lw-notify/outage-sent "^backup=$s$"
rm -f /etc/lw-link.outage /etc/wwan-recover.state
wall_set '2026-11-08 13:00'
bk_on 'Cafe Wi-Fi' "$(cat "$T/wall")" 1
passes 2
bk_off
passes 2
wall_set '2026-11-08 13:15'
s=$(cat "$T/wall")
rec_state 2 0
rec_open "$s"
bk_on 'Cafe Wi-Fi' "$s" 1
passes 2
lw_expect_eq "$(sent)" $((n + 3)) "a new failure after a click's ended one sends its own message"

# --- a message that cannot be sent waits and goes once, in the queue (R34a)
rm -f /etc/lw-link.outage /etc/wwan-recover.state /etc/lw-notify/outage-sent
rm -r -f /tmp/lw-notify
bk_off
lw_reboot_sim 90
ntp_on
passes 3
echo down >"$G/net"
wall_set '2026-11-09 08:00'
start3=$(cat "$T/wall")
rec_state 2 0
rec_open "$start3"
bk_on 'Cafe Wi-Fi' "$start3" 1
n=$(sent)
passes 3
lw_expect_eq "$(sent)" "$n" "nothing sent while Telegram is unreachable"
echo up >"$G/net"
passes 3
lw_expect_eq "$(sent)" $((n + 1)) "the queued message goes when Telegram is back"
expect_last 'Internet via backup Wi-Fi'

# --- R127: the name is literal text. Markup characters, quotes, a tag, an entity, a time marker
# and an ampersand reach the chat as they are written (the fake Bot API refuses markup it cannot parse)
# shellcheck disable=SC2016  # the backticks are part of a hostile name
for name in '<b>Home & "Away"</b>' "Bob's <i>net" '&amp; &lt;x&gt;' '*_[x](y)`z`'; do
    rm -f /etc/lw-link.outage /etc/lw-notify/outage-sent
    rm -r -f /tmp/lw-notify
    lw_reboot_sim 90
    ntp_on
    passes 3
    wall_set '2026-11-09 10:00'
    s=$(cat "$T/wall")
    rec_state 2 0
    rec_open "$s"
    n=$(sent)
    bk_on "$name" "$s" 1
    passes 2
    lw_expect_eq "$(sent)" $((n + 1)) "message for '$name'"
    lw_expect_eq "$(plain_of "$(last_text)" | sed -n 2p)" "Network: $name" "literal name '$name'"
    lw_expect_eq "$(mode_of "$(sent)")" HTML "parse mode for '$name'"
done
# a time marker in the name is defused (R39f): it shows as written, never as a time
rm -f /etc/lw-link.outage /etc/lw-notify/outage-sent
rm -r -f /tmp/lw-notify
lw_reboot_sim 90
ntp_on
passes 3
wall_set '2026-11-09 11:00'
s=$(cat "$T/wall")
rec_state 2 0
rec_open "$s"
bk_on 'a@@TL:2026-01-01 10:00@@b' "$s" 1
passes 2
case $(last_text) in *'2026-01-01'*) ;; *) lw_fail "the marker was resolved: $(last_text)" ;; esac
case $(last_text) in *'Network: a@ @TL:2026-01-01 10:00@@b'*) ;; *) lw_fail "marker not defused: $(last_text)" ;; esac
expect_all_html
# R148f: a new backup use while data is off names the deliberate stop.
mkdir -p /etc/lw-data
echo off >/etc/lw-data/off
rm -f /etc/lw-link.outage /etc/lw-notify/outage-sent /tmp/lw-notify/backup_sent
wall_add 600
bk_on 'Saved Wi-Fi' "$(cat "$T/wall")" 1
passes 2
case $(last_text) in *'4G off by SMS.'*) ;; *) lw_fail 'R148f backup message' ;; esac
rm -f /etc/lw-data/off
echo ok

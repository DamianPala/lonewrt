# Helpers for the presence tests of the bot (tests/notify/presence-*.sh), sourced after
# tests/lib.sh and tests/notify/helpers.inc. The real lw-presence runs on a made-up history; the
# devices and their MACs are fake. Time is UTC, the days count from Monday 2026-10-26 (day 0), so
# day 6 is 1 Nov and day 30 is 25 Nov 2026. Not a test itself (no .sh suffix).
# shellcheck shell=sh
# shellcheck source=tests/presence/helpers.inc
. /fw/tests/presence/helpers.inc

# the presence helpers count from another Monday and in another zone: the bot tests use UTC
PR_D0=$(($(date -u -d 2026-10-26 +%s) / 300))
PR_E0=$((PR_D0 * 300))
export LW_PRESENCE_TZ=UTC0

# pb_setup [BOT_LANG]: the bot's fixture with presence on and the alerts off, an empty history, the
# clock at 25 Nov 2026 14:00 (both clocks), the QR/picture stand-ins on (pictures work)
pb_setup() {
    # a test builds several fixtures one after the other: nothing of the last one stays
    rm -rf "$G" /tmp/lw-notify /etc/lw-notify "$T/qr" "$T/pr"
    notify_setup
    rm -rf /tmp/lw-presence /etc/lw-presence
    mkdir -p "$T/pr/ap" /var/state /etc/crontabs
    : >/etc/crontabs/root
    : >/etc/config/lw_state
    uci set lw_state.settings=settings
    uci set lw_state.settings.presence=1
    uci set lw_state.settings.alert_arrived=0
    uci set lw_state.settings.alert_empty=0
    [ -z "${1:-}" ] || uci set "lw_state.settings.lang=$1"
    uci commit lw_state
    export LW_PRESENCE_LEASES="$T/leases"
    qr_on
    pb_clock '2026-11-25 14:00'
    lw-presence start
    # the first passes start the service's state (the backlog of the chat is skipped)
    passes 2
}

# pb_clock "YYYY-MM-DD hh:mm": the bot's clock and the recorder's
pb_clock() {
    wall_set "$1"
    pr_now "$(date -u -d "$1:00" +%s)"
}

# colon(MAC12): aa:bb:cc:dd:ee:ff
pb_colon() { echo "$1" | sed 's/../&:/g; s/:$//'; }

# pb_fixture: a month of fake data to 25 Nov 14:00. A TV (home device) the whole time; guest phones in
# eight stays of one night in November (arrive 20:00, leave 10:00 next day: 2 Nov, 5, 8, 11, 14, 17,
# 20, 23; on 14 Nov two phones with the same name), four short visits (4, 7, 10, 13 Nov, 14:00 to 17:00), and five runs without samples: 1 Nov
# whole day, 4 Nov 01:00 to 03:00, 16 Nov whole day, 19 Nov 03:00 to 07:00, 22 Nov 22:00 to 23 Nov
# 07:00. October has the TV only (no guest), samples from day 0.
pb_fixture() {
    lease_set "$(pb_colon $TV) 192.168.1.20 TV-living-room" "$(pb_colon $GA) 192.168.1.21 iPhone-13" \
        "$(pb_colon $GB) 192.168.1.22 iPhone-13" "$(pb_colon $GC) 192.168.1.23 Galaxy-A54"
    {
        echo "up 0 00:00 6 00:00"
        echo "up 7 00:00 9 01:00"
        echo "up 9 03:00 21 00:00"
        echo "up 22 00:00 24 03:00"
        echo "up 24 07:00 27 22:00"
        echo "up 28 07:00 30 14:00"
        echo "on $TV 0 00:00 6 00:00"
        echo "on $TV 7 00:00 9 01:00"
        echo "on $TV 9 03:00 21 00:00"
        echo "on $TV 22 00:00 24 03:00"
        echo "on $TV 24 07:00 27 22:00"
        echo "on $TV 28 07:00 30 14:00"
        # stays, a guest phone each time: arrive on day D at 20:00, leave on day D+1 at 10:00
        for d in 7 10 13 16 19 22 25 28; do
            m=$GA
            [ $((d % 2)) = 0 ] || m=$GB
            echo "on $m $d 20:00 $((d + 1)) 10:00"
        done
        echo "on $GA 19 20:00 20 10:00"
        for d in 9 12 15 18; do echo "on $GC $d 14:00 $d 17:00"; done
        # PB_EXTRA: more plan lines of the test
        [ -z "${PB_EXTRA:-}" ] || printf '%s\n' "$PB_EXTRA"
    } | pr_load
    lw-presence class "$TV" home
}

# pb_ask [TEXT]: the command; returns after the pass that answered it (the message number is in $PB_M)
pb_ask() {
    PB_N=$(sent)
    tg_push "$TG_CHAT" "${1:-/presence}"
    pass
    PB_M=$(sent)
}

# pb_ready: the recorder's cache is made (a detached build may still run); fails the test after 30 s
pb_ready() {
    _pw=0
    until lw-presence ready; do
        [ "$_pw" -lt 30 ] || lw_fail "the presence cache did not get ready"
        sleep 1
        _pw=$((_pw + 1))
    done
}

# ppm_dim / ppm_px X Y: the size "W H" of the newest picture the cjpeg stand-in got, and the colour of
# the pixel (X, Y) as "R G B" (the P3 file, one scanline per row)
ppm_dim() { sed -n '2p' "$T/qr/pic/last.ppm"; }
ppm_px() {
    awk -v x="$1" -v y="$2" 'NR == 2 { w = $1 } NR > 3 && NR - 4 == y { print $(3 * x + 1), $(3 * x + 2), $(3 * x + 3); exit }' \
        "$T/qr/pic/last.ppm"
}
# ppm_box X0 Y0 X1 Y1: the different colours in that box of the newest picture, one "R G B" per line
ppm_box() {
    awk -v x0="$1" -v y0="$2" -v x1="$3" -v y1="$4" \
        'NR > 3 { y = NR - 4; if (y < y0 || y > y1) next; for (x = x0; x <= x1; x++) print $(3 * x + 1), $(3 * x + 2), $(3 * x + 3) }' \
        "$T/qr/pic/last.ppm" | sort -u
}
# ppm_has X0 Y0 X1 Y1 COLOUR: the colour ("R G B") is in the box
ppm_has() { ppm_box "$1" "$2" "$3" "$4" | grep -qx "$5"; }
# pic_n: how many pictures went through cjpeg (presence views)
pic_n() { find "$T/qr/pic" -name '*.dim' 2>/dev/null | wc -l | tr -d ' '; }

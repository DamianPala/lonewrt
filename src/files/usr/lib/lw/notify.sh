# Telegram notifications (SPEC R34 to R38, D43 to D48): the code behind /usr/sbin/lw-notify.
# Sourced after /usr/lib/lw/common.sh. POSIX sh for busybox ash; every name has the nt_ prefix.
# shellcheck disable=SC2034,SC2153  # settings read by /usr/sbin/lw-notify; NT_CB* are set there
#
# Files: $NT_DIR on flash holds what must survive a reboot (keys of the SMS already handled, the
# send queue, the low-balance memory, the outage record) and is written
# only for a new SMS, a sent message, a changed balance, the start and end of an outage, its 2G
# message, a change of the 2G switch, the note of a restart asked in the chat, the one-time flag and
# the reset note of the keyboard message, the DHCP names (at most once a day, devices.sh) and the
# names the owner gave to devices (only when one changes, names.sh) (R34c,
# R37c, R37e, R37f, R40a, R44b, R45a, R50a). $NT_RUN in RAM holds the Bot API offset, the poll schedule, the link state, the reason of
# this boot, what the outage tracker saw since the boot and the restart question waiting for its
# answer.
# The bot token sits in the API URL only. Neither the URL nor uclient-fetch's stderr is ever
# logged or sent, so the token never reaches syslog or a reply (R34d).

NT_TAG=lw-notify
NT_DIR=${LW_NOTIFY_DIR:-/etc/lw-notify}
# R104n: the most messages the queue on flash keeps while Telegram cannot be reached
NT_QUEUE_MAX=${LW_NOTIFY_QUEUE_MAX:-50}
NT_DROP_KEY=dropped
# R104u: how long a failed mark of a Tailscale message waits before the next try
NT_TS_MARK_BACKOFF=${LW_NOTIFY_TS_MARK_BACKOFF:-3600}
NT_RUN=${LW_NOTIFY_RUN:-/tmp/lw-notify}
NT_API=${LW_TG_API:-https://api.telegram.org}
# Clock for the schedule and the /balance windows; uptime, because the router has no RTC (D9)
NT_CLOCK=${LW_NOTIFY_CLOCK:-/proc/uptime}
NT_SIGLOG=/tmp/lw-signal.log
NT_EDGE=/tmp/lw-edge
NT_RECOVER_STATE=/etc/wwan-recover.state
# Wall clock in epoch seconds; tests move it through a file. There is no RTC (D9): the clock is
# right only after ntpd synced it. OpenWrt's own hotplug script 25-dnsmasqsec creates this RAM file
# on the first "stratum" event of busybox ntpd, which fires when it first syncs (it is how dnsmasq
# learns that DNSSEC dates are valid), and /var is RAM, so a reboot removes it again.
NT_WALL=${LW_NOTIFY_WALL:-}
NT_NTP=${LW_NOTIFY_NTP:-/var/state/dnsmasqsec}
NT_OUT_SENT=$NT_DIR/outage-sent
# Present = the 2G backup message is off (R37c); it follows the saved bot state (D359).
NT_NO2G=$NT_DIR/no-2g
# Who asked for the last restart from the chat, and when (R45a); present from the tap to the message
# after the boot
NT_RB=$NT_DIR/reboot
# The mark of the change guard's message (R146): written by /usr/sbin/lw-guard before its restart, deleted
# once the message is sent
NT_GUARD_MARK=${LW_GUARD_DIR:-/root/lw-guard}/mark
# Changes at every boot: tells a restart that happened from one that did not (R45a)
NT_BOOT_ID=${LW_NOTIFY_BOOT_ID:-/proc/sys/kernel/random/boot_id}
# Seconds; tests shorten them through the environment
NT_POLL=${LW_NOTIFY_POLL:-15}
NT_FULL_EVERY=${LW_NOTIFY_FULL_EVERY:-20}
NT_LONGPOLL=${LW_NOTIFY_LONGPOLL:-10}
NT_HTTP_LIMIT=${LW_NOTIFY_HTTP_LIMIT:-15}
NT_AT_LIMIT=${LW_NOTIFY_AT_LIMIT:-10}
NT_READ_LIMIT=${LW_NOTIFY_READ_LIMIT:-20}
NT_SEND_LIMIT=${LW_NOTIFY_SEND_LIMIT:-30}
# Reads of the SMS list in a row that must fail before the owner is told (R34h)
NT_BAD_LIST=3
# R26g, D484: trigger lw-sms-clean when ME nears its 50-slot limit, at most once per 10 min
NT_CLEAN_AT=${LW_NOTIFY_CLEAN_AT:-40}
NT_CLEAN_EVERY=${LW_NOTIFY_CLEAN_EVERY:-600}
NT_CLEAN_BIN=${LW_NOTIFY_CLEAN_BIN:-/usr/sbin/lw-sms-clean}
NT_BALANCE_WAIT=${LW_NOTIFY_BALANCE_WAIT:-120}
NT_DOWN_GRACE=${LW_NOTIFY_DOWN_GRACE:-120}
# The restart question stands for this long (R45); the message after the boot waits for ntpd this
# long (uptime) before it gives the break as an estimate (R45a)
NT_RB_TTL=${LW_NOTIFY_REBOOT_TTL:-60}
NT_RB_WAIT=${LW_NOTIFY_REBOOT_WAIT:-120}
# Seconds from the tap to the kernel start (shutdown, bootloader); only used for the estimate of the
# break when the clock was not synced at one end, which has no RTC to measure it (D9)
NT_RB_GAP=40
# Bytes per bot reply; Telegram takes up to 4096 characters per message
NT_CHUNK=3500
# The service of a tailscale image and how long the bot waits for its link (R65a: a command answers
# within 30 s; the service itself waits at most 25 s for Tailscale, R72a)
NT_TS_BIN=${LW_TS_BIN:-/usr/sbin/lw-tailscale}
NT_TS_LIMIT=${LW_NOTIFY_TS_LIMIT:-27}
# No preview card for a login page (D140); the button asks for a new link by callback, as a URL button
# would only repeat the link already in the text (R65a)
NT_TS_NOPREV='&link_preview_options=%7B%22is_disabled%22%3Atrue%7D'
# nt_ts_btn: the button of the link message, in the chat's language
nt_ts_btn() { printf '{"inline_keyboard":[[%s]]}' "$(nt_btn "$(nt_t ts.b.link)" ts:link)"; }
# nt_help (R37): what each button does, in the order and with the emoji of the keyboard. The
# Balance line names the operator of the preset (R47); without a preset the check does not exist
# for this SIM (R47a), and the footer leaves the low-balance message out, as it does when the
# profile has no threshold (the message is off then, as /alerts says). The two presence messages are
# named only while they are on (R85).
nt_help() {
    if nt_preset_ok; then
        _hb=$(nt_t help.balance "$(nt_h "$NT_P_NAME")")
    else
        _hb=$(nt_t help.balance.na)
    fi
    _hf=$(nt_t help.f.sms)
    if [ -n "$NT_LOW" ] && nt_preset_ok; then _hf="$_hf, $(nt_t help.f.low)"; fi
    _hf="$_hf, $(nt_t help.f.back), $(nt_t help.f.2g)"
    ! nt_pa_on arrived || _hf="$_hf, $(nt_t help.f.arr)"
    ! nt_pa_on empty || _hf="$_hf, $(nt_t help.f.emp)"
    printf '%s\n' "$(nt_t help.head)" "$(nt_t help.status)" "$(nt_t help.wifi)" \
        "$(nt_t help.devices)" "$(nt_t help.presence)" "$(nt_t help.speed)" "$_hb" \
        "$(nt_t help.sms)"
    # R69c: a tailscale image's line, in the keyboard's order (D162)
    ! nt_ts_image || printf '%s\n' "$(nt_t help.tailscale)"
    printf '%s\n' "$(nt_t help.settings)" "$(nt_t help.restart)" '' "$(nt_t help.foot "$_hf")"
}
# An inline keyboard with no buttons: sent with an edited text, it removes the old buttons
NT_NOKB='&reply_markup=%7B%22inline_keyboard%22%3A%5B%5D%7D'
# Sent once after the first start of the image, and again after a reset or a new flash, which remove
# $NT_DIR (R37e, D64). The flag is written only after Telegram took the message.
NT_KB_FLAG=$NT_DIR/keyboard
# nt_kb_btn KEY: one button of the reply keyboard, its label from the dictionary (kb.<key>, R91a).
nt_kb_btn() { printf '{"text":"%s"}' "$(nt_json "$(nt_t "kb.$1")")"; }

# nt_kb_json: the reply keyboard (R37e, D64, D239), always shown, sized to its buttons, in the chat's
# language: rows of 4, 3 and 3 buttons, and in a tailscale image (R69c, D162) 4, 4 and 3, which keeps
# the height of 3 rows (a fourth would cover too much of the chat). A press arrives as a normal
# message with the button's text, so every label stands for one command (nt_buttons_load).
nt_kb_json() {
    _kr2="$(nt_kb_btn speed),$(nt_kb_btn balance),$(nt_kb_btn sms)"
    ! nt_ts_image || _kr2="$_kr2,$(nt_kb_btn tailscale)"
    printf '{"keyboard":[[%s,%s,%s,%s],[%s],[%s,%s,%s]],' "$(nt_kb_btn status)" \
        "$(nt_kb_btn wifi)" "$(nt_kb_btn devices)" "$(nt_kb_btn presence)" "$_kr2" \
        "$(nt_kb_btn settings)" "$(nt_kb_btn restart)" "$(nt_kb_btn help)"
    printf '"is_persistent":true,"resize_keyboard":true}'
}

# nt_kb_sig_get: a short fingerprint of the keyboard of this image and language, in NT_KB_SIG (a
# global, computed once per language: the flag on flash holds the fingerprint of the keyboard the chat
# got last, R37h).
nt_kb_sig_get() {
    [ -n "$NT_KB_SIG" ] || NT_KB_SIG=$(nt_kb_json | md5sum | cut -c1-16)
}

# The labels of the earlier images that a chat may still show (0.7.0: the button of /alerts, which
# the keyboard has no more). A tap on one still runs its command (R91e).
NT_BUTTONS_OLD='🔔 Alerts|/alerts'
# label|command of every button of every shipped language and of the old ones, read with the variation
# selector U+FE0F removed from both sides (nt_fe_strip); filled by nt_buttons_load.
NT_BUTTONS_BARE=
# U+FE0F as the three bytes of its UTF-8 form: Telegram clients send an emoji such as the envelope
# with or without it, and a label must match either way
NT_FE=$(printf '\357\270\217')

# nt_lower TEXT: lower case for ASCII. busybox tr mangles [:upper:] (measured on 25.12.6:
# /Status -> /Statls), so the range is spelled out.
# shellcheck disable=SC2018,SC2019
nt_lower() { printf '%s' "$1" | tr 'A-Z' 'a-z'; }

# nt_digits TEXT: the digits of a phone number without a leading 00 (R46: "+48 000 000 001" and
# "0048000000001" are one number); the form a list entry and a reply number are kept in.
nt_digits() {
    printf '%s' "$1" | tr -cd '0-9' | sed 's/^00//'
}

# nt_core TEXT: the digits of a sender without a leading 00 or a single leading 0 (national form),
# the form compared against the end of a list entry (R46: 067000001 is the tail of +38267000001).
nt_core() {
    printf '%s' "$1" | tr -cd '0-9' | sed 's/^00//; t; s/^0//'
}

# nt_config: token, chat, threshold, router name and the SMS admins from uci. NT_TG is 1 with both token and chat
# (D43); NT_ADMINS lists the admin numbers as digits, space separated (R46). NT_SMS_AGE and
# NT_SMS_DAY are the REBOOT limits of R46b (minutes, restarts per day); NT_REMOTE is 1 when remote
# SIM control is on (R132a). Fails when neither channel
# is on, so the service does nothing at all (R38a, R46d). An entry with fewer than 6 digits is
# dropped (it could only match a short code such as 1466); one with 6 or 7 is kept, though no
# sender can match it (the sender needs 8 digits), so the init script and this test agree.
nt_config() {
    NT_TOKEN=$(uci -q get lonewrt.notify.token)
    NT_CHAT=$(uci -q get lonewrt.notify.chat)
    NT_LOW=$(uci -q get lonewrt.notify.low_balance)
    # the name that starts every SMS reply (R48); the profile requires one, the default is a net
    NT_NAME=$(uci -q get lonewrt.notify.router_name)
    NT_NAME=${NT_NAME:-Router}
    NT_TG=0
    [ -z "$NT_TOKEN" ] || [ -z "$NT_CHAT" ] || NT_TG=1
    NT_ADMINS=
    for _ae in $(uci -q get lonewrt.notify.sms_admins | tr ',' ' '); do
        _ar=$(printf '%s' "$_ae" | tr -cd '0-9')
        [ "${#_ar}" -ge 6 ] && [ "${#_ar}" -le 15 ] || continue
        NT_ADMINS="$NT_ADMINS $(nt_digits "$_ae")"
    done
    NT_SMS_AGE=$(nt_posint "$(uci -q get lonewrt.notify.sms_reboot_max_age)" 10)
    NT_SMS_DAY=$(nt_posint "$(uci -q get lonewrt.notify.sms_reboot_max_day)" 5)
    # R132a: remote SIM control needs SMS control (an admin) and the profile's SMS_REMOTE_SIM
    NT_REMOTE=0
    [ -z "$NT_ADMINS" ] || [ "$(uci -q get lonewrt.notify.sms_remote_sim)" != 1 ] || NT_REMOTE=1
    [ "$NT_TG" = 1 ] || [ -n "$NT_ADMINS" ]
}

# nt_posint VALUE DEFAULT: VALUE when it is a positive integer, else DEFAULT.
nt_posint() {
    case $1 in
        '' | *[!0-9]* | 0*) echo "$2" ;;
        *) echo "$1" ;;
    esac
}

nt_now() { cut -d. -f1 "$NT_CLOCK"; }

nt_wall() {
    if [ -n "$NT_WALL" ]; then head -n 1 "$NT_WALL"; else date +%s; fi
}

# nt_clock_ok: ntpd has synced the clock since the boot.
nt_clock_ok() { [ -f "$NT_NTP" ]; }

# nt_local EPOCH: "YYYY-MM-DD hh:mm" in the router's zone (date reads the uci system zone).
nt_local() { date -d "@$1" '+%Y-%m-%d %H:%M'; }

# nt_wallstr "MM/DD/YY hh:mm:ss": the modem's time as "20YY-MM-DD hh:mm" (the modem's own zone is
# the router's), empty when the time is missing.
nt_wallstr() {
    printf '%s\n' "$1" | awk '{ if (split($1, d, "/") == 3 && split($2, t, ":") >= 2)
        printf "20%s-%s-%s %s:%s\n", d[3], d[1], d[2], t[1], t[2] }'
}

# nt_when "YYYY-MM-DD hh:mm": a time marker the sender turns into "today 11:11" at the moment of
# sending, so a message that waited in the queue past midnight still says the right day. No time
# gives "unknown".
nt_when() {
    case $1 in
        [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]\ [0-9][0-9]:[0-9][0-9])
            printf '@@TL:%s@@' "$1"
            ;;
        *) nt_t w.unknown ;;
    esac
}

# nt_defuse TEXT (R39f): TEXT from outside (an SMS, a sender, a first name, a speed test server) with
# every "@@T" written as "@ @T", so nt_resolve cannot take it for a time marker; the result is in
# NT_DEF (a global, so a text keeps its trailing new lines). One pass, left to right: the result
# holds no "@@T" (a space always stands between the two at signs and the T).
nt_defuse() {
    _dfr=$1
    _dfo=
    while :; do
        case $_dfr in
            *'@@T'*)
                _dfo=$_dfo${_dfr%%'@@T'*}'@ @T'
                _dfr=${_dfr#*'@@T'}
                ;;
            *) break ;;
        esac
    done
    NT_DEF=$_dfo$_dfr
}

# nt_h TEXT (R37g): TEXT as Telegram's HTML takes it, & < > written as entities. Every piece of text
# the bot's code did not write itself goes through here before it is put into a message: SMS texts
# and senders, DHCP names, network names and keys, names of people, operator names, whatever uci or
# a file holds. The tags of the messages are written by the code and stand only around such text.
nt_h() { printf '%s' "$1" | nt_hf; }

# nt_hf: nt_h for a stream of lines.
nt_hf() { sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }

# nt_hfd: nt_hf for the lines of the device list, which also must not carry a time marker (R39f): what
# nt_defuse does, as sed does it (every "@@T" gets a space, left to right, so none is left).
nt_hfd() { sed 's/@@T/@ @T/g' | nt_hf; }

# nt_hd TEXT: nt_h for the texts that also must not carry a time marker (R39f).
nt_hd() {
    nt_defuse "$1"
    nt_h "$NT_DEF"
}

# nt_plain HTML (R37g): the text of a message as plain text, for the message Telegram refused as
# HTML: a quote ends its line, tags are gone, entities are the characters (& last, so that a written
# "&lt;" stays what it says).
nt_plain() {
    printf '%s\n' "$1" |
        sed 's|</blockquote>\(.\)|\n\1|g; s/<[^>]*>//g; s/&lt;/</g; s/&gt;/>/g; s/&amp;/\&/g'
}

# nt_resolve TEXT: the time markers as words, in the chat's language (R91: today, yesterday and the
# months come from the dictionary). Today and yesterday only when the clock is right (ntpd synced
# it); otherwise the plain date, which is the modem's time and still true.
nt_resolve() {
    case $1 in
        *'@@T'*) ;;
        *)
            printf '%s\n' "$1"
            return 0
            ;;
    esac
    _t=$(nt_wall)
    _rel=0
    ! nt_clock_ok || _rel=1
    printf '%s\n' "$1" | RS_TODAY=$(nt_t time.today) RS_YDAY=$(nt_t time.yesterday) \
        RS_MON=$(nt_t time.months) awk -v today="$(date -d "@$_t" +%Y-%m-%d)" \
        -v yday="$(date -d "@$((_t - 86400))" +%Y-%m-%d)" -v rel="$_rel" '
        BEGIN { split(ENVIRON["RS_MON"], mon, " ") }
        {
            out = ""; rest = $0
            while (match(rest, /@@TL:[0-9-]+ [0-9:]+@@/)) {
                d = substr(rest, RSTART + 5, 10)
                hm = substr(rest, RSTART + 16, 5)
                if (rel && d == today) w = ENVIRON["RS_TODAY"] " " hm
                else if (rel && d == yday) w = ENVIRON["RS_YDAY"] " " hm
                else {
                    split(d, p, "-")
                    w = (p[3] + 0) " " mon[p[2] + 0] " "
                    if (rel && p[1] != substr(today, 1, 4)) w = w p[1] " "
                    w = w hm
                }
                out = out substr(rest, 1, RSTART - 1) w
                rest = substr(rest, RSTART + RLENGTH)
            }
            print out rest
        }'
}

# nt_span_en SECONDS: "12 min", "2 h 05 min", "3 d 4 h", in English whatever the chat's language: the
# SMS replies stay English ASCII (R91d).
nt_span_en() {
    awk -v s="$1" 'BEGIN {
        m = int(s / 60 + 0.5); if (m < 1) m = 1
        if (m < 60) printf "%d min\n", m
        else if (m < 1440) printf "%d h %02d min\n", int(m / 60), m % 60
        else printf "%d d %d h\n", int(m / 1440), int(m % 1440 / 60) }'
}

# nt_span SECONDS: the same in the chat's language (R91): "12 min", "2 h 05 min", "3 d 4 h".
nt_span() {
    _sm=$(awk -v s="$1" 'BEGIN { m = int(s / 60 + 0.5); if (m < 1) m = 1; printf "%d", m }')
    if [ "$_sm" -lt 60 ]; then
        nt_t span.min "$_sm"
    elif [ "$_sm" -lt 1440 ]; then
        nt_t span.hmin "$((_sm / 60))" "$(printf '%02d' $((_sm % 60)))"
    else
        nt_t span.dh "$((_sm / 1440))" "$((_sm % 1440 / 60))"
    fi
}

# nt_get FILE [DEFAULT]: the integer in the first line of FILE (every state file holds one), or
# DEFAULT when FILE is missing or holds anything else, so a damaged file cannot stop the loop.
nt_get() {
    _v=$(head -n 1 "$1" 2>/dev/null)
    case ${_v#-} in
        '' | *[!0-9]*) echo "${2:-}" ;;
        *) echo "$_v" ;;
    esac
}

# nt_nap SECONDS: a sleep the TERM trap of the service loop can cut short.
nt_nap() {
    sleep "$1" &
    NT_NAP=$!
    wait "$NT_NAP"
    NT_NAP=
}

# nt_urlencode TEXT [ascii|raw]: application/x-www-form-urlencoded, byte by byte (busybox has no od).
# Telegram takes UTF-8 only (R34e). sms_tool prints the code points U+0080..U+00FF as one raw
# byte (Latin-1), so a byte that is not part of a valid UTF-8 sequence (RFC 3629: no overlong
# forms, no surrogates, nothing above U+10FFFF, no cut-off sequence) goes out as the UTF-8 of
# that code point; valid UTF-8 passes unchanged. Done here, at the last step, so the queue files
# and the SMS keys stay as they were read and every text the bot sends is covered. With "ascii"
# every character above U+007F, valid or not, becomes one "?" (R34f). With "raw" the same bytes come
# out as octal escapes (\ooo) for printf, which the parts of a long SMS use (multipart.sh).
nt_urlencode() {
    printf '%s' "$1" | hexdump -v -e '/1 "%02X\n"' | awk -v mode="${2:-}" '
        BEGIN {
            ascii = (mode == "ascii")
            raw = (mode == "raw")
            for (i = 0; i < 256; i++) v[sprintf("%02X", i)] = i
            for (i = 48; i < 58; i++) u[sprintf("%02X", i)] = sprintf("%c", i)
            for (i = 65; i < 91; i++) {
                u[sprintf("%02X", i)] = sprintf("%c", i)
                u[sprintf("%02X", i + 32)] = sprintf("%c", i + 32)
            }
            u["2D"] = "-"; u["2E"] = "."; u["5F"] = "_"; u["7E"] = "~"
        }
        function enc(h) { return (h in u) ? u[h] : "%" h }
        # one byte: percent-encoded, or as an octal escape for printf in "raw" mode
        function emit(c) {
            if (raw) printf "\\%03o", c
            else printf "%s", enc(sprintf("%02X", c))
        }
        function cont(j, lo, hi) { return j <= n && v[b[j]] >= lo && v[b[j]] <= hi }
        # length of the valid UTF-8 sequence starting at byte i, 0 when there is none: the lead
        # byte gives the length and the range of the second byte, the rest are 80..BF
        function seqlen(i,    c, len, lo, hi, k) {
            c = v[b[i]]
            if (c < 128) return 1
            lo = 128; hi = 191
            if (c >= 194 && c <= 223) len = 2
            else if (c >= 224 && c <= 239) {
                len = 3
                if (c == 224) lo = 160
                if (c == 237) hi = 159
            } else if (c >= 240 && c <= 244) {
                len = 4
                if (c == 240) lo = 144
                if (c == 244) hi = 143
            } else return 0
            if (!cont(i + 1, lo, hi)) return 0
            for (k = 2; k < len; k++) if (!cont(i + k, 128, 191)) return 0
            return len
        }
        { b[++n] = $1 }
        END {
            i = 1
            while (i <= n) {
                len = seqlen(i)
                if (len == 1 || (len > 1 && !ascii)) {
                    for (k = 0; k < len; k++) emit(v[b[i + k]])
                    i += len
                } else if (ascii) {
                    printf "?"
                    i += (len > 0) ? len : 1
                } else {
                    c = v[b[i]]
                    if (c < 192) {
                        emit(194)
                        emit(c)
                    } else {
                        emit(195)
                        emit(c - 64)
                    }
                    i++
                }
            }
        }'
}

# nt_api METHOD BODY [WAIT]: one Bot API call with a form-encoded BODY; the answer lands in
# NT_RESP. WAIT is the long-poll time, added to the limit, so a network that never answers ends
# the call within WAIT + NT_HTTP_LIMIT + 2 s and coreutils timeout leaves no process (R38).
# uclient-fetch prints "HTTP error 400" only without -q, and then its stderr also holds the URL
# with the token: the stderr goes to a file in RAM that is deleted at once, and only the status
# number leaves it (R34d). A 400 sets NT_REJECT=1: Telegram answered, so the link is fine and the
# link state does not change (R34f); any other failure is a link failure as before.
nt_api() {
    _body=$NT_RUN/body.$$
    printf '%s' "$2" >"$_body"
    nt_post "$1" "$_body" "${3:-0}"
    _apr=$?
    rm -f "$_body"
    return "$_apr"
}

# nt_post METHOD FILE WAIT [CONTENT_TYPE]: nt_api with the request body already in FILE, which the
# caller deletes; CONTENT_TYPE (the value, "multipart/form-data; boundary=...") replaces the form
# type for a file upload (nt_photo). uclient-fetch sends one Content-Type header either way: a
# header of ours takes the place of its default (measured with the client of OpenWrt 25.12.6,
# tests/hostnet/photo-upload.sh).
nt_post() {
    _limit=$(($3 + NT_HTTP_LIMIT))
    _err=$NT_RUN/err.$$
    (umask 077 && : >"$_err")
    NT_RC=0
    NT_REJECT=
    set -- "$1" "$2" "${4-}"
    NT_RESP=$(
        if [ -n "$3" ]; then
            timeout $((_limit + 2)) uclient-fetch -T "$_limit" -O - --post-file="$2" \
                --header="Content-Type: $3" "$NT_API/bot$NT_TOKEN/$1" </dev/null 2>"$_err"
        else
            timeout $((_limit + 2)) uclient-fetch -T "$_limit" -O - --post-file="$2" \
                "$NT_API/bot$NT_TOKEN/$1" </dev/null 2>"$_err"
        fi
    ) || NT_RC=$?
    _http=$(sed -n 's/^HTTP error \([0-9][0-9]*\).*/\1/p' "$_err" | head -n 1)
    # R37i: the setup calls (botsetup.sh) name the status in their one syslog entry
    NT_HTTP=$_http
    rm -f "$_err"
    _ok=$(printf '%s\n' "$NT_RESP" | jsonfilter -e '@.ok' 2>/dev/null)
    if [ "$NT_RC" = 0 ] && [ "$_ok" = true ]; then
        nt_link_ok
        return 0
    fi
    # R37i: a 403 is a refusal too for the calls of the setup (NT_BS_ON), which are not worth a
    # lost-link entry; for the messages it stays a link failure as before
    _ref=0
    case $_http in
        400) _ref=1 ;;
        403) [ -z "${NT_BS_ON-}" ] || _ref=1 ;;
    esac
    if [ "$NT_RC" = 8 ] && [ "$_ref" = 1 ]; then
        NT_REJECT=1
        nt_link_ok
        return 1
    fi
    [ "$NT_RC" != 0 ] || NT_RC=api
    nt_link_fail
    return 1
}

# nt_call METHOD TEXT [EXTRA]: sendMessage or editMessageText to the configured chat; TEXT is HTML
# (R37g, parse_mode=HTML); EXTRA is more form fields, each starting with "&" (reply_markup,
# message_id). Returns 0 when it went out, 1 when it did not and should be tried again later, 2 when
# Telegram rejected it with a 400 also as plain text and as plain ASCII, so a retry would never help
# (R34f). A 400 for the HTML message is the safety net of R37g: a fault in our own markup must not
# cost an outage or an SMS, so the message goes once more as the plain text it says, tags removed,
# and the fault is logged (no text, no token). The EXTRA fields are ASCII, so they stay as they are.
nt_call() {
    _stx=$(nt_resolve "$2")
    _sch="chat_id=$(nt_urlencode "$NT_CHAT")"
    nt_api "$1" "$_sch&parse_mode=HTML&text=$(nt_urlencode "$_stx")${3-}" && return 0
    [ -n "$NT_REJECT" ] || return 1
    _stx=$(nt_plain "$_stx")
    _scr=0
    nt_api "$1" "$_sch&text=$(nt_urlencode "$_stx")${3-}" || _scr=$?
    if [ "$_scr" != 0 ] && [ -n "$NT_REJECT" ]; then
        nt_api "$1" "$_sch&text=$(nt_urlencode "$_stx" ascii)${3-}" && _scr=0
    fi
    if [ "$_scr" = 0 ]; then
        lw_log "$NT_TAG" "Telegram rejected a message as HTML (HTTP 400), it went out as plain text"
        return 0
    fi
    [ -n "$NT_REJECT" ] || return 1
    return 2
}

# nt_send TEXT [EXTRA]: one message to the chat; the id Telegram gave it is in NT_MSGID after a 0.
nt_send() {
    nt_call sendMessage "$1" "${2-}" || return
    # the message went out: a missing id must not turn that into a failure (and a resend)
    NT_MSGID=$(printf '%s\n' "$NT_RESP" | jsonfilter -e '@.result.message_id' 2>/dev/null) ||
        NT_MSGID=
}

# nt_form_field NAME VALUE BOUNDARY: one text field of a multipart/form-data body on stdout, with
# the CRLF line ends the format demands. VALUE is UTF-8 (a stray Latin-1 byte is repaired as in
# nt_urlencode, R34e); printf and not echo, so no backslash in it is read as an escape.
nt_form_field() {
    nt_utf8 "$2"
    printf -- '--%s\r\nContent-Disposition: form-data; name="%s"\r\n\r\n' "$3" "$1"
    printf '%s\r\n' "$NT_U8"
}

# nt_upload METHOD FIELD FILE NAME TYPE CAPTION MARKUP (R51, R86e, R86f): the file FILE as the multipart
# field FIELD of METHOD (sendPhoto or sendDocument) to the chat, shown under the file name NAME with
# the content type TYPE; CAPTION is HTML (up to 1024 characters, the caller checks; empty: none) and
# MARKUP the JSON of the inline buttons (empty: none). The body is built in a file in RAM (0600, it
# holds the Wi-Fi password in the QR code) and deleted at once; the file goes in as bytes, by cat,
# between printf lines, so nothing in it is read as text. Returns 0 when it went out (the message
# id is in NT_MSGID), 1 when the network or Telegram failed and a retry may work, 2 when Telegram
# answered HTTP 400, which a retry would not change. An upload is not queued: it answers a command
# or a tap, and the answer to a command is not repeated either (nt_send).
nt_upload() {
    _upb=$NT_RUN/upload.$$
    _upd=lw-$(nt_now)-$$
    {
        # R37i: setMyProfilePhoto has no chat; its caller names the one text field it takes instead
        if [ -n "${NT_UP_FIELD-}" ]; then
            nt_form_field "$NT_UP_FIELD" "$NT_UP_VALUE" "$_upd"
        else
            nt_form_field chat_id "$NT_CHAT" "$_upd"
        fi
        if [ -n "$6" ]; then
            nt_form_field parse_mode HTML "$_upd"
            nt_form_field caption "$6" "$_upd"
        fi
        [ -z "$7" ] || nt_form_field reply_markup "$7" "$_upd"
        printf -- '--%s\r\nContent-Disposition: form-data; name="%s"; filename="%s"\r\n' \
            "$_upd" "$2" "$4"
        printf 'Content-Type: %s\r\n\r\n' "$5"
        cat "$3"
        printf '\r\n--%s--\r\n' "$_upd"
    } >"$_upb"
    nt_post "$1" "$_upb" 0 "multipart/form-data; boundary=$_upd"
    _upr=$?
    rm -f "$_upb"
    if [ "$_upr" = 0 ]; then
        NT_MSGID=$(printf '%s\n' "$NT_RESP" | jsonfilter -e '@.result.message_id' 2>/dev/null) ||
            NT_MSGID=
        return 0
    fi
    [ -n "$NT_REJECT" ] || return 1
    return 2
}

# nt_photo FILE TYPE CAPTION [MARKUP [NAME]] (R51, R86f): sendPhoto with the picture in FILE (TYPE
# image/png or image/jpeg); MARKUP the JSON of the inline buttons, NAME the file name shown
# (wifi.png or wifi.jpg by default). Returns as nt_upload.
nt_photo() {
    case $2 in
        image/png) _phn=wifi.png ;;
        image/jpeg) _phn=wifi.jpg ;;
        *) return 2 ;;
    esac
    nt_upload sendPhoto photo "$1" "${5:-$_phn}" "$2" "$3" "${4-}"
}

# nt_document FILE NAME TYPE [CAPTION]: sendDocument with FILE shown as NAME (R86e); the caption is
# HTML. Returns as nt_upload.
nt_document() {
    nt_upload sendDocument document "$1" "$2" "$3" "${4-}" ""
}

# nt_edit MESSAGE_ID TEXT [EXTRA]: new HTML text for a message of the bot; the buttons stay only
# when EXTRA brings them. A failure is not retried: the state the text describes has changed.
# No plain or ASCII copy on a 400 either: Telegram answers 400 to an edit that changes nothing (a
# double tap), and the copy would differ and replace the text with a plain one. After a 400
# NT_REJECT is 1, so a caller that cannot lose the text (the balance, nt_send_item) sends a new
# message.
nt_edit() {
    _etx=$(nt_resolve "$2")
    _eid="chat_id=$(nt_urlencode "$NT_CHAT")&parse_mode=HTML&text=$(nt_urlencode "$_etx")"
    nt_api editMessageText "$_eid&message_id=$1${3-}"
}

# nt_markup JSON: the reply_markup field for nt_send and nt_edit.
nt_markup() { printf '&reply_markup=%s' "$(nt_urlencode "$1")"; }

# nt_btn LABEL DATA: one inline button as JSON; the label comes from the dictionary, the data is the
# code's own (at most 64 bytes, Telegram's limit).
nt_btn() { printf '{"text":"%s","callback_data":"%s"}' "$(nt_json "$1")" "$2"; }

# nt_kb_markup: the reply_markup field with the keyboard of R37e in the chat's language.
nt_kb_markup() { nt_markup "$(nt_kb_json)"; }

# nt_fe_strip TEXT: TEXT without U+FE0F, in $NT_STRIP (a global, so the hot path forks nothing).
nt_fe_strip() {
    NT_STRIP=$1
    # an empty pattern would match forever
    [ -n "$NT_FE" ] || return 0
    while :; do
        case $NT_STRIP in
            *"$NT_FE"*) NT_STRIP=${NT_STRIP%%"$NT_FE"*}${NT_STRIP#*"$NT_FE"} ;;
            *) break ;;
        esac
    done
}

# nt_buttons_load: the table of label|command once per run, from the kb.* keys of every shipped
# dictionary and the old labels (R91e): a chat keeps showing the keyboard it got last, so a tap on
# a label of another language, or of an earlier image, must still run its command. Read with the
# variation selector U+FE0F removed from both sides, so a press is compared with one awk.
nt_buttons_load() {
    [ -z "$NT_BUTTONS_BARE" ] || return 0
    nt_fe_strip "$(awk -F'\t' '
        BEGIN {
            m["kb.status"] = "/status"; m["kb.wifi"] = "/wifi"; m["kb.devices"] = "/devices"
            m["kb.presence"] = "/presence"; m["kb.speed"] = "/speedtest"; m["kb.balance"] = "/balance"
            m["kb.sms"] = "/sms"; m["kb.tailscale"] = "/tailscale"; m["kb.settings"] = "/settings"
            m["kb.restart"] = "/reboot"; m["kb.help"] = "/help"
        }
        ($1 in m) { print $2 "|" m[$1] }' "$NT_LANG_DIR"/*.txt 2>/dev/null
        printf '%s\n' "$NT_BUTTONS_OLD")"
    NT_BUTTONS_BARE=$NT_STRIP
}

# nt_button_cmd TEXT (R37e): the command of the button whose label is TEXT, empty for any other
# text. The label must be the whole message, bar white space around it and U+FE0F. With privacy
# mode off the bot sees every message of the group, so long text is dropped before any work.
nt_button_cmd() {
    [ "${#1}" -le 64 ] || return 0
    nt_fe_strip "$1"
    _bt=${NT_STRIP#"${NT_STRIP%%[![:space:]]*}"}
    _bt=${_bt%"${_bt##*[![:space:]]}"}
    [ -n "$_bt" ] || return 0
    nt_buttons_load
    _bc=$(printf '%s\n' "$NT_BUTTONS_BARE" |
        BTN_TEXT=$_bt awk -F'|' '$1 == ENVIRON["BTN_TEXT"] { print $2; exit }')
    # R69c: no Tailscale, no such button
    [ "$_bc" != /tailscale ] || nt_ts_image || return 0
    printf '%s\n' "$_bc"
}

# nt_bot_name: the bot's own username in lower case, from getMe once per run (kept in RAM); empty
# while Telegram does not answer.
nt_bot_name() {
    if [ ! -s "$NT_RUN/botname" ]; then
        nt_api getMe '' || return 0
        nt_lower "$(printf '%s\n' "$NT_RESP" | jsonfilter -e '@.result.username' 2>/dev/null)" \
            >"$NT_RUN/botname"
    fi
    cat "$NT_RUN/botname"
}

# R37f, D359: a button reset or a flash without kept state starts with an empty $NT_DIR.
# Kept-settings upgrades carry durable files and omit the keyboard flag. A populated
# directory distinguishes that first greeting from a reset. Write the mark before anything
# else writes there, so an outage or restart before the greeting does not lose the note.
NT_KB_RESET=$NT_DIR/reset-note
# R37f: kept by every kept-state path, so a kept flash is told from a reset even when no other
# retained bot file existed yet.
NT_STARTED=$NT_DIR/started

# nt_reset_mark (R37f): at the first pass with fresh state, record that the separate reset note is
# due. If flash cannot be written, omit the note.
nt_reset_mark() {
    if [ "$NT_TG" = 1 ] && [ ! -e "$NT_KB_FLAG" ] && [ ! -e "$NT_KB_RESET" ] &&
        [ -z "$(ls -A "$NT_DIR" 2>/dev/null)" ]; then
        mkdir -p "$NT_DIR"
        : | lw_write_atomic "$NT_KB_RESET" || :
    fi
    [ -e "$NT_STARTED" ] && return 0
    mkdir -p "$NT_DIR"
    : | lw_write_atomic "$NT_STARTED" || :
}

# nt_reset_note_due: the state was fresh and the note has not gone out yet (R37f). The file holds
# "sent" from the moment the note was out until the greeting is done, so a Telegram outage or a
# restart between the two messages does not send the note twice; the RAM copy covers a flash that
# cannot be written.
nt_reset_note_due() {
    [ -e "$NT_KB_RESET" ] && [ ! -e "$NT_RUN/reset_sent" ] &&
        [ "$(head -n 1 "$NT_KB_RESET" 2>/dev/null)" != sent ]
}

# nt_kb_tick (R37e, R37f): after the first start of the image the chat gets the reset note when
# the state was fresh, as a message of its own, and then the greeting that carries the keyboard.
# The note is its own message because a keyboard press goes out as a reply to the message that
# carried the keyboard: with the note in it, every press would quote "Router was reset" (D84).
# Returns 1 when Telegram could not be reached, so the next pass tries again. The flag on flash is
# written after the greeting; a RAM copy keeps a full flash from turning one send into one per
# pass.
nt_kb_tick() {
    nt_kb_sig_get
    # R91e: a confirmation of the current keyboard that was not delivered yet wins over "this keyboard
    # was sent": the chat may be back on the language it last got a keyboard for (PL, then EN, while
    # Telegram was down), and still has not seen the confirmation it was promised
    _kn=
    [ "$(head -n 1 "$NT_RUN/lang_note" 2>/dev/null)" != "$NT_KB_SIG" ] || _kn=1
    if [ -z "$_kn" ] && { [ "$(head -n 1 "$NT_KB_FLAG" 2>/dev/null)" = "$NT_KB_SIG" ] ||
        [ "$(head -n 1 "$NT_RUN/keyboard" 2>/dev/null)" = "$NT_KB_SIG" ]; }; then
        # a note for another keyboard is stale: a later change of language wrote its own
        rm -f "$NT_RUN/lang_note"
        return 0
    fi
    if nt_reset_note_due; then
        _kr=0
        nt_send "$(nt_t reset.note)" || _kr=$?
        [ "$_kr" != 1 ] || return 1
        : >"$NT_RUN/reset_sent"
        [ "$_kr" = 0 ] ||
            lw_log "$NT_TAG" "Telegram rejected the reset note (HTTP 400), not sent again"
        echo sent | lw_write_atomic "$NT_KB_RESET" || :
    fi
    # a keyboard that a change of language asked for gets the short confirmation again, not the
    # greeting, when the first one could not be sent (lang_note holds the keyboard it was for);
    # nt_greet clears the note when the message is delivered
    if [ -n "$_kn" ]; then
        nt_greet "$(nt_t lang.changed)"
    else
        nt_greet
    fi
}

# nt_greet [TEXT]: the greeting with the keyboard, and the mark that this keyboard was sent (R37e,
# R37h); TEXT is the greeting unless the caller has a shorter message for the keyboard (the language
# change, R91e). Returns 1 when Telegram could not be reached, so the caller tries again. The mark on flash holds
# the fingerprint of the keyboard of this image and language, so a new keyboard or a new language
# sends the greeting again, once; a RAM copy keeps a full flash from turning one send into one per
# pass.
nt_greet() {
    nt_kb_sig_get
    _kr=0
    nt_send "${1:-$(nt_t kb.greeting)}" "$(nt_kb_markup)" || _kr=$?
    [ "$_kr" != 1 ] || return 1
    printf '%s\n' "$NT_KB_SIG" >"$NT_RUN/keyboard"
    rm -f "$NT_RUN/lang_note"
    [ "$_kr" = 0 ] ||
        lw_log "$NT_TAG" "Telegram rejected the keyboard message (HTTP 400), not sent again"
    mkdir -p "$NT_DIR"
    # the note goes only after the flag is on flash: with no flag the greeting comes again
    if printf '%s\n' "$NT_KB_SIG" | lw_write_atomic "$NT_KB_FLAG"; then rm -f "$NT_KB_RESET"; fi
}

# nt_answer CALLBACK_ID [EXTRA]: answers a button tap, which stops the spinner on the button; EXTRA
# can carry a pop-up (&show_alert=true&text=..., the text through nt_urlencode).
nt_answer() { nt_api answerCallbackQuery "callback_query_id=$(nt_urlencode "$1")${2-}"; }

# Link state: one syslog entry when sending stops working for NT_DOWN_GRACE s and one when it
# works again, nothing on ordinary passes (R34c).
nt_link_ok() {
    rm -f "$NT_RUN/fail_since"
    [ -f "$NT_RUN/down" ] || return 0
    rm -f "$NT_RUN/down"
    lw_log "$NT_TAG" "Telegram reachable again, $(nt_queued) SMS queued"
}

nt_link_fail() {
    _since=$(nt_get "$NT_RUN/fail_since")
    if [ -z "$_since" ]; then
        _since=$(nt_now)
        echo "$_since" >"$NT_RUN/fail_since"
    fi
    [ ! -f "$NT_RUN/down" ] || return 0
    [ $(($(nt_now) - _since)) -ge "$NT_DOWN_GRACE" ] || return 0
    : >"$NT_RUN/down"
    lw_log "$NT_TAG" "Telegram unreachable (error $NT_RC), $(nt_queued) SMS queued until it works"
}

# Queue: one file per message, $NT_DIR/queue/<6-digit sequence>-<SMS key>, sent in name order.
nt_queued() {
    find "$NT_DIR/queue" -type f ! -name '*.tmp.*' 2>/dev/null | wc -l
}

# nt_in_queue KEY: the message with KEY waits in the queue.
nt_in_queue() {
    for _f in "$NT_DIR"/queue/[0-9]*-"$1"; do
        [ -f "$_f" ] && return 0
    done
    return 1
}

# nt_q_sms FILE: the queue file holds a forwarded SMS. Its key is the 16 hex digits of the message
# hash, or mp and 14 of them for a long message; every other key has a letter that is no hex digit
# (out, edge, ts-, bal, unreadable, dropped), so the key tells them apart (R104r).
nt_q_sms() {
    _qk=${1##*/}
    _qk=${_qk#*-}
    _ql=16
    case $_qk in mp*) _qk=${_qk#mp} _ql=14 ;; esac
    case $_qk in *[!0-9a-f]*) return 1 ;; esac
    # the length too, so a later key of hex letters only (add, fade) is no SMS
    [ "${#_qk}" -eq "$_ql" ]
}

# nt_queue_cap: the queue keeps at most NT_QUEUE_MAX files, room for one more included (R104n). Anyone
# can text the router, so a flood must not push the system messages out: forwarded SMS go first, the
# oldest first, then the other messages, the oldest first, never the note of what was dropped (R104r).
# The note is one file, made by the first drop and counted up by the next ones; it takes a place of
# the queue. One syslog entry says how many went. A long outage of Telegram must not fill the overlay.
nt_queue_cap() {
    _qn=0
    _qo=
    for _f in "$NT_DIR"/queue/[0-9]*; do
        case $_f in *.tmp.*) continue ;; esac
        [ -f "$_f" ] || continue
        _qn=$((_qn + 1))
        _qb=${_f##*/}
        [ "${_qb#*-}" != "$NT_DROP_KEY" ] || _qo=$_f
    done
    [ "$_qn" -ge "$NT_QUEUE_MAX" ] || return 0
    _qd=$((_qn - NT_QUEUE_MAX + 1))
    [ -n "$_qo" ] || _qd=$((_qd + 1))
    _qi=0
    for _f in "$NT_DIR"/queue/[0-9]*; do
        [ "$_qi" -lt "$_qd" ] || break
        case $_f in *.tmp.*) continue ;; esac
        [ -f "$_f" ] || continue
        nt_q_sms "$_f" || continue
        rm -f "$_f" && _qi=$((_qi + 1))
    done
    for _f in "$NT_DIR"/queue/[0-9]*; do
        [ "$_qi" -lt "$_qd" ] || break
        case $_f in *.tmp.*) continue ;; esac
        [ -f "$_f" ] || continue
        [ "$_f" != "$_qo" ] || continue
        rm -f "$_f" && _qi=$((_qi + 1))
    done
    [ "$_qi" -ne 0 ] || return 0
    lw_log "$NT_TAG" "the queue is at its limit of $NT_QUEUE_MAX messages, dropped the oldest ($_qi)"
    nt_queue_note "$_qo" "$_qi"
}

# nt_queue_note FILE COUNT: the note "COUNT messages were dropped": a new queue file, or FILE counted
# up. The first line is the marker that nt_send_item turns into the text in the language of the day.
# A write that fails leaves the old count; the syslog entry has the right one.
nt_queue_note() {
    _qc=$2
    if [ -n "$1" ]; then
        _qm=$(head -n 1 "$1")
        _qm=${_qm#@@DROP:}
        _qm=${_qm%@@}
        case $_qm in '' | *[!0-9]*) _qm=0 ;; esac
        printf '@@DROP:%s@@\n' $((_qm + _qc)) | lw_write_atomic "$1" || :
    else
        nt_queue_put "$NT_DROP_KEY" "@@DROP:$_qc@@" || :
    fi
}

# nt_queue_put KEY TEXT: the file at the end of the queue, the next number after the highest.
nt_queue_put() {
    _last=0
    for _f in "$NT_DIR"/queue/[0-9]*; do
        case $_f in *.tmp.*) continue ;; esac
        [ -f "$_f" ] && _last=${_f##*/} && _last=${_last%%-*}
    done
    _last=${_last#"${_last%%[!0]*}"}
    printf '%s\n' "$2" | lw_write_atomic "$NT_DIR/queue/$(printf %06d $((${_last:-0} + 1)))-$1"
}

# nt_enqueue KEY TEXT
nt_enqueue() {
    mkdir -p "$NT_DIR/queue"
    nt_queue_cap
    nt_queue_put "$1" "$2"
}

# nt_send_item FILE: one queue file to the chat, with nt_send's return codes. A file that starts
# with the line @@TS:<event>@@ is a Tailscale message (nt_ts_send_item). A file that starts
# with the line @@E<id>@@ (nt_balance) is the answer to /balance and edits message <id>, the
# acknowledgement of the command, into the answer. Telegram refusing the edit (the message is
# gone, or the markup was wrong) sends the answer as a new message, which has the fallbacks of
# nt_call; a failure of the network keeps it queued like any other. Only the first line is read as
# a marker, and the first line of a file is always written by the code (R37g).
nt_send_item() {
    _qm=$(head -n 1 "$1")
    case $_qm in
        @@E*@@)
            _qi=${_qm#@@E}
            _qi=${_qi%@@}
            case $_qi in
                '' | *[!0-9]*) ;;
                *)
                    _qt=$(tail -n +2 "$1")
                    nt_edit "$_qi" "$_qt" && return 0
                    [ -n "$NT_REJECT" ] || return 1
                    nt_send "$_qt"
                    return
                    ;;
            esac
            ;;
        @@TS:*@@)
            # R72, R72a: a Tailscale message, whose link is taken from the service now
            nt_ts_send_item "$1"
            return
            ;;
        @@DROP:*@@)
            # R104r: the note of the messages the queue dropped
            _qm=${_qm#@@DROP:}
            nt_send "$(nt_plural "${_qm%@@}" queue.drop.one queue.drop.few queue.drop.many)"
            return
            ;;
    esac
    nt_send "$(cat "$1")"
}

# nt_flush: send the queue in order and stop at the first failure. One flusher at a time (the
# service and the wwan hotplug), so no message goes out twice; a busy lock means another
# flusher is at it. A message leaves the queue only after Telegram confirmed it (R34a) or rejected
# it twice (R34f); a network failure or a 5xx/429 stops the loop and keeps it for the next pass.
nt_flush() {
    mkdir -p "$NT_RUN"
    (
        flock -n 8 || exit 0
        for _f in "$NT_DIR"/queue/[0-9]*; do
            [ -f "$_f" ] || continue
            case $_f in *.tmp.*) continue ;; esac
            nt_send_item "$_f"
            case $? in
                0) rm -f "$_f" ;;
                2)
                    # rejected as text and as ASCII: it would block the queue forever (R34f); no
                    # SMS text and nothing of the request goes into the log (R34d)
                    rm -f "$_f"
                    lw_log "$NT_TAG" "Telegram rejected a message (HTTP 400) as HTML and as plain" \
                        "text, dropped it, $(nt_queued) SMS still queued"
                    ;;
                *) exit 1 ;;
            esac
        done
    ) 8>"$NT_RUN/queue.lock"
}

# nt_fields JSON: one modem message into NT_IDX, NT_FROM, NT_TS, NT_EPOCH (the UTC seconds of the
# time, only for the age check of R46b and D483, which validates it; empty from an older sms_tool),
# NT_TEXT and, for the part of a long SMS, NT_REF, NT_PART, NT_TOTAL (jsonfilter quotes the values for
# the shell).
nt_fields() {
    NT_IDX='' NT_FROM='' NT_TS='' NT_EPOCH='' NT_TEXT='' NT_REF='' NT_PART='' NT_TOTAL=''
    eval "$(printf '%s\n' "$1" | jsonfilter -e 'NT_IDX=@.index' -e 'NT_FROM=@.sender' \
        -e 'NT_TS=@.timestamp' -e 'NT_EPOCH=@.epoch' -e 'NT_TEXT=@.content' -e 'NT_REF=@.reference' \
        -e 'NT_PART=@.part' -e 'NT_TOTAL=@.total' 2>/dev/null)"
}

# nt_sender SENDER (R39a): 9 or more digits get a "+", the short codes of the preset their operator
# (R47); without a preset there are no labels (R47a). The result is HTML text (R37g).
nt_sender() {
    [ -n "$1" ] || { nt_t w.unknown; echo; return 0; }
    case " $NT_P_CODES " in
        *" $1 "*)
            nt_h "$NT_P_NAME $1"
            echo
            return 0
            ;;
    esac
    # printf, not echo: a sender "-n" or "-e" is text, not an option (R39f)
    case $1 in
        *[!0-9]*)
            nt_hd "$1"
            echo
            ;;
        *)
            if [ "${#1}" -ge 9 ]; then printf '%s\n' "+$1"; else printf '%s\n' "$1"; fi
            ;;
    esac
}

# R36/R47: a possible reply needs the preset sender and a matching first line.
nt_amount() {
    nt_preset_ok && [ "$1" = "$NT_P_FROM" ] || return 0
    printf '%s\n' "$2" | sed -n "1s#^[[:space:]]*$NT_P_RE.*#\\$NT_P_AREF#p" | tr , .
}

# nt_until TEXT: "5 Jan", the date until which the credit of a balance answer is valid, empty when
# the preset's pattern has no date or the answer's date is not one.
nt_until() {
    [ -n "$NT_P_DREF" ] || return 0
    printf '%s\n' "$1" |
        sed -n "1s#^[[:space:]]*$NT_P_RE.*#\\$NT_P_DREF \\$NT_P_MREF#p" |
        MONTHS=$(nt_t time.months) awk 'NR == 1 { split(ENVIRON["MONTHS"], m, " ")
            if ($2 >= 1 && $2 <= 12 && $1 >= 1 && $1 <= 31) printf "%d %s", $1, m[$2 + 0] }'
}

# nt_translate TEXT AMOUNT (R39b): "= Balance 0.31 EUR, valid until 5 Jan" for the answer to the
# balance query, in the currency of the preset; a pattern without a date gives no "until" part.
nt_translate() {
    printf '%s' "$(nt_t sms.trans "$(nt_h "$2")" "$(nt_h "$NT_P_CUR")")"
    [ -n "$NT_P_DREF" ] || return 0
    _until=$(nt_until "$1")
    printf '%s' "$(nt_t sms.trans.until "${_until:-$(nt_t w.unknown)}")"
}

# nt_body TEXT: the text of an SMS as the inside of a quote (R34, R37g): escaped, no time marker in
# it (R39f), and a word for a message with no text, because Telegram refuses an empty quote.
nt_body() {
    _nbt=$(nt_hd "$1")
    printf '%s' "${_nbt:-$(nt_t sms.notext)}"
}

# R34/R39a: ordinary SMS retain the sender, time and quote, even if they match the balance pattern.
nt_format() {
    printf '%s' "$(nt_t sms.fmt "$(nt_sender "$NT_FROM")" "$(nt_when "$(nt_wallstr "$NT_TS")")" \
        "$(nt_body "$NT_TEXT")")"
}

# nt_below AMOUNT THRESHOLD: AMOUNT < THRESHOLD, compared in cents.
nt_below() {
    awk -v a="$1" -v b="$2" 'BEGIN { exit !(int(a * 100 + 0.5) < int(b * 100 + 0.5)) }'
}

# nt_note_balance AMOUNT TS: the last known balance and the time it was read (the modem's time of
# the reply), on flash only when one of them changed (R34c, R39c).
nt_note_balance() {
    # shellcheck disable=SC3043  # BusyBox ash supports local.
    local checked
    checked=$(nt_wallstr "$2")
    bal_reading
    [ "$1|$checked|$NT_P_CUR" != "$BAL_AMOUNT|$BAL_DATE|$BAL_CUR" ] || return 0
    # R39c: a duplicate amount with an older SMS date does not refresh the displayed date.
    if [ "$1" = "$BAL_AMOUNT" ] && [ -n "$checked" ] && [ -n "$BAL_DATE" ] &&
        [ "$(printf '%s\n' "$checked" | tr -cd 0-9)" \
            -lt "$(printf '%s\n' "$BAL_DATE" | tr -cd 0-9)" ]; then
        return 0
    fi
    bal_write "$1" "$checked"
}

# nt_pick_balance AMOUNT TS: remembers the newest reply seen while the first run only records the
# store, so one write at the end gives /status a balance right after a flash.
nt_pick_balance() {
    _pw=$(nt_wallstr "$2" | tr -cd 0-9)
    [ "${_pw:-0}" -gt "$_pick_w" ] || return 0
    _pick_w=$_pw
    _pick_a=$1
    _pick_t=$2
}

# nt_low_text: the warning of a balance below the threshold: the line of the balance message and of
# the action line of /status (R36, R39d).
nt_low_text() {
    printf '%s' "$(nt_t bal.low "$(nt_h "$NT_LOW")" "$(nt_h "$NT_P_CUR")")"
}

# nt_balance_text AMOUNT BELOW (R36): the message for a balance answer in NT_FROM, NT_TS and
# NT_TEXT: the balance in bold with the date until which it is valid, the warning when BELOW is 1,
# and the operator's own text in a quote that starts with who sent it and when.
nt_balance_text() {
    printf '%s' "$(nt_t bal.msg "$(nt_h "$1")" "$(nt_h "$NT_P_CUR")")"
    _bu=$(nt_until "$NT_TEXT")
    [ -z "$_bu" ] || printf '%s' "$(nt_t bal.until "$_bu")"
    [ "$2" != 1 ] || printf '\n%s' "$(nt_low_text)"
    printf '\n%s' "$(nt_t bal.quote "$(nt_sender "$NT_FROM")" "$(nt_when "$(nt_wallstr "$NT_TS")")" \
        "$(nt_body "$NT_TEXT")")"
}

# nt_balance KEY AMOUNT: the balance rule (R36). A reply goes to the chat when it answers a
# /balance from the last NT_BALANCE_WINDOW s, or when it is the first one below the threshold;
# every reading updates the below/above memory on flash, written only when it changes. The answer
# to /balance takes the place of the acknowledgement of the command: the marker line @@E<id>@@ in
# the queue file makes nt_send_item edit that message. Without its id, or after the notice that no
# answer has come (a message of its own: an edit above it would make no sound and sit out of sight),
# the answer is a new message.
nt_balance() {
    _was=$(nt_get "$NT_DIR/balance" 0)
    _below=$_was
    if [ -n "$NT_LOW" ]; then
        _below=0
        nt_below "$2" "$NT_LOW" && _below=1
    fi
    _warn=0
    [ "$_below" = 1 ] && [ -n "$NT_LOW" ] && _warn=1
    if bal_request_read && [ "$BAL_REQUEST" = "$BAL_REPLY" ]; then
        _bid=$BAL_MSGID
        [ "$(nt_get "$BAL_RUN/late")" != "$BAL_REQUEST" ] || _bid=
        _btx=$(nt_balance_text "$2" "$_warn")
        [ -z "$_bid" ] || _btx="@@E$_bid@@
$_btx"
        nt_enqueue "bal$1" "$_btx" && rm -f "$BAL_RUN/request"
    elif [ "$_warn" = 1 ] && [ "$_was" != 1 ]; then
        nt_enqueue "bal$1" "$(nt_balance_text "$2" 1)"
    fi
    [ "$_below" = "$_was" ] || printf '%s\n' "$_below" | lw_write_atomic "$NT_DIR/balance"
}

# nt_absorb JSON: the store as sms_tool lists it. Messages not handled before go to the queue (or
# the balance rule) first and into the seen list second, so a cut-off run neither loses nor
# doubles one. The first run after a flash or reset only records what is there (no backlog).
# The parts of a long SMS (R34g) are collected first and handled as one message by nt_mp_flush; the
# parts of a message still waiting for a missing part stay out of the seen list on flash, which is
# why _keys (every message in the store, for the count) and _seen (what is handled) are two lists.
nt_absorb() {
    mkdir -p "$NT_DIR"
    _keys=$NT_RUN/keys
    _seen=$NT_RUN/keys.seen
    : >"$_keys"
    : >"$_seen"
    : >"$_keys.new"
    rm -rf "$NT_MP"
    _first=0
    [ -f "$NT_DIR/seen" ] || _first=1
    # what the first scan of this run finds counts as old for a REBOOT (R46b)
    SC_OLD=0
    [ -f "$NT_RUN/sc_scanned" ] || SC_OLD=1
    _pick_a='' _pick_t='' _pick_w=0
    printf '%s\n' "$1" | jsonfilter -e '@.msg[*]' >"$NT_RUN/msgs"
    while IFS= read -r _m; do
        nt_fields "$_m"
        _k=$(bal_key)
        echo "$_k" >>"$_keys"
        if [ "$_first" = 1 ]; then
            echo "$_k" >>"$_seen"
            if [ "$BAL_READ" = 0 ] && [ ! -f "$BAL_LAST" ] && [ ! -f "$BAL_RUN/pending" ]; then
                _amt=$(nt_amount "$NT_FROM" "$NT_TEXT")
                [ -z "$_amt" ] || nt_pick_balance "$_amt" "$NT_TS"
            fi
            nt_absorb_balance "$_k" "$_m"
            continue
        fi
        if grep -qx "$_k" "$NT_DIR/seen"; then
            echo "$_k" >>"$_seen"
            continue
        fi
        if nt_mp_part; then
            # never a command (R34g); handled with the rest of its message by nt_mp_flush
            nt_mp_add "$NT_MP" "$_k"
            continue
        fi
        echo "$_k" >>"$_keys.new"
        echo "$_k" >>"$_seen"
        # a command is only noted here and runs after the seen list is on flash (sc_run), so a
        # REBOOT can never run twice
        sc_collect
        # R133: an SMS to forward, noted for the forwarding of rs_tick
        rs_collect "$_k"
        if ! nt_absorb_balance "$_k" "$_m" && [ "$NT_TG" = 1 ]; then
            ! nt_in_queue "$_k" || continue
            nt_enqueue "$_k" "$(nt_format)"
        fi
    done <"$NT_RUN/msgs"
    nt_mp_flush
    [ -z "$_pick_a" ] || nt_note_balance "$_pick_a" "$_pick_t"
    wc -l <"$_keys" | tr -d ' ' >"$NT_RUN/count"
    _scan=1
    if [ "$_first" = 1 ] || [ -s "$_keys.new" ]; then
        # without the seen list on flash a command would run again after a restart, and the next
        # scan must still count as the first one (R46b)
        lw_write_atomic "$NT_DIR/seen" <"$_seen" || { rm -f "$NT_RUN/sc_todo" "$NT_RUN"/sc_txt.*; _scan=0; }
    fi
    [ "$_scan" = 0 ] || : >"$NT_RUN/sc_scanned"
    rm -rf "$_keys" "$_seen" "$_keys.new" "$NT_RUN/msgs" "$NT_MP"
}

# R36/R113d: LuCI and the bot qualify the same reply independently of Telegram delivery.
nt_absorb_balance() {
    # shellcheck disable=SC3043  # BusyBox ash supports local.
    local amount rc=0
    amount=$(nt_amount "$NT_FROM" "$NT_TEXT")
    [ -n "$amount" ] || return 1
    bal_accept "$1" "$amount" "$2" || rc=$?
    [ "$rc" != 1 ] || return 1
    if [ "$rc" = 2 ]; then
        # R104k: retry a reading whose write failed, without consuming the modem entry.
        sed -i "/^$1\$/d" "$_seen"
        BAL_FINAL=0
    elif [ "$NT_TG" = 1 ] && ! nt_in_queue "bal$1"; then
        nt_balance "$1" "$amount"
        # R134c, R36: the answer to an sms of an admin is an ordinary SMS for the chat, unless the
        # balance rule queued it as its own message (a /balance that joined this query, or a low balance)
        if [ "${BAL_CHANNEL:-}" = sms ] && ! nt_in_queue "bal$1"; then return 1; fi
    fi
    return 0
}

# R34j: the SMS store is cleared when the list could not be read for NT_HEAL_AFTER s of uptime, at
# most once per NT_HEAL_EVERY s (RAM only, so a restart starts the 30 minutes again); the dump goes to
# NT_ARCH (R34k), the deletion of all gets NT_HEAL_LIMIT s and of one message NT_HEAL_ONE s
NT_HEAL_AFTER=${LW_NOTIFY_HEAL_AFTER:-1800}
NT_HEAL_EVERY=${LW_NOTIFY_HEAL_EVERY:-21600}
NT_HEAL_LIMIT=${LW_NOTIFY_HEAL_LIMIT:-60}
NT_HEAL_ONE=${LW_NOTIFY_HEAL_ONE:-5}
NT_ARCH=/root/sms-archive

# nt_list_bad (R34h): a read of the SMS list failed, with exit code 0 and a list that is not readable
# even after the repair of the sender, or with another exit code (a crash, the timeout), but not with a
# busy lock. After NT_BAD_LIST reads in a row one syslog entry and one chat message say so; the flag in
# RAM holds them back until a read worked again, so a long outage is one report and the next occurrence
# is a new one. Nothing is forwarded or run while the list is unreadable. The uptime of the first
# failure is kept for the clearing of the store (nt_sms_heal).
nt_list_bad() {
    _nbad=$(($(nt_get "$NT_RUN/list_bad" 0) + 1))
    echo "$_nbad" >"$NT_RUN/list_bad"
    [ -e "$NT_RUN/list_since" ] || nt_now >"$NT_RUN/list_since"
    [ "$_nbad" -ge "$NT_BAD_LIST" ] && [ ! -e "$NT_RUN/list_warned" ] || return 0
    : >"$NT_RUN/list_warned"
    lw_log "$NT_TAG" "the SMS list of the modem cannot be read ($_nbad reads in a row), forwarding" \
        "and SMS control wait until it can be read; the router clears the SMS store itself after" \
        "$((NT_HEAL_AFTER / 60)) min"
    [ "$NT_TG" != 1 ] || nt_enqueue unreadable "$(nt_t sms.unreadable)"
}

# nt_sms_clean_try COUNT: start the SMS store cleaner in the background when ME nears its 50-slot
# limit, at most once per NT_CLEAN_EVERY s and never two runs at once (R26g, D484). The child
# inherits fd 9 so clean.lock stays held until the cleaner exits; the time limit keeps a hung
# cleaner from holding it, and so stopping the trigger, until the next boot.
nt_sms_clean_try() {
    case $1 in '' | *[!0-9]*) return 0 ;; esac
    [ "$1" -ge "$NT_CLEAN_AT" ] && [ -x "$NT_CLEAN_BIN" ] || return 0
    _nc_now=$(nt_now)
    case $_nc_now in '' | *[!0-9]*) return 0 ;; esac
    _nc_last=$(nt_get "$NT_RUN/clean_at")
    [ -z "$_nc_last" ] || [ $((_nc_now - _nc_last)) -ge "$NT_CLEAN_EVERY" ] || return 0
    (
        flock -n 9 || exit 0
        echo "$_nc_now" >"$NT_RUN/clean_at"
        lw_log "$NT_TAG" "SMS store holds $1 messages, starting cleaning"
        setsid timeout -k 3 "$NT_CLEAN_EVERY" "$NT_CLEAN_BIN" </dev/null >/dev/null 2>&1 &
    ) 9>"$NT_RUN/clean.lock"
}

# nt_heal_count: the number of messages in the ME store by AT+CPMS?, empty when it cannot be told. The
# caller holds the AT lock.
nt_heal_count() {
    _nho=$(timeout "$NT_AT_LIMIT" sms_tool -d "$LW_AT_PORT" at 'AT+CPMS?' </dev/null 2>/dev/null) || return 1
    printf '%s\n' "$_nho" | tr -d '\r' | sed -n 's/^+CPMS: *"ME",\([0-9]*\),.*/\1/p'
}

# nt_sms_heal (R34j, R34k, D486): the reads of the list have failed for NT_HEAL_AFTER s without a good
# one, so one message that cannot be read must not end SMS control for good: when the modem answers
# with a count above 0, the store is saved raw (no decoder in the way) and then deleted whole, which
# needs no decoder either. A dump that cannot be written does not stop the deletion: the channel matters
# more than the content. Not during a USSD walk, and at most once per NT_HEAL_EVERY s. Runs in the
# subshell of nt_balance_inbox_read, which holds the AT lock on fd 8.
nt_sms_heal() {
    [ "${NT_AT_HELD:-}" != 1 ] || return 0
    if [ "${NT_REMOTE:-0}" = 1 ] && rs_walking; then return 0; fi
    _nhnow=$(nt_now)
    _nhsince=$(nt_get "$NT_RUN/list_since")
    [ -n "$_nhsince" ] && [ $((_nhnow - _nhsince)) -ge "$NT_HEAL_AFTER" ] || return 0
    _nhlast=$(nt_get "$NT_RUN/heal_last")
    [ -z "$_nhlast" ] || [ $((_nhnow - _nhlast)) -ge "$NT_HEAL_EVERY" ] || return 0
    # a modem that does not answer is another matter than a message it cannot hand over
    _nhc=$(nt_heal_count) || return 0
    [ -n "$_nhc" ] && [ "$_nhc" -gt 0 ] || return 0
    _nhmin=$(((_nhnow - _nhsince) / 60))
    _nhfile=
    _nhidx=
    # R34k: the raw dump needs no decoder; a tool that fails or an archive that cannot be written
    # leaves _nhfile empty. Its MSG lines are the indices the modem uses (it may use 50 to 99, which
    # the delete verb "all" does not reach)
    _nhrr=0
    _nhraw=$(timeout "$NT_READ_LIMIT" sms_tool -d "$LW_AT_PORT" -s ME -r recv </dev/null 2>/dev/null) || _nhrr=$?
    if [ "$_nhrr" = 0 ] && [ -n "$_nhraw" ]; then
        _nhidx=$(printf '%s\n' "$_nhraw" | tr -d '\r' | sed -n 's/^MSG: \([0-9]\{1,3\}\)$/\1/p')
        _nhdump=$NT_ARCH/$(date +%Y%m%d-%H%M%S)-raw.txt
        if (umask 077 && mkdir -p "$NT_ARCH" && printf '%s\n' "$_nhraw" | lw_write_atomic "$_nhdump"); then
            _nhfile=$_nhdump
        fi
    fi
    sync
    # the read above selected the ME store (-s ME), which the deletion works on; the tool's delete verb
    # selects none (R38b: the notification code sends no AT setting). Every message goes by its own
    # index; without one, all of 0 to 49 and then 50 to 99 (the notification code may not ask the
    # modem for its used indices, R38b)
    _nhrc=0
    if [ -n "$_nhidx" ]; then
        _nhlist=$_nhidx
    else
        timeout "$NT_HEAL_LIMIT" sms_tool -d "$LW_AT_PORT" -s ME delete all </dev/null >/dev/null 2>&1 || _nhrc=$?
        _nhlist=$(awk 'BEGIN { for (i = 50; i < 100; i++) print i }')
    fi
    for _nhi in $_nhlist; do
        timeout "$NT_HEAL_ONE" sms_tool -d "$LW_AT_PORT" -s ME delete "$_nhi" </dev/null >/dev/null 2>&1 || _nhrc=$?
        # a modem that does not answer is not asked 50 times
        [ "$_nhrc" != 124 ] || break
    done
    _nhc=$(nt_heal_count) || _nhc=
    # a failed clearing counts for the hold of NT_HEAL_EVERY too, so the dump is not made every pass
    nt_now >"$NT_RUN/heal_last"
    if [ "$_nhrc" != 0 ] || [ "$_nhc" != 0 ]; then
        lw_log "$NT_TAG" "the SMS list could not be read for $_nhmin min and the SMS store could not be cleared" \
            "(exit $_nhrc, ${_nhc:-unknown} messages left)${_nhfile:+, saved to $_nhfile}"
        return 0
    fi
    if [ -n "$_nhfile" ]; then
        lw_log "$NT_TAG" "the SMS list could not be read for $_nhmin min, the SMS store was saved to" \
            "$_nhfile and cleared"
    else
        lw_log "$NT_TAG" "the SMS list could not be read for $_nhmin min, the SMS store could not be saved" \
            "and was cleared"
    fi
    [ "$NT_TG" != 1 ] || nt_enqueue smscleared "$(nt_t sms.cleared)"
    rm -f "$NT_RUN/list_bad" "$NT_RUN/list_warned" "$NT_RUN/list_since" "$NT_RUN/need_recv" "$NT_RUN/passes"
}

# nt_inbox: one inbox pass with at most one short AT command under the shared lock, never waiting
# for it (R34b): AT+CPMS? for the count, and the full list only in the pass after the count
# changed (or every NT_FULL_EVERY passes, for a deletion and an arrival in the same window).
nt_inbox() {
    # R135e: during a walk of remote SIM control the scan takes its turn at the lock between the steps
    # instead of skipping its pass, and reads and answers in one hold of it
    if [ "${NT_REMOTE:-0}" = 1 ] && rs_walking; then
        rs_walk_inbox
        return 0
    fi
    if [ ! -f "$NT_RUN/need_recv" ]; then
        if bal_window && [ "$BAL_AGE" -gt "$BAL_WINDOW" ]; then
            : >"$NT_RUN/need_recv"
            return 0
        fi
        # a long SMS waits for a missing part (R34g): once its time is up, the list is read although
        # the count did not change
        _due=$(nt_get "$NT_RUN/mp_due")
        if [ -n "$_due" ] && [ "$(nt_now)" -ge "$_due" ]; then
            : >"$NT_RUN/need_recv"
            return 0
        fi
        _n=$(($(nt_get "$NT_RUN/passes" 0) + 1))
        echo "$_n" >"$NT_RUN/passes"
        if [ "$_n" -lt "$NT_FULL_EVERY" ]; then
            _out=$(lw_at_nowait "$NT_AT_LIMIT" 'AT+CPMS?') || return 0
            _c=$(printf '%s\n' "$_out" | sed -n 's/^+CPMS: *"ME",\([0-9]*\),.*/\1/p')
            if [ -n "$_c" ] && [ "$_c" = "$(nt_get "$NT_RUN/count")" ]; then
                # R26g: only a store the last full read saw whole, so no unread command is deleted
                nt_sms_clean_try "$_c" || :
                return 0
            fi
        fi
        : >"$NT_RUN/need_recv"
        return 0
    fi
    if nt_balance_inbox_read; then
        sc_run
    fi
}

# R113b: keep the query generation stable through the modem read and its classification.
nt_balance_inbox_read() (
    bal_prepare || return 1
    exec 7>"$BAL_LOCK" || return 1
    flock -n 7 || return 1
    bal_read_started
    _rc=0 _busy=0 _fail=0
    # R135e: the scan of a walk holds the AT lock already (rs_walk_inbox), for this read and its replies
    if [ "${NT_AT_HELD:-}" != 1 ]; then
        # R34j: the lock is taken here, not by a `flock -n` around the tool, so a busy lock is told
        # from the exit code of the tool (flock and the tool both end with 1); the tool keeps the lock
        exec 8>"$LW_AT_LOCK" || return 1
        flock -n 8 || _busy=1
    fi
    if [ "$_busy" = 1 ]; then
        _rc=1
        _json=
    else
        _json=$(timeout "$NT_AT_LIMIT" sms_tool -d "$LW_AT_PORT" -s ME -j recv \
            </dev/null 2>/dev/null) || { _rc=$?; _fail=1; }
    fi
    # an answer that is not a list, though the exit code is 0, is not a busy modem (R34h)
    _bad=0
    if [ "$_rc" = 0 ] && [ -n "$_json" ]; then
        _json=$(lw_sms_list "$_json") || _bad=1
    elif [ "$_rc" = 0 ]; then
        _rc=1
    fi
    if [ "$_rc" != 0 ] || [ "$_bad" = 1 ]; then
        [ "$_bad" = 0 ] || _fail=1
        # R34h, R34j: a failed read of any kind is counted and may end in the clearing of the store
        [ "$_fail" = 0 ] || { nt_list_bad; nt_sms_heal; }
        # one quick retry (busy lock), then back to the count every NT_POLL s, so a failing or
        # hung modem does not get a list read every second (R34b); a timeout gets no retry
        _try=$(($(nt_get "$NT_RUN/need_recv" 0) + 1))
        [ "$_rc" != 124 ] || _try=2
        echo "$_try" >"$NT_RUN/need_recv"
        [ "$_try" -lt 2 ] || rm -f "$NT_RUN/need_recv"
        return 1
    fi
    # the AT lock of this read is not held through the handling of the list, as before R34j
    [ "${NT_AT_HELD:-}" = 1 ] || exec 8>&-
    rm -f "$NT_RUN/need_recv" "$NT_RUN/passes" "$NT_RUN/list_bad" "$NT_RUN/list_warned" "$NT_RUN/list_since"
    bal_read_completed
    nt_absorb "$_json"
    bal_read_done || :
)

# nt_store_json: the list of the modem's SMS as sms_tool prints it, repaired for jsonfilter (R34h), read
# under the AT lock within NT_READ_LIMIT; fails when it cannot be read. For forward last (R133g).
nt_store_json() {
    _nsj=$(timeout "$NT_READ_LIMIT" flock "$LW_AT_LOCK" sms_tool -d "$LW_AT_PORT" -s ME -j recv \
        </dev/null 2>/dev/null) || return 1
    lw_sms_list "$_nsj"
}

# nt_sms_send NUMBER TEXT [locked LIMIT]: the only SMS send (R27), for preset queries and the
# replies to the SMS admins (R46), under the shared lock. Returns 0 when sent, else sms_tool's exit code (1 for
# a failure it reports in its output with a zero exit); NT_SEND_OUT holds what it printed. The
# 2025.08.23 build prints "sms sent sucessfully: N" or "sms not sent, code: N" (strings of the
# binary); its exit code on failure was not measured, so the output counts as well. That build
# encodes a "+" as one more digit (the network still answers +CMGS, the SMS reaches nobody; seen
# 2026-11-08), and it marks every number of 6 or more digits as international by itself.
nt_sms_send() {
    NT_SEND_RC=0
    # shellcheck disable=SC3043  # BusyBox ash supports local.
    local number="${1#+}" text="$2" lock="${3:-}" limit="${4:-$NT_SEND_LIMIT}"
    set --
    [ "$lock" = locked ] || set -- flock "$LW_AT_LOCK"
    NT_SEND_OUT=$(timeout "$limit" "$@" sms_tool -d "$LW_AT_PORT" send "$number" "$text" \
        </dev/null 2>&1) || NT_SEND_RC=$?
    if [ "$NT_SEND_RC" = 0 ]; then
        case $NT_SEND_OUT in
            *[Nn][Oo][Tt]\ [Ss][Ee][Nn][Tt]* | *[Ee][Rr][Rr][Oo][Rr]*) NT_SEND_RC=1 ;;
        esac
    fi
    return "$NT_SEND_RC"
}

# R35: a weekly collision waits on the pending query without requesting a chat answer.
nt_weekly() {
    # shellcheck disable=SC3043  # BusyBox ash supports local.
    local result exit_code
    [ -n "$NT_LOW" ] || return 0
    nt_preset_tick
    # R135e: the weekly query waits for the end of a USSD walk (at most the hold of one, R136a)
    _nww=0
    while [ -e "$NT_RUN/ussd/walk" ] && [ "$_nww" -lt "${LW_USSD_HOLD_MAX:-420}" ]; do
        sleep 1
        _nww=$((_nww + 1))
    done
    result=$(bal_query chat)
    case ${result%%|*} in
        ok) lw_log "$NT_TAG" "weekly balance check: $NT_P_QTEXT sent to $NT_P_QTO" ;;
        rate_limited) ;;
        no_preset | sim_unknown)
            lw_log "$NT_TAG" "weekly balance check skipped: no operator preset for this SIM" ;;
        send_failed)
            exit_code=${result#*|}
            lw_log "$NT_TAG" \
                "weekly balance check: sending $NT_P_QTEXT to $NT_P_QTO failed (exit $exit_code)" ;;
        *) lw_log "$NT_TAG" "weekly balance check skipped: ${result%%|*}" ;;
    esac
}

# R37: a late reply stays eligible, but after the notice it gets its own message.
nt_balance_tick() {
    # shellcheck disable=SC3043  # BusyBox ash supports local.
    local age
    bal_request_read || return 0
    age=$(($(nt_now) - BAL_REQUEST_TIME))
    [ "$age" -ge "$NT_BALANCE_WAIT" ] && [ "$age" -le "$BAL_WINDOW" ] || return 0
    [ "$(nt_get "$BAL_RUN/late")" != "$BAL_REQUEST" ] || return 0
    nt_send "$(nt_t bal.noans "$(nt_h "$NT_P_NAME")" "$age")" &&
        printf '%s\n' "$BAL_REQUEST" | lw_write_atomic "$BAL_RUN/late"
}

# nt_recover_read: cycles, reboots, passive and class of the recovery script (read-only) into
# NT_RC_*; fails when there is no state file, which means no outage (R21c).
nt_recover_read() {
    NT_RC_CYCLES=0 NT_RC_REBOOTS=0 NT_RC_PASSIVE=0 NT_RC_CLASS=none
    [ -f "$NT_RECOVER_STATE" ] || return 1
    while IFS='=' read -r _rk _rv; do
        if [ "$_rk" = class ]; then
            case $_rv in sim | account | hang | unknown) NT_RC_CLASS=$_rv ;; esac
            continue
        fi
        case $_rv in '' | *[!0-9]*) continue ;; esac
        case $_rk in
            cycles) NT_RC_CYCLES=$_rv ;;
            reboots) NT_RC_REBOOTS=$_rv ;;
            passive) NT_RC_PASSIVE=$_rv ;;
        esac
    done <"$NT_RECOVER_STATE"
}

# R39c: words come from the current chat language, with external names escaped.
nt_boot_reason_text() {
    _bw=$(head -n 1 "$LW_LINK_BOOT" 2>/dev/null)
    case $_bw in
        selfrepair) nt_t why.self ;;
        guard) nt_t why.guard ;;
        "sms "*) nt_t why.sms "$(nt_hd "${_bw#sms }")" ;;
        "tg "*) nt_t why.tg "$(nt_hd "${_bw#tg }")" ;;
        *) nt_t why.power ;;
    esac
}

# R112: take one snapshot so a repair rename cannot mix an open start with a closed duration.
nt_rec_load() {
    # R104t: a completed outage is visible while repair retries its atomic flash write.
    NT_REC=$(cat "$LW_LINK_CLOSING" 2>/dev/null || cat "$LW_LINK_OUTAGE" 2>/dev/null)
}
nt_rec_get() { printf '%s\n' "$NT_REC" | sed -n "s/^$1=//p" | head -n 1; }

# nt_restarts_text N (R40): how the outage was fixed.
nt_restarts_text() {
    case $1 in
        0) nt_t fixed.0 ;;
        '' | *[!0-9]*) nt_t fixed.unk ;;
        *) nt_plural "$1" fixed.one fixed.few fixed.many ;;
    esac
}

# nt_outage_marks_write KEY ID: the sent-mark file with KEY set to ID and the other marks kept. R127: the
# mark of the backup Wi-Fi message (key backup) lives in this file too, next to edge and back.
nt_outage_marks_write() {
    {
        printf '%s=%s\n' "$1" "$2"
        for _other in edge back backup; do
            [ "$_other" != "$1" ] || continue
            _value=$(lw_link_get "$_other" "$NT_OUT_SENT")
            [ -z "$_value" ] || printf '%s=%s\n' "$_other" "$_value"
        done
    } | lw_write_atomic "$NT_OUT_SENT" || :
}

# R104t: serialize enqueue and marking against the hotplug flusher.
nt_outage_queue() (
    flock -n 8 || return 0
    [ "$(head -n 1 "$NT_RUN/$2" 2>/dev/null)" != "$3" ] || return 0
    [ "$(lw_link_get "$1" "$NT_OUT_SENT")" != "$4" ] || return 0
    nt_in_queue "$3" || nt_enqueue "$3" "$5" || return 0
    printf '%s\n' "$3" >"$NT_RUN/$2"
    nt_outage_marks_write "$1" "$4"
)

# nt_outage_seen: this start of the bot has looked at the record once (RAM, so each boot looks again).
nt_outage_seen() {
    mkdir -p "$NT_RUN"
    : >"$NT_RUN/out_init"
}

# nt_outage_marks_init: D402. The first look without a record or with an open one leaves an empty
# sent-mark file, so a record the repair closes before the bot's first pass of a later boot is
# announced; only a closed record found by a bot that never looked before is adopted.
nt_outage_marks_init() {
    [ ! -e "$NT_RUN/out_init" ] && [ ! -e "$NT_OUT_SENT" ] || return 0
    mkdir -p "$NT_DIR"
    : | lw_write_atomic "$NT_OUT_SENT" || :
}

# nt_outage_first_closed: D402. A bot that starts with no sent marks at all (an owner who came from an
# image without the bot, or the first start after setup) finds a closed record it never watched end;
# it counts it as announced, so no stale "Internet back" goes. An open record is announced when it
# closes, as usual, because the first look finds it open. Returns 0 when it dealt with the record.
nt_outage_first_closed() {
    [ ! -e "$NT_RUN/out_init" ] || return 1
    if [ -e "$NT_OUT_SENT" ]; then
        nt_outage_seen
        return 1
    fi
    (
        flock -n 8 || exit 1
        printf '%s\n' "out$_out_id" >"$NT_RUN/out_closed"
        printf 'back=%s\n' "$_out_id" | lw_write_atomic "$NT_OUT_SENT" || :
    ) 8>"$NT_RUN/queue.lock" || return 0
    nt_outage_seen
    return 0
}

nt_outage_back() {
    # R104t: a closed record stays for good; once announced, a pass reads one mark, not the text.
    [ "$(lw_link_get back "$NT_OUT_SENT")" != "$_out_id" ] || return 0
    _start_prefix='' _dur_prefix=''
    [ "$(nt_rec_get start_approx)" = 0 ] || _start_prefix='~'
    [ "$(nt_rec_get dur_approx)" = 0 ] || _dur_prefix='~'
    nt_outage_queue back out_closed "out$_out_id" "$_out_id" \
        "$(nt_t out.back "$_dur_prefix$(nt_span "$(nt_rec_get dur)")" \
        "$_start_prefix$(nt_when "$(nt_local "$_out_start")")" \
        "$(nt_restarts_text "$(nt_rec_get restarts)")")$(nt_back_carry_line)" 8>"$NT_RUN/queue.lock"
}

# nt_back_carry_line (R127b): the line of `Internet back` about the time backup Wi-Fi carried the internet in
# that failure, from the record; none when it carried nothing. `~` as R40b says.
nt_back_carry_line() {
    _bc=$(nt_rec_get backup_carry)
    lw_link_number "$_bc" && [ "$_bc" -gt 0 ] || return 0
    _bcp=''
    [ "$(nt_rec_get backup_approx)" = 0 ] || _bcp='~'
    printf '\n%s' "$(nt_t out.back.carry "$_bcp$(nt_span "$_bc")")"
}

# nt_backup_name (R127): the name of the backup network in use as HTML text for a message, from the
# repair's status (hex there, R128a); exit 1 when none is in use. The bytes are cleaned like any name that
# comes from outside (control characters, runs of spaces, 32 characters at most) and then escaped, so
# Telegram shows what the network is called and never parses it (R37g, R39f).
nt_backup_name() {
    _bnh=$(lw_link_backup_hex) || return 1
    nt_backup_name_of "$_bnh"
}

# nt_backup_name_of HEX (R129, R131h): the same for a name in hex that comes from a file of the repair or of
# a test; exit 1 when the value is no name.
nt_backup_name_of() {
    _bnh=$1
    case $_bnh in '' | *[!0-9a-f]*) return 1 ;; esac
    [ "${#_bnh}" -le 64 ] && [ $((${#_bnh} % 2)) -eq 0 ] || return 1
    _bnf=$(printf '%s' "$_bnh" | awk 'BEGIN { for (i = 0; i < 256; i++) v[sprintf("%02x", i)] = i }
        { for (i = 1; i < length($0); i += 2) printf "\\%03o", v[substr($0, i, 2)] }')
    # shellcheck disable=SC2059  # the octal escapes are the format
    _bnc=$(nt_nm_clean "$(printf "$_bnf")" 32)
    if [ -n "$_bnc" ]; then nt_hd "$_bnc"; else nt_t w.unknown; fi
}

# nt_backup_down (R127c): since when 4G is down, from the status of the backup network in use, as a time
# marker with `~` when the clock was not set then (R40b).
nt_backup_down() {
    _bd=$(lw_link_get down_since "$LW_LINK_STATUS")
    lw_link_number "$_bd" || {
        nt_t w.unknown
        return 0
    }
    _bdn=$(lw_link_get down_ntp "$LW_LINK_STATUS")
    [ "$_bdn" = 1 ] || printf '~'
    nt_when "$(nt_local "$(lw_link_display_start "$_bd" "$_bdn" "${NT_RC_CYCLES:-0}")")"
}

# nt_backup_tick OPEN_ID (R127): once per failure, when the router uses a backup network, the chat gets
# the message. OPEN_ID is the id of the open outage record, empty when there is none (a click's join
# before the second cycle). The sent mark (key backup of outage-sent, on flash) holds the id of the failure
# announced, so a move to another network and a rejoin after a ladder restart, which keep the failure's
# id, send nothing. Without a record the failure is named by the time 4G was found down (`dn<time>`);
# when the record opens while that network goes on, the mark moves to the record's id without a message
# (R131b). No loop of its own: this runs in the pass the bot makes anyway (R130).
nt_backup_tick() {
    nt_manual_tick
    # R131h: manual use has its own message; the one of R127 waits for the first network the router joins
    # by itself, which sends it once for the failure
    ! lw_link_backup_is_manual || return 0
    if ! lw_link_backup_hex >/dev/null; then
        # a click's message of this boot (RAM) covers its failure until no failure is counted any more
        case $(head -n 1 "$NT_RUN/backup_sent" 2>/dev/null) in backupdn*) ;; *) return 0 ;; esac
        nt_recover_read && [ "$NT_RC_CYCLES" -gt 0 ] || rm -f "$NT_RUN/backup_sent"
        return 0
    fi
    _bk_dn=$(lw_link_get down_since "$LW_LINK_STATUS")
    lw_link_number "$_bk_dn" || return 0
    _bk_dn=dn$_bk_dn
    _bk_id=${1:-$_bk_dn}
    _bk_mark=$(lw_link_get backup "$NT_OUT_SENT")
    [ "$_bk_mark" != "$_bk_id" ] || return 0
    # a move in the run that opens the record gives the status another 4G-down time; this boot's
    # message of the click still names the same failure
    if [ -n "$1" ] && case $_bk_mark in dn*) true ;; *) false ;; esac &&
        { [ "$_bk_mark" = "$_bk_dn" ] ||
            [ "$(head -n 1 "$NT_RUN/backup_sent" 2>/dev/null)" = "backup$_bk_mark" ]; }; then
        (
            flock -n 8 || exit 0
            nt_outage_marks_write backup "$1"
        ) 8>"$NT_RUN/queue.lock"
        return 0
    fi
    nt_recover_read || :
    nt_outage_queue backup backup_sent "backup$_bk_id" "$_bk_id" \
        "$(nt_backup_message)" 8>"$NT_RUN/queue.lock"
}

# nt_manual_queue KEY TEXT MARKFILE MARK: R131h. Queues the message under the lock of the hotplug flusher and
# marks it; nothing is queued twice and a message that did not fit the queue is tried again.
nt_manual_queue() (
    mkdir -p "$NT_RUN"
    flock -n 8 || return 0
    nt_in_queue "$1" || nt_enqueue "$1" "$2" || return 0
    printf '%s\n' "$4" >"$3"
) 8>"$NT_RUN/queue.lock"

# nt_manual_tick (R131h): one message per start of manual use, and one when the network in manual use stopped
# working while 4G worked. Both marks live in RAM: manual use does not survive a restart. The first is named by
# the network and the time it began, the second by the uptime at which the repair wrote it.
nt_manual_tick() {
    if lw_link_backup_is_manual; then
        _mt=$(lw_link_backup_hex):$(lw_link_get backup_since "$LW_LINK_STATUS")
        if [ "$(head -n 1 "$NT_RUN/manual_sent" 2>/dev/null)" != "$_mt" ]; then
            nt_manual_queue "manual$(lw_link_get backup_since "$LW_LINK_STATUS")" \
                "$(nt_t manual.msg "$(nt_backup_name)")" "$NT_RUN/manual_sent" "$_mt"
        fi
    fi
    [ -f "$LW_LINK_STOPPED" ] || return 0
    _ms=$(lw_link_get up "$LW_LINK_STOPPED")
    lw_link_number "$_ms" || return 0
    [ "$(head -n 1 "$NT_RUN/stopped_sent" 2>/dev/null)" != "$_ms" ] || return 0
    _mn=$(nt_backup_name_of "$(lw_link_get ssid "$LW_LINK_STOPPED")") || return 0
    nt_manual_queue "manualstop$_ms" "$(nt_t manual.stopped "$_mn")" "$NT_RUN/stopped_sent" "$_ms"
}

# R40c: an open record survives EDGE entries in several different boots.
nt_2g_on() { [ ! -e "$NT_NO2G" ]; }

# R110b: the marker identifies the mode immediately. Only an EDGE sample can identify its radio.
nt_edge_radio() {
    [ "$(lw_link_get network "$LW_LINK_STATUS")" = EDGE ] || { echo unknown; return; }
    case $(lw_link_get radio "$LW_LINK_STATUS") in
        lte) echo lte ;;
        3g) echo 3g ;;
        2g) echo 2g ;;
        *) echo unknown ;;
    esac
}

nt_edge_message() {
    case $(nt_edge_radio) in
        lte) nt_t edge.msg.lte "$(nt_t edge.what.lte)" "$1" ;;
        3g) nt_t edge.msg.3g "$(nt_t edge.what.3g)" "$1" ;;
        *) nt_t edge.msg "$(nt_t edge.what)" "$1" ;;
    esac
}

nt_edge_tick() {
    [ -e "$NT_EDGE" ] && nt_2g_on || return 0
    # R127a: no 2G message while a backup network is in use; after the router leaves it, R40c applies
    ! lw_link_backup_hex >/dev/null || return 0
    [ "$(lw_link_get edge "$NT_OUT_SENT")" != "$_out_id" ] || return 0
    # R40c: the LTE-only sample predates the switch. Wait for the first EDGE sample
    # so a provisional 2G alert does not consume the only alert for this outage, and for an online
    # one, because the radio variants say the internet works.
    [ "$(lw_link_get network "$LW_LINK_STATUS")" != LTE ] || return 0
    [ "$(lw_link_get result "$LW_LINK_STATUS")" != offline ] || return 0
    nt_recover_read || :
    nt_outage_queue edge edge_sent "edge$_out_id" "$_out_id" \
        "$(nt_edge_message "$(nt_outage_since "$_out_start")")" \
        8>"$NT_RUN/queue.lock"
}

nt_outage_since() {
    _since_ntp=$(nt_rec_get ntp)
    [ "$_since_ntp" = 1 ] || printf '~'
    nt_when "$(nt_local "$(lw_link_display_start "$1" "$_since_ntp" "$NT_RC_CYCLES")")"
}

# nt_alert_line ON KEY: one line of the list: a tick when the message is on, the mark OFF otherwise.
nt_alert_line() { printf '%s %s\n' "$1" "$(nt_t "alerts.l.$2")"; }

# nt_alerts_text: the automatic messages and whether each is on (R37, R37d): a line per message with
# a tick or a cross; the two presence messages are listed only while presence is on, and with a
# square, since they start off (R85); the note says where the switches are.
nt_alerts_text() {
    _ai=✅
    [ -n "$NT_LOW" ] && nt_preset_ok || _ai=❌
    _a2=✅
    nt_2g_on || _a2=❌
    printf '%s\n' "$(nt_t alerts.head)"
    nt_alert_line ✅ sms
    nt_alert_line "$_ai" low
    nt_alert_line ✅ back
    nt_alert_line "$_a2" 2g
    if nt_presence_on; then
        _aa=⬜
        _ae=⬜
        ! nt_pa_on arrived || _aa=✅
        ! nt_pa_on empty || _ae=✅
        nt_alert_line "$_aa" arr
        nt_alert_line "$_ae" emp
        printf '\n%s' "$(nt_t alerts.note)"
    else
        printf '\n%s' "$(nt_t alerts.note.2g)"
    fi
}

# nt_alerts_markup: the button under the list, which turns the 2G message the other way (R37d).
# The data names the state it asks for, so a tap on an old button cannot flip the switch back.
nt_alerts_markup() {
    if nt_2g_on; then
        nt_markup "{\"inline_keyboard\":[[$(nt_btn "$(nt_t alerts.b.off)" al:2g:off)]]}"
    else
        nt_markup "{\"inline_keyboard\":[[$(nt_btn "$(nt_t alerts.b.on)" al:2g:on)]]}"
    fi
}

# nt_2g_set on|off: the switch of the 2G message; the file is written only when the state changes
# (R37c).
nt_2g_set() {
    if [ "$1" = off ]; then
        if nt_2g_on; then
            mkdir -p "$NT_DIR"
            : >"$NT_NO2G"
        fi
    else
        ! [ -e "$NT_NO2G" ] || rm -f "$NT_NO2G"
    fi
}

# nt_alerts ARG1 ARG2 (R37c): "2g off" and "2g on" switch the 2G message and say so; anything else
# shows the list. Every answer carries the button (R37d).
nt_alerts() {
    _ahead=
    if [ "$1" = 2g ]; then
        case $2 in
            off | on)
                nt_2g_set "$2"
                _ahead="$(nt_t "alerts.2g.now.$2")
"
                ;;
        esac
    fi
    nt_send "$_ahead$(nt_alerts_text)" "$(nt_alerts_markup)"
}

# nt_alerts_tap STATE (R37d): the button under the list; the same message shows the new state.
nt_alerts_tap() {
    nt_2g_set "$1"
    nt_answer "$NT_CB"
    nt_edit "$NT_CBMSG" "$(nt_alerts_text)" "$(nt_alerts_markup)" || :
}

nt_outage_tick() {
    nt_rec_load || {
        nt_outage_marks_init
        nt_outage_seen
        nt_backup_tick ''
        return 0
    }
    _out_start=$(nt_rec_get start)
    lw_link_number "$_out_start" || return 0
    _out_id=$(nt_rec_get id)
    _out_id=${_out_id:-$_out_start}
    case $_out_id in *[!a-zA-Z0-9-]*) return 0 ;; esac
    case $(nt_rec_get state) in
        open)
            nt_outage_marks_init
            nt_outage_seen
            nt_edge_tick
            nt_backup_tick "$_out_id"
            ;;
        closed)
            nt_outage_first_closed || nt_outage_back
            nt_backup_tick ''
            ;;
    esac
}

# Tailscale, the bot's side (SPEC R37, R65 to R69d, R72 to R72d, D140 to D160). The service of the
# image, $NT_TS_BIN, keeps the state and decides when a one-time message is due (`due`, `mark`, `link`,
# `status`); the bot queues what it reports, writes the texts and takes the link at the moment of
# sending (R72a). The file is in the image only with TS_ENABLED='1' (R63), so its presence is what
# makes an image a tailscale image for the bot, the SMS control and the help (R37, R46, R69c). What
# the service prints is data: read with sed, never evaluated, and put into a message through nt_hd.
# No link is ever written to a file or to the log: the queue holds the name of the event only
# (R65f). Text is HTML (R37g): a ">" of the admin page's menus is written &gt;.

nt_ts_image() { [ -x "$NT_TS_BIN" ]; }

# nt_ts_val KEY: one value of the state text in NT_TS_RAW, empty when it is not there.
nt_ts_val() { printf '%s\n' "$NT_TS_RAW" | sed -n "s/^$1=//p" | head -n 1; }

# nt_ts_load: the state of the service into NT_TS_RAW; empty when the service does not answer.
nt_ts_load() {
    NT_TS_RAW=$(timeout 10 "$NT_TS_BIN" status 2>/dev/null) || NT_TS_RAW=
}

# nt_ts_link: ask the service for a link now (R65a, R72a). NT_TS_LINK is one https URL or empty;
# NT_TS_RC is 0 with a link, 2 for an added router (NT_TS_RAW then holds its state) and 3 for no
# link: the state is in NT_TS_RAW, which is empty when it is not known. A silent service, a crash and
# a link that is no URL end as 3, with the state read from `status`.
nt_ts_link() {
    NT_TS_LINK=
    NT_TS_RC=0
    NT_TS_RAW=$(timeout "$NT_TS_LIMIT" "$NT_TS_BIN" link 2>/dev/null) || NT_TS_RC=$?
    if [ "$NT_TS_RC" = 0 ]; then
        NT_TS_LINK=$(printf '%s\n' "$NT_TS_RAW" | head -n 1)
        NT_TS_RAW=
        case $NT_TS_LINK in https://*) ;; *) NT_TS_LINK= ;; esac
        case $NT_TS_LINK in *[!A-Za-z0-9._~:/?#@%=\&+,-]*) NT_TS_LINK= ;; esac
        [ -n "$NT_TS_LINK" ] && return 0
        NT_TS_RC=3
    fi
    case $NT_TS_RC in
        2 | 3) ;;
        *)
            nt_ts_load
            NT_TS_RC=3
            [ "$(nt_ts_val state)" != added ] || NT_TS_RC=2
            ;;
    esac
    return 1
}

nt_ts_host() { uci -q get system.@system[0].hostname; }

# nt_ts_name: the router's name in Tailscale (the short MagicDNS name of the state), the profile's
# HOSTNAME until the state has one.
nt_ts_name() {
    _tsm=$(nt_ts_val name)
    [ -n "$_tsm" ] || _tsm=$(nt_ts_host)
    printf '%s' "$_tsm"
}

# nt_ts_old_name (R65c): Tailscale gave the router another name than HOSTNAME, letter case aside:
# an older entry of the same name still holds it.
nt_ts_old_name() {
    _tsm=$(nt_ts_val name)
    _tsh=$(nt_ts_host)
    [ -n "$_tsm" ] && [ -n "$_tsh" ] && [ "$(nt_lower "$_tsm")" != "$(nt_lower "$_tsh")" ]
}

nt_ts_lan() { [ "$(uci -q get lonewrt.tailscale.advertise_lan)" = 1 ]; }

# nt_ts_prefix: the LAN prefix the router offers, from the state or else from uci.
nt_ts_prefix() {
    _tsm=$(nt_ts_val prefix)
    [ -n "$_tsm" ] || _tsm=$(uci -q get lonewrt.tailscale.lan_prefix)
    printf '%s' "$_tsm"
}

# nt_ts_date_en EPOCH: "21 May" in the router's zone; empty for anything but a number of seconds. The
# date is absolute, so it needs no synced clock (the warning itself waits for one, R68). English
# whatever the chat's language, for the SMS replies (R91d).
nt_ts_date_en() {
    case $1 in '' | *[!0-9]*) return 0 ;; esac
    nt_local "$1" | awk '{ split("Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec", m, " ")
        if (split($1, d, "-") == 3 && d[2] >= 1 && d[2] <= 12) printf "%d %s", d[3], m[d[2] + 0] }'
}

# nt_ts_date EPOCH: the same with the months of the chat's language.
nt_ts_date() {
    case $1 in '' | *[!0-9]*) return 0 ;; esac
    nt_local "$1" | MONTHS=$(nt_t time.months) awk '{ split(ENVIRON["MONTHS"], m, " ")
        if (split($1, d, "-") == 3 && d[2] >= 1 && d[2] <= 12) printf "%d %s", d[3], m[d[2] + 0] }'
}

# nt_ts_expiry (R69b): the date the sign-in ends, "never" when key expiry is off for the router.
nt_ts_expiry() {
    if [ "$(nt_ts_val expiry_off)" = 1 ]; then
        nt_t ts.never
        return 0
    fi
    _tsd=$(nt_ts_date "$(nt_ts_val expiry)")
    printf '%s' "${_tsd:-$(nt_t w.unknown)}"
}

# nt_ts_link_text KIND (R65, R65d, R66a, R68a, D148): the message that carries a link, with NT_TS_LINK
# in it, or without one and with the way to get it (R72a). Only the link message has the line for a
# new link, because its button gives it (R65a).
nt_ts_link_text() {
    case $1 in
        link) printf '%s\n%s\n' "$(nt_t ts.link.head)" "$(nt_t ts.link.body)" ;;
        refused) printf '%s\n%s\n' "$(nt_t ts.refused.head)" "$(nt_t ts.refused.body)" ;;
        *) printf '%s\n%s\n' "$(nt_t ts.expired.head)" "$(nt_t ts.expired.body)" ;;
    esac
    if [ -n "$NT_TS_LINK" ]; then
        nt_h "$NT_TS_LINK"
        echo
    else
        printf '%s\n' "$(nt_t ts.send)"
    fi
    printf '%s\n' "$(nt_t ts.warn)"
    [ "$1" != link ] || [ -z "$NT_TS_LINK" ] || printf '%s\n' "$(nt_t ts.retry)"
}

# nt_ts_post KIND: the message KIND (link, refused, expired) with nt_send's return codes. The link
# message has the button for a new link, with or without a link in it.
nt_ts_post() {
    _tsx=$NT_TS_NOPREV
    [ "$1" != link ] || _tsx="$_tsx$(nt_markup "$(nt_ts_btn)")"
    nt_send "$(nt_ts_link_text "$1")" "$_tsx"
}

# nt_ts_added_text (R65b, R65c, D143): added, with the account, how to connect and the step of key
# expiry, which a router with the expiry off does not need; the line about an old entry only for another
# name and the one about the route only while it waits. "there" points at the admin page of the step.
nt_ts_added_text() {
    _tsn=$(nt_hd "$(nt_ts_name)")
    _tsa=$(nt_ts_val account)
    printf '%s\n' "$(nt_t ts.added "$_tsn")"
    [ -z "$_tsa" ] || printf '%s\n' "$(nt_t ts.account "$(nt_hd "$_tsa")")"
    printf '%s\n' "$(nt_t ts.use "$_tsn")"
    _tsw=$(nt_t ts.where.admin)
    if [ "$(nt_ts_val expiry_off)" != 1 ]; then
        _tsd=$(nt_ts_date "$(nt_ts_val expiry)")
        _tss=$(nt_t ts.step "$_tsn")
        [ -z "$_tsd" ] || _tss="$_tss $(nt_t ts.step.date "$_tsd")"
        printf '%s\n' "$_tss"
        _tsw=$(nt_t ts.where.there)
    fi
    if nt_ts_old_name; then
        printf '%s\n' "$(nt_t ts.oldname "$(nt_hd "$(nt_ts_host)")" "$_tsw")"
    fi
    if nt_ts_lan && [ "$(nt_ts_val route)" != approved ]; then
        printf '%s\n' "$(nt_t ts.route.ask "$(nt_hd "$(nt_ts_prefix)")" "$_tsw")"
    fi
}

# nt_ts_expiry_text (R68, D143): the warning, with the date on its own in the first line.
nt_ts_expiry_text() {
    _tsd=$(nt_ts_date "$(nt_ts_val expiry)")
    printf '%s\n' "$(nt_t ts.expiry.head "${_tsd:-$(nt_t ts.soon)}")"
    printf '%s' "$(nt_t ts.expiry.body "$(nt_hd "$(nt_ts_name)")")"
}

# nt_ts_state_text (R69b): the router is added; the address and the account only when the state has
# them, the route only with TS_ADVERTISE_LAN.
nt_ts_state_text() {
    printf '%s\n' "$(nt_t ts.state.head "$(nt_hd "$(nt_ts_name)")")"
    _tsm=$(nt_ts_val ip)
    [ -z "$_tsm" ] || printf '%s\n' "$(nt_t ts.state.addr "$(nt_hd "$_tsm")")"
    _tsm=$(nt_ts_val account)
    [ -z "$_tsm" ] || printf '%s\n' "$(nt_t ts.account "$(nt_hd "$_tsm")")"
    printf '%s' "$(nt_t ts.state.ends "$(nt_ts_expiry)")"
    if nt_ts_lan; then
        _tsm=$(nt_t ts.route.wait)
        [ "$(nt_ts_val route)" != approved ] || _tsm=$(nt_t ts.route.ok)
        printf '\n%s' "$(nt_t ts.state.route "$(nt_hd "$(nt_ts_prefix)")" "$_tsm")"
    fi
}

# nt_ts_down_text STATE (R69d): not running for "not_running" and for an unknown state, starting for
# everything else the service reports while it has no link to give.
nt_ts_down_text() {
    case $1 in
        not_running | '') nt_t ts.down.off ;;
        *) nt_t ts.down.start ;;
    esac
}

# nt_ts_cmd (R37, R65a, R69b, R69d, D158): /tailscale and the button of the link message. A router that
# is not added gets a link made now, an added one its state and never a link, which the service
# guarantees with its code 2. A command answer is not queued (R72).
nt_ts_cmd() {
    if ! nt_ts_image; then
        nt_send "$(nt_t ts.none)"
        return 0
    fi
    nt_ts_link || :
    case $NT_TS_RC in
        0) nt_ts_post link ;;
        2) nt_send "$(nt_ts_state_text)" ;;
        *) nt_send "$(nt_ts_down_text "$(nt_ts_val state)")" ;;
    esac
}

# nt_ts_tap: the button "New link" of the link message; the spinner stops first, the link may take
# 25 s.
nt_ts_tap() {
    nt_answer "$NT_CB"
    nt_ts_cmd
}

# nt_ts_status_line (R69, R39c): the one line of /status, with the name and no address.
nt_ts_status_line() {
    nt_ts_image || return 0
    nt_ts_load
    case $(nt_ts_val state) in
        added) printf '\n%s' "$(nt_t ts.st.on "$(nt_hd "$(nt_ts_name)")")" ;;
        not_added) printf '\n%s' "$(nt_t ts.st.not)" ;;
        ended) printf '\n%s' "$(nt_t ts.st.ended)" ;;
        starting) printf '\n%s' "$(nt_t ts.st.starting)" ;;
        *) printf '\n%s' "$(nt_t ts.st.off)" ;;
    esac
}

# nt_ts_queue EVENT (R72, R72a): the event of `due` as a queue file. The three with a link are the
# marker alone, written when they are sent; the others carry their text as the state gave it when the
# event came. Fails for an unknown event and when the flash cannot be written, so it stays due.
nt_ts_queue() {
    _tsb=
    case $1 in
        link | refused | expired) ;;
        added)
            nt_ts_load
            _tsb=$(nt_ts_added_text)
            ;;
        route)
            nt_ts_load
            _tsb=$(nt_t ts.route.now "$(nt_hd "$(nt_ts_prefix)")")
            ;;
        expiry_warning)
            nt_ts_load
            _tsb=$(nt_ts_expiry_text)
            ;;
        *) return 1 ;;
    esac
    if [ -n "$_tsb" ]; then
        nt_enqueue "ts-$1" "@@TS:$1@@
$_tsb"
    else
        nt_enqueue "ts-$1" "@@TS:$1@@"
    fi
}

# nt_ts_send_item FILE: a queue file of a Tailscale message, with nt_send's return codes. The three
# with a link ask the service now; one that gives none sends the message without (R72a).
nt_ts_send_item() {
    _tsk=$(head -n 1 "$1")
    _tsk=${_tsk#@@TS:}
    _tsk=${_tsk%@@}
    case $_tsk in
        link | refused | expired)
            # R72a: the link is taken only while Telegram answers, so it is as fresh as it can be
            # and a dead network does not cost the service's wait (25 s) at every pass
            nt_api getMe '' || return 1
            nt_ts_link || :
            nt_ts_post "$_tsk"
            ;;
        *) nt_send "$(tail -n +2 "$1")" "$NT_TS_NOPREV" ;;
    esac
}

# nt_ts_tick (R72, R72b): once per pass the events the service says are due go to the queue and are
# marked at once, so a restart sends each of them once (D151). The service decides what is due; no
# internet is needed here, the queue waits for it. Only with the chat: without it nothing is taken
# off the list, and the link comes by SMS or over SSH (R65e, R69a). A message that is queued but whose
# mark failed (a full overlay) is remembered in RAM, $NT_RUN/ts_queued/<event>, so it is not queued
# again; the mark is tried again after NT_TS_MARK_BACKOFF s (R104u).
nt_ts_tick() {
    nt_ts_image || return 0
    # R72e: nothing is taken off the list before the greeting of the first start is out, so the link
    # does not come before the reset note and the greeting
    [ -e "$NT_KB_FLAG" ] || [ -e "$NT_RUN/keyboard" ] || return 0
    timeout 10 "$NT_TS_BIN" due >"$NT_RUN/ts.due" 2>/dev/null || { rm -f "$NT_RUN/ts.due"; return 0; }
    while IFS= read -r _tse; do
        _tsq=$NT_RUN/ts_queued/$_tse
        if [ -e "$_tsq" ]; then
            [ $(($(nt_now) - $(nt_get "$_tsq" 0))) -ge "$NT_TS_MARK_BACKOFF" ] || continue
        else
            nt_ts_queue "$_tse" || continue
            mkdir -p "$NT_RUN/ts_queued"
            : >"$_tsq"
        fi
        if timeout 10 "$NT_TS_BIN" mark "$_tse" >/dev/null 2>&1; then
            rm -f "$_tsq"
        else
            nt_now >"$_tsq"
        fi
    done <"$NT_RUN/ts.due"
    # an event that is no longer due is done: a later round of it must be queued again
    for _tsq in "$NT_RUN"/ts_queued/*; do
        [ ! -e "$_tsq" ] || grep -qx "${_tsq##*/}" "$NT_RUN/ts.due" || rm -f "$_tsq"
    done
    rm -f "$NT_RUN/ts.due"
}

# R148f: a deliberate stop is not a dated cellular outage.
nt_backup_message() {
    if lw_data_off; then nt_t backup.off "$(nt_backup_name)"
    else nt_t backup.msg "$(nt_backup_name)" "$(nt_backup_down)"; fi
}

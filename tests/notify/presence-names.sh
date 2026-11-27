# R37g, R39f, R50, R83d, R85, R86, R86d, R90a (SPEC): a device name is text from outside: a guest sets the DHCP
# hostname, a chat member names a device. Every place of the bot that shows one must keep it from being
# read as markup or as a time marker. The messages go out with parse_mode HTML, so a name that reached
# a message raw would be a tag (or a 400 that turns the whole message into plain text). The names here
# are made up; the real lw-presence runs on a made-up history (tests/notify/presence.inc).
#   - the month and Hours captions and the stays block carry no name: they stay valid HTML anyway
#   - the day view (caption, as a photo and as text), also with a name twice (the "(...xx:xx)" form)
#   - both alerts (the arrival names the active home device)
#   - the list of home devices: names are plain button text, JSON-escaped, callback data is "hd:" and
#     twelve hex digits, nothing of the name
#   - /devices with a cable device, the name picker (buttons, prompt, confirmation)
#   - "@@T" in a name never becomes a time (nt_defuse)
# The check of the HTML is written here, apart from the fake Bot API's: only b, i, code, pre and
# blockquote, balanced, and no "<", ">" or "&" outside a tag or an entity.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/presence.inc
. /fw/tests/notify/presence.inc

# the four names of the task, as the chat gets them (an entity for & < >, a quote stays a quote)
N_B='<b>x</b>'
E_B='&lt;b&gt;x&lt;/b&gt;'
N_A='a&b'
E_A='a&amp;b'
N_I='<img src=x onerror=1>'
E_I='&lt;img src=x onerror=1&gt;'
N_Q="\"q\" 'q'"
E_Q=$N_Q
# a DHCP name has no space (dnsmasq's lease file is split on spaces), so the names with a space
# are the ones a chat member gives, kept in the names file
NAMES=/etc/lw-notify/devnames

# html_ok TEXT: TEXT is HTML as Telegram takes it, with the tags this bot uses and no others
html_ok() {
    printf '%s' "$1" | awk '
        { buf = buf (NR > 1 ? "\n" : "") $0 }
        END {
            if (buf == "") exit 1
            n = 0; i = 1; len = length(buf)
            while (i <= len) {
                c = substr(buf, i, 1)
                if (c == "<") {
                    j = index(substr(buf, i), ">")
                    if (j == 0) exit 1
                    tag = substr(buf, i + 1, j - 2)
                    i += j
                    closing = (substr(tag, 1, 1) == "/")
                    if (closing) tag = substr(tag, 2)
                    if (tag !~ /^(b|i|code|pre|blockquote)$/) exit 1
                    if (closing) { if (n == 0 || st[n] != tag) exit 1; n-- } else st[++n] = tag
                    continue
                }
                if (c == ">") exit 1
                if (c == "&") {
                    rest = substr(buf, i, 6)
                    if (rest ~ /^&(amp|lt|gt);/) { i += (substr(rest, 2, 1) == "a" ? 5 : 4); continue }
                    if (rest ~ /^&quot;/) { i += 6; continue }
                    exit 1
                }
                i++
            }
            exit (n != 0)
        }'
}

# the checker checks itself: it refuses the raw names and takes the escaped ones
html_ok "a $N_I b" && lw_fail "html_ok takes a raw <img>"
html_ok "a $N_A b" && lw_fail "html_ok takes a raw &"
html_ok "<b>a $N_B" && lw_fail "html_ok takes an unclosed tag"
html_ok "<b>a $E_B $E_A $E_I $E_Q</b>" || lw_fail "html_ok refuses the escaped names"

# has TEXT PART LABEL: PART is in TEXT
has() {
    case $1 in *"$2"*) ;; *) lw_fail "$3: no '$2' in: $1" ;; esac
}
# safe N LABEL: message N (a text or a photo's caption) went out as HTML, valid, with no raw name
safe() {
    _st=$(sent_text "$1")
    lw_expect_eq "$(mode_of "$1")" HTML "$2: parse mode"
    html_ok "$_st" || lw_fail "$2: not valid HTML: $_st"
    for _nr in '<img' '<script' '<b>x'; do
        case $_st in *"$_nr"*) lw_fail "$2: raw '$_nr' in: $_st" ;; esac
    done
}
# none of the HTML messages so far was refused by the fake Bot API (a refused one goes out as plain
# text, with no parse mode, and is counted)
nothing_refused() {
    lw_expect_eq "$(rejected_n)" 0 "$1: messages Telegram would refuse"
    expect_all_html
}

# lease_add MAC NAME: a lease with the name as it is (printf, so a backslash stays one)
lease_add() {
    printf '1794000000 %s 192.168.1.9 %s 01:%s\n' "$1" "$2" "$1" >>"$T/leases"
}
# owner_add MAC NAME: a name given from the chat (TAB separated, as nt_nm_set writes it)
owner_add() {
    mkdir -p /etc/lw-notify
    printf '%s\t%s\n' "$1" "$2" >>"$NAMES"
}

# the history: the TV (a home device) all the time, two guest phones with a stay in November, and on 25
# Nov (day 30, the clock is 14:00 that day) four more devices come: the day view has five rows
plan() {
    pr_load <<EOF
up 0 00:00 30 14:00
on $TV 0 00:00 30 14:00
on $GA 28 20:00 29 10:00
on $GB 25 20:00 26 10:00
on $GA 30 08:00 30 12:00
on $GB 30 09:00 30 12:00
on $GC 30 10:00 30 13:00
on $GL 30 10:00 30 13:00
EOF
    lw-presence class "$TV" home
}
# fixture: the TV is a&b, the two phones are <b>x</b> (the same name twice), the third device is named
# <img src=x onerror=1> and the laptop "q" 'q' from the chat
fixture() {
    pb_setup
    : >"$T/leases"
    lease_add "$(pb_colon $TV)" "$N_A"
    lease_add "$(pb_colon $GA)" "$N_B"
    lease_add "$(pb_colon $GB)" "$N_B"
    : >"$NAMES"
    owner_add "$(pb_colon $GC)" "$N_I"
    owner_add "$(pb_colon $GL)" "$N_Q"
    plan
    pb_ready
}

# --- the month and Hours: no name in them, valid HTML all the same, the stays are bold ranges
fixture
pb_ask /presence
safe "$PB_M" "the month"
has "$(sent_text "$PB_M")" '<b>23–24 Nov</b>' "the stays"
case $(sent_text "$PB_M") in *'&'*) lw_fail "an entity in the month caption, which names nothing: $(sent_text "$PB_M")" ;; esac
tg_tap "$TG_CHAT" "$PB_M" pr:h
pass
safe "$(sent)" "Hours"
nothing_refused "the month and Hours"

# --- the day view as a photo: every name escaped in the caption; the same name twice keeps its form
pb_ask /presence\ 25.11
lw_expect_eq "$(cat "$G/sent/$PB_M.photoname")" presence.jpg "the day is a photo"
safe "$PB_M" "the day"
D1=$(sent_text "$PB_M")
has "$D1" "$E_A" "the day: a&b"
has "$D1" "$E_I" "the day: <img>"
has "$D1" "$E_Q" "the day: quotes"
has "$D1" "$E_B (…" "the day: a name that comes twice"
lw_expect_eq "$(printf '%s\n' "$D1" | grep -o "$E_B (…" | wc -l | tr -d ' ')" 2 "the day: both phones"
has "$D1" 'Whole flat' "the day: the flat row"
nothing_refused "the day as a photo"

# --- the day view as text (a picture that cannot be made is sent as its caption)
qr_off
pb_ask /presence\ 25.11
lw_expect_eq "$(sent_text "$PB_M")" "$D1" "the day as text is the caption"
safe "$PB_M" "the day as text"
nothing_refused "the day as text"

# --- a name that looks like a time marker is not a time (the day view; the file is as an older
# version or an editor could leave it, the chat itself defuses a name before it stores it)
qr_on
fixture
: >"$NAMES"
owner_add "$(pb_colon $GC)" '@@TL:2026-11-25 14:00@@'
owner_add "$(pb_colon $GL)" '@@@TL:2026-11-25 09:00@@'
pb_ready
pb_ask /presence\ 25.11
D2=$(sent_text "$PB_M")
has "$D2" '@ @TL:2026-11-25 14:00@@' "the day: the marker is kept as text"
has "$D2" '@@ @TL:2026-11-25 09:00@@' "the day: three at signs"
case $D2 in *'today 14:00'* | *'today 09:00'*) lw_fail "a name became a time: $D2" ;; esac
safe "$PB_M" "the day with markers"

# --- both alerts: the arrival names the active home device, the departure names nobody
sw() {
    uci set lw_state.settings.alert_arrived="$1"
    uci set lw_state.settings.alert_empty="$2"
    uci commit lw_state
}
# alert_case DHCP|owner NAME ESCAPED: the TV has that name; the arrival and the departure are sent
alert_case() {
    pb_setup
    sw 1 1
    : >"$T/leases"
    : >"$NAMES"
    case $1 in
        DHCP) lease_add "$(pb_colon $TV)" "$2" ;;
        owner) owner_add "$(pb_colon $TV)" "$2" ;;
    esac
    # the TV is a home device before the history is fed: the events are made while it is fed
    lw-presence class "$TV" home
    pr_load <<EOF
up 0 00:00 0 02:00
on $TV 0 00:00 0 02:00
up 4 08:00 4 18:00
on $TV:a 4 08:00 4 18:00
on $GA:a 4 10:00 4 14:00
on $GL 4 10:00 4 14:00
EOF
    pb_clock '2026-10-30 18:00'
    pb_ready
    _an=$(sent)
    pass
    lw_expect_eq "$(sent)" $((_an + 2)) "alerts ($1 $2): both sent"
    lw_expect_eq "$(sent_text $((_an + 1)))" "🏠 <b>Someone arrived</b>
2 new devices since 10:00, $3 active." "the arrival ($1 $2)"
    lw_expect_eq "$(sent_text $((_an + 2)))" '🏠 <b>Flat empty again</b>
The last device left at 13:55.' "the departure ($1 $2)"
    safe $((_an + 1)) "the arrival ($1 $2)"
    safe $((_an + 2)) "the departure ($1 $2)"
    nothing_refused "alerts ($1 $2)"
}
alert_case DHCP "$N_B" "$E_B"
alert_case DHCP "$N_A" "$E_A"
alert_case owner "$N_I" "$E_I"
alert_case owner "$N_Q" "$E_Q"
alert_case owner '@@TL:2026-10-30 10:00@@' '@ @TL:2026-10-30 10:00@@'

# --- the list of home devices: names are plain button text (Telegram does not read it as HTML),
# JSON-escaped; the data of a button is "hd:" and twelve hex digits, nothing of the name
GD=a2eeee000005
GE=a2ffff000006
N_BS='a\b\'
N_QQ='""""""""""""""""""""""""""""""""""""""""'
pb_setup
: >"$T/leases"
lease_add "$(pb_colon $TV)" "$N_A"
lease_add "$(pb_colon $GA)" "$N_B"
lease_add "$(pb_colon $GB)" "$N_B"
lease_add "$(pb_colon $GD)" "$N_BS"
lease_add "$(pb_colon $GE)" "$N_QQ"
: >"$NAMES"
owner_add "$(pb_colon $GC)" "$N_I"
owner_add "$(pb_colon $GL)" "$N_Q"
pr_load <<EOF
up 0 00:00 30 14:00
on $TV 0 00:00 30 14:00
on $GA 30 08:00 30 12:00
on $GB 30 09:00 30 12:00
on $GC 30 10:00 30 13:00
on $GL 30 10:00 30 13:00
on $GD 30 10:00 30 13:00
on $GE 30 10:00 30 13:00
EOF
lw-presence class "$TV" home
pb_ready
tg_push "$TG_CHAT" /settings
pass
SET=$(sent)
tg_tap "$TG_CHAT" "$SET" hd:new
pass
L=$(sent)
safe "$L" "the list"
LAB=$(markup_of "$L" | jsonfilter -e '@.inline_keyboard[*][*].text')
lw_expect_eq "$(printf '%s\n' "$LAB" | wc -l | tr -d ' ')" 8 "the buttons parse as JSON: seven devices and Cancel"
for _lb in "$N_A · Home" "$N_B · Auto (guest)" "$N_I · Auto (guest)" "$N_Q · Auto (guest)" \
    "$N_BS · Auto (guest)" 'Cancel'; do
    printf '%s\n' "$LAB" | grep -qxF -- "$_lb" || lw_fail "no button '$_lb' in: $LAB"
done
# the name is cut to 28 characters, the quotes of the cut name are escaped: 28 of them, then the setting
printf '%s\n' "$LAB" | grep -qxF -- "$(printf '"%.0s' $(seq 1 28)) · Auto (guest)" ||
    lw_fail "the 28-character cut of the quotes name: $LAB"
RAW=$(markup_of "$L")
has "$RAW" '{"text":"\"q\" '"'q'"' · Auto (guest)","callback_data":"hd:' "the quotes are escaped in the JSON"
has "$RAW" '"text":"a\\b\\ · Auto (guest)"' "the backslashes are escaped in the JSON"
has "$RAW" '"text":"<b>x</b> · Auto (guest)"' "a tag is only text in a button"
data_of() { markup_of "$1" | jsonfilter -e '@.inline_keyboard[*][*].callback_data'; }
for _cd in $(data_of "$L"); do
    [ "${#_cd}" -le 64 ] || lw_fail "callback data over 64 bytes: $_cd"
    case $_cd in hd:no | hd:[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;; *) lw_fail "callback data with a name in it: $_cd" ;; esac
done
# a tap moves a setting and edits the list: the edit keeps the escapes, the text of the edit is the head
e=$(edits)
tg_tap "$TG_CHAT" "$L" "hd:$(pb_colon $GC | tr -d ':')"
pass
lw_expect_eq "$(edits)" $((e + 1)) "the list is edited after a tap"
lw_expect_eq "$(edit_mode "$(edits)")" HTML "the edit's parse mode"
html_ok "$(edit_text "$(edits)")" || lw_fail "the edit is not valid HTML"
lw_expect_eq "$(edit_markup "$(edits)" | jsonfilter -e '@.inline_keyboard[*][*].text' | wc -l | tr -d ' ')" 8 \
    "the edited buttons parse as JSON"
case $(edit_markup "$(edits)") in
    *'"text":"\"q\" '"'q'"' · Auto (guest)"'*) ;;
    *) lw_fail "the edit lost the escapes: $(edit_markup "$(edits)")" ;;
esac
nothing_refused "the home list"

# --- /devices with a cable device, and the name picker
rm -rf "$G" /tmp/lw-notify /etc/lw-notify /tmp/lw-presence /etc/lw-presence
notify_setup 7.50
passes 2
data_since '2026-10-20 08:00'
GBYTE=1000000000
CA=aa:bb:cc:00:00:01
CB=aa:bb:cc:00:00:02
CC=aa:bb:cc:00:00:03
CD=aa:bb:cc:00:00:04
wifi_client hostapd.phy0-ap0 2437 $CA $CB
arp_set $CC $CD
: >"$T/leases"
lease_add $CA "$N_B"
lease_add $CB "$N_A"
lease_add $CC cable-pc
lease_add $CD cable-two
: >"$NAMES"
owner_add $CC "$N_I"
owner_add $CD "$N_Q"
nlbw_set "$CA $((5 * GBYTE)) 400000000" "$CB $((4 * GBYTE)) 100000000" "$CC $((3 * GBYTE)) 100000000" \
    "$CD $((2 * GBYTE)) 100000000"
tg_push "$TG_CHAT" /devices
pass
DV=$(sent)
safe "$DV" "/devices"
T1=$(sent_text "$DV")
has "$T1" "• $E_B · 5.4 GB" "/devices: a Wi-Fi device named <b>x</b>"
has "$T1" "• $E_A · 4.1 GB" "/devices: a&b"
has "$T1" "• $E_I · 3.1 GB" "/devices: a cable device named <img>"
has "$T1" "• $E_Q · 2.1 GB" "/devices: a cable device named with quotes"
has "$T1" '<b>Connected now (4)</b>' "/devices: all four are connected"
# the chat's own name has a space and a tag: shown escaped, stored as it came
tg_tap "$TG_CHAT" "$DV" dn:new
pass
P=$(sent)
safe "$P" "the picker"
PL=$(markup_of "$P" | jsonfilter -e '@.inline_keyboard[*][*].text')
for _lb in "$N_B" "$N_A" "$N_I" "$N_Q" Cancel; do
    printf '%s\n' "$PL" | grep -qxF -- "$_lb" || lw_fail "no picker button '$_lb' in: $PL"
done
for _cd in $(markup_of "$P" | jsonfilter -e '@.inline_keyboard[*][*].callback_data'); do
    [ "${#_cd}" -le 64 ] || lw_fail "picker callback data over 64 bytes: $_cd"
    case $_cd in dn:no | dn:[0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f][0-9a-f]) ;; *) lw_fail "picker callback data with a name in it: $_cd" ;; esac
done
tg_tap "$TG_CHAT" "$P" "dn:$(printf '%s' "$CC" | tr -d ':')"
pass
PR=$(sent)
safe "$PR" "the prompt"
has "$(sent_text "$PR")" "<b>$E_I</b>" "the prompt names the device escaped"
tg_reply "$TG_CHAT" '<b>y</b> & z' "$PR"
pass
CF=$(sent)
safe "$CF" "the confirmation"
lw_expect_eq "$(sent_text "$CF")" "✅ <b>$E_I</b> is now called <b>&lt;b&gt;y&lt;/b&gt; &amp; z</b>." "the confirmation"
tg_push "$TG_CHAT" /devices
pass
safe "$(sent)" "/devices after the new name"
has "$(sent_text "$(sent)")" '• &lt;b&gt;y&lt;/b&gt; &amp; z · ' "/devices shows the new name escaped"
nothing_refused "/devices"
lw_expect_eq "$(cat "$T/syslog")" "" "syslog after the names"

# --- a name in the names file that looks like a time marker (not one the chat could store: it defuses
# a name first) is text in /devices as well
: >"$NAMES"
owner_add $CC '@@TL:2026-11-07 11:20@@'
tg_push "$TG_CHAT" /devices
pass
D3=$(sent_text "$(sent)")
case $D3 in *'today 11:20'*) lw_fail "/devices: a name became a time: $D3" ;; esac
has "$D3" '@ @TL:2026-11-07 11:20@@' "/devices: the marker stays text"

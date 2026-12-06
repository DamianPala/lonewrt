# R117, R50, R50a, D397 (SPEC): the bot and the LuCI page share one store of owner's names. A name saved
# by the page's program (`lw-presence-action name`) is what /devices and the name picker show, escaped as
# any name (R37g); a name given in the chat is what the page's data hold at its next read; the one written
# last wins, whichever side it came from; clearing the name on the page gives the DHCP name back in the
# chat. All MACs and names are made up.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/presence.inc
. /fw/tests/notify/presence.inc

NAMES=/etc/lw-notify/devnames
ACT=/usr/libexec/lw-presence-action
TAB=$(printf '\t')
GB_=1073741824

pb_setup
data_since '2026-11-01 08:00'
pb_fixture
A=$(pb_colon "$GA")
AU=$(echo "$A" | tr a-f A-F)
# the phone is on Wi-Fi now, with its DHCP name iPhone-13 and some traffic, so /devices lists it
wifi_client hostapd.phy0-ap0 2437 "$A"
arp_set
lease_set "$(pb_colon "$TV") 192.168.1.20 TV-living-room" "$A 192.168.1.21 iPhone-13"
nlbw_set "$A $((2 * GB_)) 100000000"
lw-presence _cache

act() { "$ACT" "$@"; }
owner() { act summary | jsonfilter -e "@.devices[@.mac='$AU'].owner"; }
name_in_summary() { act summary | jsonfilter -e "@.devices[@.mac='$AU'].name"; }
devices() {
    tg_push "$TG_CHAT" /devices
    pass
    D=$(sent)
}
picker() {
    tg_tap "$TG_CHAT" "$D" dn:new
    pass
    P=$(sent)
}
# name_in_chat TEXT: the whole flow of R50 for the phone
name_in_chat() {
    devices
    picker
    _pk=$(markup_of "$P" | jsonfilter -e '@.inline_keyboard[*][*].callback_data' | grep -nx "dn:$GA" | cut -d: -f1)
    [ -n "$_pk" ] || lw_fail "no button for the phone in the list"
    tg_tap "$TG_CHAT" "$P" "$(button_data "$P" "$_pk")"
    pass
    PR=$(sent)
    tg_reply "$TG_CHAT" "$1" "$PR"
    pass
}

devices
case $(last_text) in *"• iPhone-13 · 2.2 GB"*) ;; *) lw_fail "/devices before: $(last_text)" ;; esac

# --- the page names the device: /devices shows it
out=$(act name "$A" "Kitchen TV")
lw_expect_eq "$out" '{"ok":true,"name":"Kitchen TV"}' "the page saves a name"
devices
case $(last_text) in *"• Kitchen TV · 2.2 GB"*) ;; *) lw_fail "/devices lacks the name of the page: $(last_text)" ;; esac
case $(last_text) in *iPhone-13*) lw_fail "/devices still shows the DHCP name" ;; esac
picker
case $(sent_text "$P") in *"Which device do you want to name?"*) ;; *) lw_fail "the picker: $(sent_text "$P")" ;; esac
case $(markup_of "$P") in *"Kitchen TV"*) ;; *) lw_fail "the picker lacks the name of the page: $(markup_of "$P")" ;; esac

# --- a name from outside is text in the chat (R37g, R89a)
act name "$A" '<b>x</b> & "q"' >/dev/null
devices
case $(last_text) in
    *"• &lt;b&gt;x&lt;/b&gt; &amp; \"q\" · 2.2 GB"*) ;;
    *) lw_fail "/devices does not escape the page's name: $(last_text)" ;;
esac
lw_expect_eq "$(mode_of "$D")" HTML "parse_mode"
lw_expect_eq "$(rejected_n)" 0 "messages Telegram would refuse"

# --- the bot names it: the page's data have the chat's name at the next read
name_in_chat "Bot's name"
lw_expect_eq "$(cat "$NAMES")" "$A${TAB}Bot's name" "one line, the chat's name"
lw_expect_eq "$(owner)" "Bot's name" "the page's data after the chat's name"
lw_expect_eq "$(name_in_summary)" "Bot's name" "and the name the page shows for the device"

# --- the page writes after the bot: last wins, in the chat too (the scenario of R117)
out=$(act name "$A" "TV")
lw_expect_eq "$out" '{"ok":true,"name":"TV"}' "the page saves after the bot"
lw_expect_eq "$(cat "$NAMES")" "$A${TAB}TV" "one line, the page's name"
devices
case $(last_text) in *"• TV · 2.2 GB"*) ;; *) lw_fail "/devices after the page's name: $(last_text)" ;; esac
lw_expect_eq "$(owner)" TV "the page's data"
# the bot after the page
name_in_chat "Hall TV"
lw_expect_eq "$(cat "$NAMES")" "$A${TAB}Hall TV" "the bot writes last"
lw_expect_eq "$(owner)" "Hall TV" "the page's data follow"

# --- the page clears it: the DHCP name is back in the chat, no older owner's name anywhere
out=$(act name "$A")
lw_expect_eq "$out" '{"ok":true,"name":""}' "the page clears the name"
devices
case $(last_text) in *"• iPhone-13 · 2.2 GB"*) ;; *) lw_fail "/devices after the clear: $(last_text)" ;; esac
lw_expect_eq "$(owner)" "" "the page's data: no owner's name"
lw_expect_eq "$(name_in_summary)" "iPhone-13" "the DHCP name"
echo ok

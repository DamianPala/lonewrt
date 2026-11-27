# R86e (SPEC): the CSV button sends two documents, presence-stays.csv and presence-hours.csv, as
# sendDocument uploads (field document, Content-Type text/csv); the caption names the first date of a
# file that was cut to its size; a failed upload gives the error text; a document is not queued or
# repeated; in Polish the texts are Polish. The fake Bot API parses the multipart body from the bytes.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/presence.inc
. /fw/tests/notify/presence.inc

# doc_ok N NAME: message N is a document called NAME of the type text/csv
doc_ok() {
    lw_expect_eq "$(cat "$G/sent/$1.docname")" "$2" "file name of message $1"
    lw_expect_eq "$(cat "$G/sent/$1.doctype")" text/csv "document type of message $1"
    lw_expect_eq "$(cat "$G/sent/$1.chat")" "$TG_CHAT" "chat of message $1"
}

pb_setup
pb_fixture
pb_ask /presence
M=$PB_M
n=$(sent)
tg_tap "$TG_CHAT" "$M" pr:csv
pass
lw_expect_eq "$(sent)" $((n + 2)) "two documents"
doc_ok $((n + 1)) presence-stays.csv
doc_ok $((n + 2)) presence-hours.csv
lw-presence query csv stays "$T/ref-stays.csv" >/dev/null
lw-presence query csv hours "$T/ref-hours.csv" >/dev/null
cmp "$G/sent/$((n + 1)).document" "$T/ref-stays.csv" || lw_fail "the stays file is not the recorder's"
cmp "$G/sent/$((n + 2)).document" "$T/ref-hours.csv" || lw_fail "the hours file is not the recorder's"
# all 8 stays are in the file (the caption of the month shows 5), with the columns of R86e
lw_expect_eq "$(head -n 1 "$G/sent/$((n + 1)).document")" "start,end,nights,devices" "stays header"
lw_expect_eq "$(grep -c . "$G/sent/$((n + 1)).document")" 9 "8 stays and a header"
lw_expect_eq "$(head -n 1 "$G/sent/$((n + 2)).document")" "date,hour,level,guest_devices,home_devices_active" "hours header"
# no names or MAC addresses in either
if grep -Eqi 'iphone|galaxy|tv-living|[0-9a-f]{2}:[0-9a-f]{2}:[0-9a-f]{2}|a2aaaa' "$G/sent/$((n + 1)).document" "$G/sent/$((n + 2)).document"; then
    lw_fail "a name or a MAC address is in a CSV file"
fi
lw_expect_eq "$(sent_text $((n + 1)))" "" "the first document has no caption"
lw_expect_eq "$(sent_text $((n + 2)))" "🏠 All stays and every hour, as CSV." "the caption of the second"
lw_expect_eq "$(mode_of $((n + 2)))" HTML "caption mode"
# the answer is a tap's: answered, nothing else; no file stays in RAM
lw_expect_eq "$(find /tmp/lw-notify -name 'upload.*' -o -name 'pres.*')" "" "files left in RAM"
lw_expect_eq "$(grep -c . "$T/syslog")" 0 "syslog after the CSV"

# a file cut to its size limit: the caption names the first date it holds
export LW_PRESENCE_CSV_CAP=2000
n=$(sent)
tg_tap "$TG_CHAT" "$M" pr:csv
pass
case $(sent_text $((n + 2))) in
    '🏠 The newest part, as CSV. '*'Hours from '*) ;;
    *) lw_fail "the caption of a cut file: $(sent_text $((n + 2)))" ;;
esac
case $(sent_text $((n + 2))) in *'Stays from'*) lw_fail "the stays file is whole, but the caption says it was cut" ;; esac
[ "$(wc -c <"$G/sent/$((n + 2)).document")" -le 2000 ] || lw_fail "the cut file is over its cap"
unset LW_PRESENCE_CSV_CAP

# Telegram refuses a document: one error text, nothing repeated (D223)
echo 400 >"$G/reject_document"
n=$(sent)
tg_tap "$TG_CHAT" "$M" pr:csv
pass
lw_expect_eq "$(sent)" $((n + 1)) "one message after a refused document"
lw_expect_eq "$(last_text)" '⚠️ The CSV could not be sent, try again later.' "the error text"
rm -f "$G/reject_document"
# the upload fails on the network: the error text, and neither a document nor the text is repeated
echo net >"$G/photo_fail"
n=$(sent)
tg_tap "$TG_CHAT" "$M" pr:csv
pass
rm -f "$G/photo_fail"
pass
lw_expect_eq "$(sent)" $((n + 1)) "a failed upload: one error text, nothing repeated"
lw_expect_eq "$(last_text)" '⚠️ The CSV could not be sent, try again later.' "the error text after a network failure"
lw_expect_eq "$(find /tmp/lw-notify -name 'upload.*' -o -name 'pres.*')" "" "files left in RAM after failures"

# presence off: the tap gets the pop-up and no file
uci set lw_state.settings.presence=0
uci commit lw_state
n=$(sent)
tg_tap "$TG_CHAT" "$M" pr:csv
pass
lw_expect_eq "$(sent)" "$n" "no document with presence off"

# Polish
pb_setup pl
pb_fixture
pb_ask /presence
n=$(sent)
tg_tap "$TG_CHAT" "$PB_M" pr:csv
pass
doc_ok $((n + 1)) presence-stays.csv
lw_expect_eq "$(sent_text $((n + 2)))" "🏠 Wszystkie pobyty i każda godzina, jako CSV." "the Polish caption"
export LW_PRESENCE_CSV_CAP=2000
tg_tap "$TG_CHAT" "$PB_M" pr:csv
pass
case $(sent_text $((n + 4))) in
    '🏠 Najnowsza część, jako CSV. '*'Godziny od '*) ;;
    *) lw_fail "the Polish caption of a cut file: $(sent_text $((n + 4)))" ;;
esac
echo ok

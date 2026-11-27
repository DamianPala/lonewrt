# R86e, R86f, D312 (SPEC): a failed upload is not silent. When sendPhoto fails (the network, exit 4, or
# a server error, exit 8 with HTTP 500) the answer of a presence view goes as the caption in a text
# message, once, with one ASCII line in the log; when sendDocument fails the CSV button gives the
# error text, once, with one line. Nothing is queued or repeated, no file stays in RAM and the log
# holds no token. The fake Bot API's photo_fail knob makes sendPhoto and sendDocument fail the way
# uclient-fetch does when the TLS write stalls (exit 4, "Connection timed out" in the real client).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/presence.inc
. /fw/tests/notify/presence.inc

no_leftovers() {
    lw_expect_eq "$(find /tmp/lw-notify -name 'upload.*' -o -name 'pres.*' -o -name 'body.*' -o -name 'err.*')" "" \
        "files left in RAM"
}
# log_count TEXT: how many lw-notify lines of the log are exactly TEXT
log_count() { grep -c "lw-notify: $1\$" "$T/syslog" || :; }

pb_setup
pb_fixture
pb_ask /presence
CAL=$(last_text)
case $CAL in '🏠 8 nights in November'*) ;; *) lw_fail "the calendar caption: $CAL" ;; esac

# --- the calendar, the hours and a day: the photo fails, the caption comes as text
for fail in net 500; do
    : >"$T/syslog"
    echo "$fail" >"$G/photo_fail"
    n=$(sent)
    pb_ask /presence
    lw_expect_eq "$PB_M" $((n + 1)) "one message after a failed photo ($fail)"
    lw_expect_eq "$(last_text)" "$CAL" "the caption as text ($fail)"
    lw_expect_eq "$(mode_of "$PB_M")" HTML "mode of the text ($fail)"
    [ ! -f "$G/sent/$PB_M.photo" ] || lw_fail "a photo is recorded although it failed ($fail)"
    lw_expect_eq "$(log_count 'presence photo not sent: the upload failed, sent as text')" 1 "the log line ($fail)"
    # the link lines (Telegram unreachable, reachable again) are the client's own and stay (R34)
    lw_expect_eq "$(grep -c 'presence' "$T/syslog")" 1 "one presence line in the log ($fail)"
    ! grep -q "$TG_TOKEN" "$T/syslog" || lw_fail "the token is in the log ($fail)"
    rm -f "$G/photo_fail"
    # nothing comes back later
    for _ in 1 2 3; do pass; done
    lw_expect_eq "$(sent)" "$PB_M" "the answer is not repeated ($fail)"
    lw_expect_eq "$(find /etc/lw-notify/queue -type f 2>/dev/null | wc -l | tr -d ' ')" 0 "queue ($fail)"
    no_leftovers
done

: >"$T/syslog"
echo net >"$G/photo_fail"
n=$(sent)
tg_tap "$TG_CHAT" "$PB_M" pr:h
pass
lw_expect_eq "$(sent)" $((n + 1)) "Hours: one text message after a failed photo"
lw_expect_eq "$(log_count 'presence photo not sent: the upload failed, sent as text')" 1 "the log line of Hours"
n=$(sent)
pb_ask '/presence 25.11'
lw_expect_eq "$PB_M" $((n + 1)) "one day: one text message after a failed photo"
lw_expect_eq "$(log_count 'presence photo not sent: the upload failed, sent as text')" 2 "the log line of the day"
rm -f "$G/photo_fail"
no_leftovers

# --- the CSV button: the first document fails, the error text goes once and the second is not tried
: >"$T/syslog"
echo net >"$G/photo_fail"
: >"$G/calls"
n=$(sent)
tg_tap "$TG_CHAT" "$PB_M" pr:csv
pass
rm -f "$G/photo_fail"
lw_expect_eq "$(sent)" $((n + 1)) "CSV: one error text"
lw_expect_eq "$(last_text)" '⚠️ The CSV could not be sent, try again later.' "the error text of the CSV"
lw_expect_eq "$(grep -c '^sendDocument$' "$G/calls")" 1 "the second document is not tried after the first failed"
lw_expect_eq "$(log_count 'presence csv not sent: the upload failed, an error text was sent')" 1 "the CSV log line"
lw_expect_eq "$(grep -c 'presence' "$T/syslog")" 1 "one presence line in the log (CSV)"
! grep -q "$TG_TOKEN" "$T/syslog" || lw_fail "the token is in the log (CSV)"
for _ in 1 2 3; do pass; done
lw_expect_eq "$(sent)" $((n + 1)) "the CSV answer is not repeated"
no_leftovers

# --- the upload and the text both fail (Telegram refuses every text): nothing reaches the chat, and the
# log says so instead of claiming the text went out (D312)
: >"$T/syslog"
echo net >"$G/photo_fail"
echo all >"$G/reject400"
n=$(sent)
pb_ask /presence
lw_expect_eq "$PB_M" "$n" "no message when the upload and the text both fail"
lw_expect_eq "$(log_count 'presence photo not sent: the upload failed, the text failed too')" 1 "the log line when both fail"
lw_expect_eq "$(log_count 'presence photo not sent: the upload failed, sent as text')" 0 "no claim that the text went out"
lw_expect_eq "$(grep -c 'presence' "$T/syslog")" 1 "one presence line in the log (both fail)"
: >"$T/syslog"
tg_tap "$TG_CHAT" "$PB_M" pr:csv
pass
lw_expect_eq "$(sent)" "$n" "no message when the CSV upload and its error text both fail"
lw_expect_eq "$(log_count 'presence csv not sent: the upload failed, the error text failed too')" 1 "the CSV log line when both fail"
lw_expect_eq "$(log_count 'presence csv not sent: the upload failed, an error text was sent')" 0 "no claim that the CSV error text went out"
rm -f "$G/photo_fail" "$G/reject400"
for _ in 1 2 3; do pass; done
lw_expect_eq "$(sent)" "$n" "nothing comes back later (both fail)"
no_leftovers

# --- the same in Polish: the dictionary's texts, the log stays English and ASCII
pb_setup pl
pb_fixture
echo net >"$G/photo_fail"
: >"$T/syslog"
n=$(sent)
pb_ask /presence
lw_expect_eq "$PB_M" $((n + 1)) "Polish: one message after a failed photo"
case $(last_text) in '🏠 8 nocy w listopadzie'*) ;; *) lw_fail "the Polish caption: $(last_text)" ;; esac
lw_expect_eq "$(log_count 'presence photo not sent: the upload failed, sent as text')" 1 "the log line (Polish)"
[ -z "$(LC_ALL=C grep -n '[^ -~]' "$T/syslog")" ] || lw_fail "the log has a character outside ASCII"
rm -f "$G/photo_fail"
echo ok

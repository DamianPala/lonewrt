# R27: no script of the image sends SMS or USSD except the preset's balance query, the replies to
# admins and the SMS of remote SIM control (R137, remote.sh, which sends only through nt_sms_send
# and so never names the tool). R12c: none runs uqmi. R12: none uses the LuCI port or modemband.sh. Checked on the
# modem scripts and, for R27, on the whole overlay.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
F=/fw/src/files
MINE="$F/etc/init.d/lw-modem-mode $F/etc/hotplug.d/iface/99-auto-apn-at $F/usr/lib/lw/lw-apn
$F/usr/sbin/lw-sms-clean $F/usr/sbin/lw-siglog"
# shellcheck disable=SC2086  # word splitting of the file list is intended
for f in $MINE; do [ -f "$f" ] || lw_fail "missing $f"; done
# R27 (D47, R46): the only SMS of the image are RACUN to 1466 and the replies to SMS admins; both go
# through the one send line of nt_sms_send in the notification library (tests/notify/isolation.sh
# lists its callers)
# the USSD walk (R135, R138) is the worker's library, ussd.sh: its step of the tool's ussd verb and the
# AT+CUSD=2 that ends a session; it sends no SMS and holds no other modem command of the kind
hits=$(grep -rnE 'sms_tool[^|;]* (send|ussd)|AT\+CMGS|AT\+CUSD' "$F" | grep -v "^$F/usr/lib/lw/ussd.sh:" || :)
uhits=$(grep -nE 'sms_tool[^|;]* send|AT\+CMGS' "$F/usr/lib/lw/ussd.sh" || :)
[ -z "$uhits" ] || lw_fail "R27: the walk worker sends an SMS: $uhits"
[ "$(grep -cE 'sms_tool[^|;]* ussd|AT\+CUSD' "$F/usr/lib/lw/ussd.sh")" = 2 ] || lw_fail "R27: the walk worker's USSD lines are not the step and the end of the session"
# shellcheck disable=SC2016  # literal $LW_AT_PORT of the source line
send=$(grep -Hn 'sms_tool -d "$LW_AT_PORT" send "$number" "$text"' "$F/usr/lib/lw/notify.sh" || :)
[ -z "$hits" ] || [ "$hits" = "$send" ] || lw_fail "R27: send or USSD: $hits"
# the libraries of remote SIM control hold no send line of their own and no modem command (R27, R138
# belongs to the walk script of a later slice, which this check does not yet name); the list of the
# store for forward last is read by nt_store_json in notify.sh
! grep -nE '^[^#]*(sms_tool|AT\+|ttyUSB)' "$F/usr/lib/lw/remote.sh" "$F/usr/lib/lw/remote-text.sh" \
    "$F/usr/lib/lw/remote-fwd.sh" || lw_fail "R27: a remote*.sh library talks to the modem"
# shellcheck disable=SC2086
! grep -nE '^[^#]*\buqmi\b' $MINE || lw_fail "R12c: uqmi"
# shellcheck disable=SC2086
! grep -nE '^[^#]*(ttyUSB1|modemband\.sh)' $MINE || lw_fail "R12: LuCI port or modemband.sh"
echo ok

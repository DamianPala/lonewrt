# R139: the scripts of remote SIM control hold no code, number, keyword or text of an operator; each
# comes from the owner's SMS, or from the preset for the balance query a reply names (R136h).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
F=/fw/src/files
SCRIPTS="$F/usr/lib/lw/remote.sh $F/usr/lib/lw/remote-text.sh $F/usr/lib/lw/remote-fwd.sh $F/usr/lib/lw/ussd.sh $F/usr/sbin/lw-ussd"
for f in $SCRIPTS; do [ -f "$f" ] || lw_fail "missing $f"; done
# shellcheck disable=SC2086  # word splitting of the file list is intended
! grep -nE '\*111#|1467|29702' $SCRIPTS || lw_fail "an operator's code or number in a script of remote SIM control"
# the balance query a reply names comes from the preset's variables
grep -q 'NT_P_QTO' "$F/usr/lib/lw/remote.sh" || lw_fail "the balance query of a reply is not the preset's"
echo ok

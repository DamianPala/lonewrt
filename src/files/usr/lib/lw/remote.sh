# Remote SIM control by SMS, slice 1 (SPEC R132 to R132j, R137 to R137f): the three commands forward,
# sms and ussd from an admin number, their grammar, usage replies and refusals, the daily counters
# and the syslog entry. Sourced by /usr/sbin/lw-notify after smsctl.sh. POSIX sh for busybox ash;
# every name has the rs_ prefix. NT_* come from notify.sh, SC_* from smsctl.sh.
# shellcheck disable=SC2034,SC2153  # settings read by /usr/sbin/lw-notify; NT_* come from notify.sh
#
# The flow: sc_collect (smsctl.sh) notes a command as "KIND NUMBER FLAG N" in $NT_RUN/sc_todo, the
# free text in $NT_RUN/sc_txt.N (never on the note line: it holds spaces, quotes and line breaks),
# and sc_run calls rs_run once the seen list is on flash. A command that passes its checks reaches
# one of the rs_act_* functions: forward is in remote-fwd.sh, sms and ussd are at the end of this
# file. The walk of a ussd is a worker of its own, /usr/sbin/lw-ussd (ussd.sh); rs_act_ussd writes its
# request, starts it, and rs_ussd_tick sends its reply and ends its record.
# Nothing here knows an operator: the codes, numbers and texts come from the owner's SMS (R139).
#
# The counter (R137) is a file on flash with one line per SMS sent: "<wall-clock time> <f|o>", f for
# a forwarded SMS that counts toward the 20 and o for every other one. Like the one of the replies
# of SMS control (sc_note) it holds the entries of the last SC_WINDOW seconds only, is written
# before the send, and only when an SMS goes out. It is not on a keep list: a flash starts it from
# zero.

RS_LOG=$NT_DIR/sms-remote
RS_TAG=lw-sms
# R137: SMS a day for all of remote SIM control, and of these the forwarded ones
RS_MAX=30
RS_FWD_MAX=20

# rs_kind TEXT (flattened and trimmed, see sc_kind): forward, sms or ussd when the first word is
# that command (R132, any case), also "ussd" with its code attached. Empty for anything else, and
# so for a word that only starts like one ("forwarding", "ussdx").
rs_kind() {
    case $(nt_lower "${1%% *}") in
        forward) echo forward ;;
        data) echo data ;;
        sms) echo sms ;;
        ussd | ussd[*#]*) echo ussd ;;
    esac
}

# rs_own TEXT (R132d): TEXT has the shape of what a router sends: after an optional part mark
# "(<i>/<n>) " a name of the shape of R48 and a colon, or a part mark whose <i> is 2 or more. The
# caller has ruled out every command shape, so a text such as "ok: thanks" is the price of never
# answering another router.
rs_own() {
    printf '%s\n' "$1" |
        grep -Eq '^\(([2-9]|[1-9][0-9]+)/[0-9]+\) |^(\([0-9]+/[0-9]+\) )?[A-Za-z0-9][A-Za-z0-9 -]{0,19}:'
}

# rs_parts_note (R132e): the message in NT_FROM and NT_TEXT, joined from the parts of a long SMS
# (nt_mp_flush), starts with sms or ussd and comes from an admin: noted for rs_run, which tells the
# admin that a command must fit in one SMS and runs nothing.
rs_parts_note() {
    [ "${NT_REMOTE:-0}" = 1 ] || return 0
    sc_is_admin "$NT_FROM" || return 0
    _rspk=$(rs_kind "$(printf '%s' "$NT_TEXT" | tr '\r\n\t' '   ' | sed 's/^ *//; s/ *$//')")
    case $_rspk in sms | ussd) echo "parts +$SC_MATCH ok" >>"$SC_TODO" ;; esac
}

# rs_used KIND: SMS counted in the last SC_WINDOW seconds, of the KIND f or o, or all of them. A time
# in the future counts, so a wrong clock can only make the limit stricter.
rs_used() {
    [ -f "$RS_LOG" ] || { echo 0; return 0; }
    awk -v lim=$(($(nt_wall) - SC_WINDOW)) -v k="$1" \
        '$1 ~ /^[0-9]+$/ && $1 > lim && (k == "all" || $2 == k) { n++ } END { print n + 0 }' "$RS_LOG"
}

# rs_note KIND: one more SMS of KIND on flash, the counted ones of the window only.
rs_note() {
    mkdir -p "$NT_DIR"
    {
        awk -v lim=$(($(nt_wall) - SC_WINDOW)) \
            '$1 ~ /^[0-9]+$/ && $1 > lim && ($2 == "f" || $2 == "o")' "$RS_LOG" 2>/dev/null
        echo "$(nt_wall) $1"
    } | lw_write_atomic "$RS_LOG"
}

# rs_ascii TEXT: TEXT as one line of printable ASCII, each character outside it one "?" (a
# multi-byte one too: the bytes after the first are dropped, as awk and ${#} count bytes here), "`"
# as "'" (R133b). Only the part of the table that the usage replies need; the text library of the
# forwarding slice widens it to the rest of R133b.
rs_ascii() {
    printf '%s' "$1" | tr '\r\n\t' '   ' | LC_ALL=C tr -d '\200-\277' | LC_ALL=C tr '\300-\377' '?' |
        tr -cd ' -~' | tr '`' "'"
}

# rs_tail3 NUMBER: the last 3 digits of an admin number, for the syslog (R137b).
rs_tail3() {
    _rst3=$(printf '%s' "$1" | tr -cd '0-9')
    printf '%s' "${_rst3#"${_rst3%???}"}"
}

# rs_log KIND ADMIN DETAIL RESULT (R137b): the one syslog entry of a command. DETAIL is the number of
# an sms, the path of a ussd or the count of a forward last; never a text.
rs_log() {
    lw_log "$RS_TAG" "remote: $1 from ...$(rs_tail3 "$2")${3:+ $3}: $4"
}

# rs_err_words RC OUT (R134): the words for a failed send, from the exit code and the output of
# sms_tool (upstream 6d84013: "sms not sent, code: <n>" with a +CMS ERROR number, or "sms not sent,
# command error", exit 1; no answer, exit 2). A timeout of ours is the same as no answer. The codes
# are those of 3GPP TS 27.005, section 3.2.5; one this table lacks is named by its number.
rs_err_words() {
    case $1 in 2 | 124) echo 'the modem did not answer'; return 0 ;; esac
    _rscd=$(printf '%s' "$2" | grep -Eo 'code: *[0-9]+' | head -n 1 | tr -cd '0-9' | sed 's/^0*//')
    if [ -n "$_rscd" ] && [ "${#_rscd}" -le 4 ]; then
        case $_rscd in
            1) echo 'the number is not in use' ;;
            8 | 10) echo 'barred by the operator' ;;
            21) echo 'rejected by the network' ;;
            27) echo 'the destination is out of service' ;;
            28) echo 'unknown number' ;;
            29) echo 'the network refused it' ;;
            30) echo 'unknown subscriber' ;;
            38) echo 'network out of order' ;;
            41) echo 'temporary network failure' ;;
            42) echo 'network busy' ;;
            47) echo 'network resources used up' ;;
            50) echo "not allowed by the SIM's plan" ;;
            69) echo 'not supported by the network' ;;
            300) echo 'modem failure' ;;
            302) echo 'not allowed now' ;;
            303) echo 'not supported by the modem' ;;
            304 | 305) echo 'the modem refused the text' ;;
            310) echo 'no SIM' ;;
            311) echo 'the SIM needs a PIN' ;;
            313) echo 'SIM failure' ;;
            314) echo 'SIM busy' ;;
            320) echo 'modem memory failure' ;;
            322) echo 'the modem memory is full' ;;
            330) echo 'no message centre number' ;;
            331) echo 'no network' ;;
            332) echo 'network timeout' ;;
            500) echo 'modem error' ;;
            *) echo "the modem gave error $_rscd" ;;
        esac
        return 0
    fi
    case $2 in
        *'command error'*) echo 'the modem refused the command' ;;
        *) echo 'the modem gave an error' ;;
    esac
}

# rs_xmit NUMBER TEXT: the one SMS send of this library, through nt_sms_send (R27). A failed send
# leaves one syslog entry and is not tried again (R46c). RS_LOCKED=locked and RS_LIMIT are set only
# by the balance query of an sms (rs_send_balance), whose caller holds the AT lock already.
rs_xmit() {
    nt_sms_send "$1" "$2" "${RS_LOCKED:-}" "${RS_LIMIT:-}" && return 0
    _rsdet=$(printf '%s' "$NT_SEND_OUT" | tr '\n' ' ' | tr -cd ' -~' | cut -c1-80)
    lw_log "$RS_TAG" "remote: SMS not sent (exit $NT_SEND_RC: $_rsdet)"
    return 1
}

# rs_send NUMBER TEXT KIND [ADMIN] (R137): one counted SMS. The counter is written first, so a kill cannot
# lead to more than the limit; a counter that cannot be saved sends nothing. When this SMS makes the
# 20 of forwarded ones (KIND f) or the 30, forwarding ends and ADMIN gets the one notice that the
# count does not include (R137c, R137f). NUMBER is where the SMS goes; ADMIN, which defaults to
# NUMBER, is the admin number whose command or forwarding made it, so a caller that sends to a
# third party (the `sms` command: ADMIN is the sender of the command) names it. After the 30 it
# sends nothing, whoever calls it (R137). The words for the failure of this SMS itself (not of a
# notice after it) are left in $NT_RUN/rs_senderr (rs_err_words); none when it went out.
rs_send() {
    rm -f "$NT_RUN/rs_senderr"
    [ "$(rs_used all)" -lt "$RS_MAX" ] || return 1
    if ! rs_note "$3"; then
        lw_log "$RS_TAG" "remote: the SMS counter cannot be saved, no SMS sent"
        return 1
    fi
    _rsrc=0
    rs_xmit "$1" "$2" || _rsrc=1
    [ "$_rsrc" = 0 ] || rs_err_words "$NT_SEND_RC" "$NT_SEND_OUT" >"$NT_RUN/rs_senderr"
    if [ "$3" = f ] && [ "$(rs_used f)" -eq "$RS_FWD_MAX" ]; then
        rs_forward_end limit
        rs_xmit "${4:-$1}" "$NT_NAME: $RS_FWD_MAX SMS forwarded today, forwarding off. sms and ussd still work." || :
    fi
    if [ "$(rs_used all)" -eq "$RS_MAX" ]; then
        rs_forward_end limit
        rs_xmit "${4:-$1}" "$NT_NAME: $RS_MAX SMS today, the daily limit. No replies until tomorrow." || :
    fi
    return "$_rsrc"
}

# rs_send_balance LIMIT (R134c): the send of bal_send for an sms that is the preset's balance query,
# which holds the AT lock: the same counted send as any other SMS of an sms command (rs_send, to the
# admin in RS_ADMIN), under that lock and within LIMIT s. Sets NT_SEND_RC as nt_sms_send does.
rs_send_balance() {
    RS_LOCKED=locked RS_LIMIT=$1
    if rs_send "$NT_P_QTO" "$NT_P_QTEXT" o "${RS_ADMIN:-}"; then
        NT_SEND_RC=0
    else
        [ "${NT_SEND_RC:-0}" != 0 ] || NT_SEND_RC=1
    fi
    RS_LOCKED='' RS_LIMIT=''
    [ "$NT_SEND_RC" = 0 ]
}

# rs_reply NUMBER TEXT: a reply to a command, counted as "o"; after the 30 of the day none goes out.
rs_reply() {
    [ "$(rs_used all)" -lt "$RS_MAX" ] || return 0
    rs_send "$1" "$2" o
}

# rs_ending (R136h): where the SIM has a preset whose balance query has fewer than 6 digits, the
# words that end a reply saying to check the balance, from the preset. Nothing otherwise.
rs_ending() {
    nt_preset_ok || return 0
    _rse=$(printf '%s' "$NT_P_QTO" | tr -cd '0-9')
    [ "${#_rse}" -lt 6 ] || return 0
    printf ' Balance: sms %s %s.' "$NT_P_QTO" "$NT_P_QTEXT"
}

# rs_need KIND ADMIN: the SMS a command of KIND from ADMIN needs room for (R137e): sms the send, its
# reply and the operator's answer; ussd a reply of up to 3 SMS and the answer; one more for the notice
# of R133h when the command's window moves forwarding away from another number (rs_win_move).
rs_need() {
    case $1 in
        sms) _rsnd=3 ;;
        ussd) _rsnd=4 ;;
        *) _rsnd=1 ;;
    esac
    [ "$1" = forward ] || [ -z "$(rs_win_move "$2")" ] || _rsnd=$((_rsnd + 1))
    echo "$_rsnd"
}

# rs_room KIND ADMIN (R137e): the count leaves room for all the SMS of a command of KIND; else the
# reason goes to ADMIN while an SMS is left, and nothing runs.
rs_room() {
    _rsleft=$((RS_MAX - $(rs_used all)))
    [ "$_rsleft" -lt "$(rs_need "$1" "$2")" ] || return 0
    [ "$_rsleft" -lt 1 ] ||
        rs_reply "$2" "$NT_NAME: only $_rsleft SMS left today, too few for this. Nothing sent."
    return 1
}

# rs_is_code WORD (R132): at least 3 characters, starts with * or #, ends with # and holds only
# digits, * and #.
rs_is_code() {
    case $1 in [*#]*'#') ;; *) return 1 ;; esac
    [ "${#1}" -ge 3 ] && [ -z "$(printf '%s' "$1" | tr -d '0-9*#')" ]
}

# rs_is_choice WORD (R132): one or more digits, * and # after an optional +, and not a code.
rs_is_choice() {
    _rsc=${1#+}
    [ -n "$_rsc" ] && [ -z "$(printf '%s' "$_rsc" | tr -d '0-9*#')" ] && ! rs_is_code "$1"
}

# rs_is_nohash WORD (R132g): starts with * or #, has 3 or more characters and does not end with #.
rs_is_nohash() {
    case $1 in [*#]*) ;; *) return 1 ;; esac
    case $1 in *'#') return 1 ;; esac
    [ "${#1}" -ge 3 ]
}

# rs_is_num WORD MIN MAX: WORD is only digits, MIN to MAX of them.
rs_is_num() {
    case $1 in '' | *[!0-9]*) return 1 ;; esac
    [ "${#1}" -ge "$2" ] && [ "${#1}" -le "$3" ]
}

# rs_usage_text KIND (R132): the usage reply of a command whose first word has none of its shapes.
rs_usage_text() {
    case $1 in
        forward)
            printf '%s: use forward on, forward on <minutes>, forward off, forward last <n> or forward.' "$NT_NAME"
            ;;
        sms)
            printf '%s: use sms <number> <text>, the number with + and its country code, or a short number.' "$NT_NAME"
            ;;
        data) printf '%s: use data off or data on.' "$NT_NAME" ;;
        ussd)
            printf '%s: use ussd <code>, which starts with * or # and ends with #, then ussd <choice>. Each answer takes a few minutes.' "$NT_NAME"
            ;;
    esac
}

# rs_age_text KIND FLAG (R132c): why an sms or ussd of FLAG runs nothing. The first scan of a run of
# the service (start) leaves a ussd's walk in doubt, so that reply says to check the balance.
rs_age_text() {
    case $2 in
        start)
            if [ "$1" = ussd ]; then
                printf '%s: ussd not done, it was already waiting when the router started. Check the balance before you send it again.%s' \
                    "$NT_NAME" "$(rs_ending)"
            else
                printf '%s: %s not done, it was already waiting when the router started. Send it again.' "$NT_NAME" "$1"
            fi
            ;;
        age)
            printf '%s: %s not done, the SMS is older than %s min or has no time. Send it again.' \
                "$NT_NAME" "$1" "$NT_SMS_AGE"
            ;;
        future)
            printf '%s: %s not done, the SMS has a wrong time. Send it again.' "$NT_NAME" "$1"
            ;;
    esac
}

# rs_run KIND NUMBER FLAG N: one noted command (see the head of this file). NUMBER is the admin
# number with its "+", FLAG the age verdict of sc_collect for sms and ussd, N the text file. Order:
# the daily limit, the grammar (a text with no shape gets its usage reply or refusal, or none when it
# looks like a router's own, rs_nonshape), then for a text with a shape the age rules, the
# refusals of its own, the room, and the command. KIND parts is a text of several SMS that starts with sms or ussd (R132e).
rs_run() {
    _rsk=$1
    _rsn=$2
    _rsf=$3
    if [ "$_rsk" != data ] && [ "$(rs_used all)" -ge "$RS_MAX" ]; then
        # R137: no command runs and none gets a reply; one syslog entry for the day
        if [ ! -e "$NT_RUN/rs_limit_logged" ]; then
            : >"$NT_RUN/rs_limit_logged"
            lw_log "$RS_TAG" "remote: $RS_MAX SMS in the last day, no command runs until one is a day old"
        fi
        return 0
    fi
    rm -f "$NT_RUN/rs_limit_logged"
    if [ "$_rsk" = parts ]; then
        rs_reply "$_rsn" "$NT_NAME: a command must fit in one SMS." || :
        rs_log command "$_rsn" '' 'refused, in several SMS'
        return 0
    fi
    # the text as the modem gave it, with its line breaks and its end (kept by the printf x)
    _rsraw=$(cat "$NT_RUN/sc_txt.$4" 2>/dev/null; printf x)
    _rsraw=${_rsraw%x}
    _rsw=$(printf '%s' "$_rsraw" | tr '\r\n\t' '   ' | sed 's/^ *//; s/ *$//')
    # the words, none of them a glob: *123# must stay what it is
    set -f
    # shellcheck disable=SC2086  # splitting on the spaces of the flattened text is the point
    set -- $_rsw
    set +f
    shift
    case $_rsk in
        data) rs_data "$@" ;;
        forward) rs_forward "$@" ;;
        sms) rs_sms "$@" ;;
        ussd) rs_ussd "$@" ;;
    esac
}

# rs_age_gate KIND (R132c): a text with the shape of an sms or a ussd runs only when it is fresh
# (FLAG ok); else its reply and the entry go out and it returns 1. Only a text with a shape comes
# here: one with none gets its usage reply whatever its age.
rs_age_gate() {
    [ "$_rsf" != ok ] || return 0
    rs_reply "$_rsn" "$(rs_age_text "$1" "$_rsf")" || :
    rs_log "$1" "$_rsn" '' "not done, $_rsf"
    return 1
}

# rs_nonshape REPLY KIND RESULT (R132, R132d): the text starts with a command word but has no shape of
# it. REPLY, the usage text or a refusal of R132g or R132j, goes out, unless the text has the shape of
# what a router sends (rs_own, or a help reply of any router, or ours by its name): a router named
# "Sms Box" would otherwise answer the usage reply of another and start a loop. Then only the entry.
rs_nonshape() {
    if rs_own "$_rsw" || sc_other_reply "$(nt_lower "$_rsw")"; then
        rs_log "$2" "$_rsn" '' 'ignored, router reply shape'
        return 0
    fi
    case $(nt_lower "$_rsw") in
        "$(nt_lower "$NT_NAME")"*)
            rs_log "$2" "$_rsn" '' 'ignored, router reply shape'
            return 0
            ;;
    esac
    rs_refuse "$1" "$2" '' "$3"
}

# rs_refuse REPLY KIND DETAIL RESULT: a reply that is the whole of the command, and its entry.
rs_refuse() {
    rs_reply "$_rsn" "$1" || :
    rs_log "$2" "$_rsn" "$3" "$4"
}

# rs_forward WORD...: the words after "forward" (R132, R137c).
rs_forward() {
    case $# in
        0) _rsa=status _rsarg='' ;;
        1)
            case $(nt_lower "$1") in
                on) _rsa=on _rsarg='' ;;
                off) _rsa=off _rsarg='' ;;
                last) _rsa=last _rsarg='' ;;
                *) _rsa=usage ;;
            esac
            ;;
        2)
            case $(nt_lower "$1") in
                on) _rsa=on ;;
                last) _rsa=last ;;
                *) _rsa=usage ;;
            esac
            rs_is_num "$2" 1 18 || _rsa=usage
            _rsarg=$2
            ;;
        *) _rsa=usage ;;
    esac
    if [ "$_rsa" = usage ]; then
        rs_nonshape "$(rs_usage_text forward)" forward 'usage'
        return 0
    fi
    # R137c: after the 20 forwarded SMS of the day forwarding is not turned on
    if [ "$_rsa" = on ] && [ "$(rs_used f)" -ge "$RS_FWD_MAX" ]; then
        rs_refuse "$NT_NAME: $RS_FWD_MAX SMS forwarded today, forward on works again tomorrow." \
            forward '' "refused, $RS_FWD_MAX forwarded today"
        return 0
    fi
    rs_act_forward "$_rsn" "$_rsa" "$_rsarg"
}

# rs_sms WORD...: the words after "sms" (R132, R134, R134b). The number is 3 to 15 digits with an
# optional +; the text everything after it, at least one character. The text must be printable
# ASCII without a backtick as the modem got it: a line break, a TAB or an accented letter refuses
# the whole text, the raw text being looked at, not the flattened one the words come from.
rs_sms() {
    _rsd=${1:-}
    # the text as sent: what follows the number in the flattened text, its inner spaces kept
    _rstext=$(printf '%s' "$_rsw" | sed 's/^[^ ]* *[^ ]* *//')
    if ! rs_is_num "${_rsd#+}" 3 15 || [ -z "$_rstext" ]; then
        rs_nonshape "$(rs_usage_text sms)" sms 'usage'
        return 0
    fi
    rs_age_gate sms || return 0
    case $_rsd in
        +*) ;;
        *)
            if [ "${#_rsd}" -ge 6 ]; then
                rs_refuse "$NT_NAME: SMS not sent, write the number with + and its country code." \
                    sms "$_rsd" 'refused, number without +'
                return 0
            fi
            ;;
    esac
    # a line break or a TAB is outside printable ASCII too, a space at the end is not; the bytes
    # are counted, not compared with empty: a command substitution would drop a line break at the end
    _rsbad=0
    case $_rstext in *'`'*) _rsbad=1 ;; esac
    [ "$(printf '%s' "$_rsraw" | LC_ALL=C tr -d ' -~' | wc -c)" -eq 0 ] || _rsbad=1
    if [ "$_rsbad" = 1 ]; then
        rs_refuse "$NT_NAME: SMS not sent, use only letters without accents, digits and common signs." \
            sms "$_rsd" 'refused, characters'
        return 0
    fi
    rs_room sms "$_rsn" || { rs_log sms "$_rsn" "$_rsd" 'refused, no room'; return 0; }
    rs_act_sms "$_rsn" "$_rsd" "$_rstext"
}

# rs_ussd WORD...: the words after "ussd" (R132, R132g, R132j). A code may be attached to the word
# ("ussd*123#" is "ussd *123#"). The checks run in the order of the spec's table; nothing moves
# the modem here.
rs_ussd() {
    _rsfirst=$(nt_lower "$_rsw")
    _rsfirst=${_rsfirst%% *}
    if [ "${#_rsfirst}" -gt 4 ]; then
        # the code attached to the command word
        _rscode=${_rsw%% *}
        _rscode=${_rscode#????}
        set -- "$_rscode" "$@"
    fi
    _rsa=usage
    _rsarg=$*
    if [ $# -ge 1 ]; then
        _rs1=$1
        case $(nt_lower "$_rs1") in
            back)
                [ $# -ne 1 ] || { _rsa=back; _rsarg=back; }
                ;;
            *)
                if rs_is_code "$_rs1"; then
                    _rsa=code
                    shift
                    for _rsx in "$@"; do rs_is_choice "$_rsx" || _rsa=usage; done
                elif rs_is_nohash "$_rs1"; then
                    # R132g: a code typed without its #
                    _rsa=nohash
                elif rs_is_choice "$_rs1"; then
                    if [ $# -eq 1 ]; then
                        _rsa=choice
                    else
                        _rsa=many
                        for _rsx in "$@"; do rs_is_choice "$_rsx" || _rsa=usage; done
                    fi
                else
                    _rsa=word
                fi
                ;;
        esac
    fi
    case $_rsa in
        usage) rs_nonshape "$(rs_usage_text ussd)" ussd 'usage' ;;
        nohash)
            rs_nonshape "$NT_NAME: a USSD code ends with #. Nothing sent." ussd 'refused, no # at the end'
            ;;
        many)
            rs_nonshape "$NT_NAME: send one number at a time, like ussd 2. Nothing sent." ussd \
                'refused, several choices'
            ;;
        word)
            rs_nonshape "$NT_NAME: $(rs_ascii "$_rs1" | cut -c1-10) is not a USSD choice. Nothing sent. Send one number, like ussd 2." \
                ussd 'refused, not a choice'
            ;;
        *)
            rs_age_gate ussd || return 0
            rs_room ussd "$_rsn" || { rs_log ussd "$_rsn" "$_rsarg" 'refused, no room'; return 0; }
            rs_act_ussd "$_rsn" "$_rsa" "$_rsarg"
            ;;
    esac
}

# forward is in remote-fwd.sh, sms and ussd are below.

# rs_is_balance NUMBER TEXT (R134c): the sms is the balance query of the SIM's operator preset (R47,
# R47d): the same number, a "+" aside, and exactly the same text.
rs_is_balance() {
    nt_preset_ok || return 1
    [ "${1#+}" = "${NT_P_QTO#+}" ] && [ "$2" = "$NT_P_QTEXT" ]
}

# rs_sms_balance ADMIN: the sms goes out as the balance query of the preset (R134c), through
# bal_query, so its pending record, its rate limit and its 10 min window exist (R36, R113c) with the
# channel sms; the send itself is rs_send's (rs_send_balance). Prints the reason it did not go out,
# nothing when it did.
rs_sms_balance() {
    RS_ADMIN=$1
    # bal_send can give up before rs_send (its deadline passed): no words of an earlier send then
    rm -f "$NT_RUN/rs_senderr"
    _rsbr=$(bal_query sms)
    case ${_rsbr%%|*} in
        ok) ;;
        rate_limited) echo 'a balance query went out a moment ago' ;;
        busy | modem_busy) echo 'the modem is busy' ;;
        read_failed) echo 'the modem did not answer' ;;
        send_failed) rs_senderr ;;
        *) echo 'the router could not send it' ;;
    esac
}

# rs_senderr: the words for the failure of the last rs_send.
rs_senderr() {
    cat "$NT_RUN/rs_senderr" 2>/dev/null || echo 'the router could not send it'
}

# rs_act_sms ADMIN NUMBER TEXT (R134 to R134c): send TEXT to NUMBER, as the admin wrote it with its "+",
# and answer ADMIN. TEXT is printable ASCII on one line, sent as it is: it came in one SMS, so it
# fits one. A send that went out starts the window of R134a, so the operator's answer comes back to
# ADMIN, and the reply, then the notice of R133h when the window moved forwarding (rs_move_notice).
# One that did not sends nothing else: the reason in words, and no window.
rs_act_sms() {
    _rssn=${2#+}
    if rs_is_balance "$2" "$3"; then
        _rssw=$(rs_sms_balance "$1")
    else
        _rssw=''
        rs_send "$_rssn" "$3" o "$1" || _rssw=$(rs_senderr)
    fi
    if [ -n "$_rssw" ]; then
        rs_reply "$1" "$NT_NAME: SMS to $2 not sent, $_rssw." || :
        rs_log sms "$1" "$_rssn" "not sent, $_rssw"
        return 0
    fi
    rs_window_start "$1"
    rs_reply "$1" "$NT_NAME: SMS sent to $2." || :
    rs_move_notice "$1"
    rs_log sms "$1" "$_rssn" sent
}

# --- the walk of a ussd (R135 to R136): the command side. The worker is /usr/sbin/lw-ussd; its files
# are in $RS_U (RAM), see the head of ussd.sh. The service writes the request and the record of the
# walk ($RS_U/walk, which rs_walking looks at: every other command gets busy, R135e), starts the
# worker, and in every pass sends the reply the worker left and ends the record when it is done. The
# paths of the admins, with the screen each step got (R135d, R135f), are $RS_U/p/<digits>/.

RS_U=$NT_RUN/ussd
# R135d: a path holds at most 8 steps, the code included, and is forgotten this long after its last walk
RS_UMAX=8
RS_ULIFE=${LW_USSD_LIFE:-600}
# the time limit of the worker: its hold (R136a) and some margin to end; R135e: how long the scan of
# the store waits for its turn at the lock, which has to cover a step (R138)
RS_UTOTAL=${LW_USSD_TOTAL:-$((LW_USSD_HOLD_MAX + 30))}
RS_USCAN_WAIT=${LW_USSD_SCAN_WAIT:-$((${LW_USSD_STEP:-25} + 10))}
# R136d: the longest the recovery of a walk cut short takes (the mode written for 60 s, the start state of
# the fallback as long again, the step in flight's 25 s before them) and how long the service waits for a
# worker it stopped to be gone
RS_URECOVER=${LW_USSD_RECOVER:-$((${LW_USSD_RETURN:-60} * 2 + ${LW_USSD_STEP:-25} + 20))}
RS_UGONE=${LW_USSD_GONE:-5}
# R136g: the record of a walk on flash (RAM does not survive a restart of the router): written at the walk's
# start and removed at its end, so a restart during a walk leaves it for the next start of the service
RS_UMARK=$NT_DIR/ussd-walk
# R136g: the notices owed for walks cut short, "<admin number> <step>" a line, on flash until sent: the
# service may be stopped again, or the router restarted, before the first pass can send them. They wait
# for the preset of the SIM (the ending of R136h) up to this long
RS_UCUT=$NT_DIR/ussd-cut
RS_UCUT_WAIT=${LW_USSD_CUT_WAIT:-120}
# R136i: a flag of the link repair older than this (uptime seconds) is no warning of a restart in 5 min
RS_WARN_AGE=${LW_USSD_WARN_AGE:-600}

# rs_upath ADMIN: the directory of the path of an admin number.
rs_upath() {
    printf '%s/p/%s' "$RS_U" "$(printf '%s' "$1" | tr -cd '0-9')"
}

# rs_upath_fresh DIR (R135d): DIR holds a path whose last walk is not 10 min back; an older one is
# forgotten.
rs_upath_fresh() {
    [ -f "$1/steps" ] || return 1
    [ $(($(nt_now) - $(nt_get "$1/last" 0))) -le "$RS_ULIFE" ] && return 0
    rm -rf "$1"
    return 1
}

# rs_ualive PID: PID is a running lw-ussd (its command line is looked at, a pid may be reused).
rs_ualive() {
    case ${1:-} in '' | *[!0-9]*) return 1 ;; esac
    grep -q lw-ussd "/proc/$1/cmdline" 2>/dev/null
}

# rs_uwalk KEY: a value of the record of the walk.
rs_uwalk() {
    sed -n "s/^$1=//p" "$RS_U/walk" 2>/dev/null | head -n 1
}

# rs_ukill: stop the worker with everything under it (the service's stop and start; a hard kill of the
# service leaves it running until the next start ends it, rs_ussd_start, and the hold ends by its own
# deadline, R136d). The record stays for rs_ussd_start and the pass that find the worker gone (rs_ussd_cut).
rs_ukill() {
    _rskp=$(rs_uwalk pid)
    if rs_ualive "$_rskp"; then
        # busybox kill takes "-PID" for a group only without "--"
        kill -TERM "-$_rskp" 2>/dev/null || kill -TERM "$_rskp" 2>/dev/null || :
    fi
    return 0
}

# rs_ureap: what is left of the walk's worker goes (R136d): its process group, from the pid of the record
# and from the worker's own (the state file), each only while its command line says lw-ussd (a pid may be
# reused). A step in flight has a group of its own and ends at its limit; it sends no later step.
rs_ureap() {
    for _rsrp in "$(rs_uwalk pid)" "$(sed -n 's/^wpid=//p' "$RS_U/w/state" 2>/dev/null | head -n 1)"; do
        rs_ualive "$_rsrp" || continue
        kill -KILL "-$_rsrp" 2>/dev/null || kill -KILL "$_rsrp" 2>/dev/null || :
    done
}

# rs_ubusy NUMBER (R135e): a command that arrives during a walk runs nothing.
rs_ubusy() {
    rs_reply "$1" "$NT_NAME: busy with a USSD menu, send it again in a few minutes." || :
    rs_log command "$1" '' 'refused, a USSD walk runs'
}

# rs_ustart: the worker, detached (like nt_st_start does the speed test): its own session, so one group
# kill reaches it and what it runs, and none of the service's locks (fds 6 to 9).
rs_ustart() {
    setsid timeout -k 3 "$RS_UTOTAL" /usr/sbin/lw-ussd </dev/null >/dev/null 2>&1 6>&- 7>&- 8>&- 9>&- &
    echo "pid=$!" >>"$RS_U/walk"
}

# rs_act_ussd ADMIN ACTION PATH (R135 to R135h): ACTION is code (PATH is the code and its choices),
# choice (PATH is the one choice) or back. The path to walk is made from the stored one, written for
# the worker, and the walk starts: its record exists before this returns, so a command that comes in
# the same scan already gets busy. The room was checked (R137e).
rs_act_ussd() {
    _rsua=$1
    _rsuact=$2
    _rsup=$(rs_upath "$1")
    _rsuold=0
    ! rs_upath_fresh "$_rsup" || _rsuold=$(grep -c '' "$_rsup/steps")
    rm -rf "$RS_U/w"
    mkdir -p "$RS_U/w/old" 2>/dev/null || { rs_log ussd "$1" "$3" 'not done, no state directory'; return 0; }
    case $_rsuact in
        code)
            set -f
            # shellcheck disable=SC2086  # the code and its choices are separate words, none a glob
            printf '%s\n' $3 >"$RS_U/w/steps"
            set +f
            ;;
        choice | back)
            if [ "$_rsuold" = 0 ]; then
                rs_refuse "$NT_NAME: no USSD menu open. A menu closes at [end], 10 min after its last step or at a restart. Start with ussd and the code." \
                    ussd "$3" 'refused, no menu open'
                return 0
            fi
            if [ "$_rsuact" = back ]; then
                if [ "$_rsuold" -le 1 ]; then
                    rs_refuse "$NT_NAME: nothing to go back to. Start over with ussd and the code." \
                        ussd back 'refused, nothing to go back to'
                    return 0
                fi
                head -n $((_rsuold - 1)) "$_rsup/steps" >"$RS_U/w/steps"
            else
                { cat "$_rsup/steps"; printf '%s\n' "$3"; } >"$RS_U/w/steps"
            fi
            ;;
    esac
    _rsun=$(grep -c '' "$RS_U/w/steps")
    if [ "$_rsun" -gt "$RS_UMAX" ]; then
        rs_refuse "$NT_NAME: a USSD path has at most $RS_UMAX steps." ussd "$3" "refused, more than $RS_UMAX steps"
        return 0
    fi
    # R135f: the screens the steps before the last got in the walk before, which the worker compares
    if [ "$_rsuact" != code ]; then
        _rsui=1
        while [ "$_rsui" -lt "$_rsun" ]; do
            [ ! -f "$_rsup/s$_rsui" ] || cp "$_rsup/s$_rsui" "$RS_U/w/old/s$_rsui"
            _rsui=$((_rsui + 1))
        done
    fi
    printf '%s\n' "$1" >"$RS_U/w/admin"
    printf 'admin=%s\naction=%s\nsteps=%s\n' "$1" "$_rsuact" "$_rsun" >"$RS_U/walk"
    rs_umark_set "$1" "$_rsun"
    # R134a: the answer to the walk comes back to the admin; the notice of R133h waits for its end (R135e)
    rs_window_start "$1" $((LW_USSD_HOLD_MAX + RS_WIN))
    printf '%s\n' "${RS_MOVE:-}" >"$RS_U/notice"
    RS_MOVE=''
    rs_ustart
}

# rs_ureplay: the line of R135i for the walk in $RS_U/w, which a path with a choice that the network ended
# gets: the path as walked, as the command that runs it again in one SMS; none for a path of only a code, for
# a path that came whole in the SMS that started it (action code: the line would repeat that command) or for a
# command of more than 80 characters (D478). Printed with its line break, or nothing.
rs_ureplay() {
    [ "$(grep -c '' "$RS_U/w/steps" 2>/dev/null)" -ge 2 ] || return 0
    [ "$(rs_uwalk action)" != code ] || return 0
    _rsrc="ussd $(tr '\n' ' ' <"$RS_U/w/steps")"
    _rsrc=${_rsrc% }
    [ "${#_rsrc}" -le 80 ] || return 0
    printf '\nNext time in one SMS: %s' "$_rsrc"
}

# rs_ussd_text: the reply of the finished walk in $RS_U/w, as the text for rs_pack on stdout and its
# ending, which stays whole (R133d), in $RS_UEND, and the line of R135i that follows ` [end]` in $RS_UOPT
# (rs_pack leaves it out where it cannot stay whole). NT_NAME first (R135b).
rs_ussd_text() {
    RS_UEND='' RS_UOPT=''
    _rskind=$(sed -n 's/^kind=//p' "$RS_U/w/out")
    _rsstep=$(sed -n 's/^step=//p' "$RS_U/w/out")
    _rserr=$(sed -n 's/^err=//p' "$RS_U/w/out")
    _rsmenu=$(sed -n 's/^menu=//p' "$RS_U/w/out")
    # R135g: a reply with a menu to a path that holds a choice says how to go on
    _rskeep=0
    [ ! -f "$RS_U/w/path/steps" ] || _rskeep=$(grep -c '' "$RS_U/w/path/steps")
    _rsg=''
    [ "$_rskeep" -lt 2 ] || _rsg='
Reply: ussd and a number, or ussd back'
    case $_rskind in
        ok)
            printf '%s: ' "$NT_NAME"
            cat "$RS_U/w/screen"
            if [ "$_rsmenu" = 1 ]; then
                RS_UEND=$_rsg
            else
                RS_UEND=' [end]'
                RS_UOPT=$(rs_ureplay)
            fi
            ;;
        changed)
            if [ "$(rs_uwalk action)" = back ]; then
                printf '%s: menu changed, nothing sent:\n' "$NT_NAME"
            else
                printf '%s: menu changed, your %s not sent:\n' "$NT_NAME" "$(tail -n 1 "$RS_U/w/steps")"
            fi
            cat "$RS_U/w/screen"
            RS_UEND=$_rsg
            ;;
        busy) printf '%s: router busy, send the ussd again in a few minutes.' "$NT_NAME" ;;
        *)
            printf '%s: USSD stopped at step %s: ' "$NT_NAME" "$_rsstep"
            if [ -n "$_rserr" ]; then printf '%s' "$_rserr"; else printf '%s' "$(cat "$RS_U/w/screen")"; fi
            printf '.'
            ;;
    esac
}

# rs_ussd_reply: send the reply the worker left, in the parts that still fit the day (R133d, R137e), at
# once, though the mode may not be back yet (R135).
rs_ussd_reply() {
    _rsra=$(cat "$RS_U/w/admin")
    _rsrl=$((RS_MAX - $(rs_used all)))
    [ "$_rsrl" -le 3 ] || _rsrl=3
    [ "$_rsrl" -ge 1 ] || return 0
    # a file, not a pipe: the ending rs_ussd_text sets must stay in this shell
    rs_ussd_text >"$RS_U/text"
    _rsrn=$(rs_pack "$_rsrl" "$RS_U/pack" "$RS_UEND" "$RS_UOPT" <"$RS_U/text")
    _rsrn=${_rsrn%% *}
    _rsrp=1
    while [ "$_rsrp" -le "$_rsrn" ]; do
        rs_send "$_rsra" "$(cat "$RS_U/pack/$_rsrp")" o "$_rsra" || break
        _rsrp=$((_rsrp + 1))
    done
    rm -f "$RS_U/text"
}

# rs_ussd_result: the result of the walk in $RS_U/w as the words of the syslog entry (R137b), never a screen.
rs_ussd_result() {
    case $(sed -n 's/^kind=//p' "$RS_U/w/out") in
        ok) if [ "$(sed -n 's/^menu=//p' "$RS_U/w/out")" = 1 ]; then echo 'ok, menu'; else echo 'ok, session ended'; fi ;;
        changed) echo "menu changed at step $(sed -n 's/^step=//p' "$RS_U/w/out")" ;;
        busy) echo 'refused, router busy' ;;
        *)
            _rsre=$(sed -n 's/^err=//p' "$RS_U/w/out")
            echo "stopped at step $(sed -n 's/^step=//p' "$RS_U/w/out")${_rsre:+: $_rsre}"
            ;;
    esac
}

# rs_ussd_finish: the worker is done (the mode is back, or not): the path it left is the admin's now, a
# new one replacing the old, or none (R135b, R135c); the window of R134a runs 10 min more, with the notice of R133h
# that waited for the walk's end (R135e); the one syslog entry (R137b); the record goes, so the other commands run again.
rs_ussd_finish() {
    _rsfa=$(cat "$RS_U/w/admin")
    _rsfk=$(sed -n 's/^kind=//p' "$RS_U/w/out")
    _rsfr=$(rs_ussd_result)
    [ "$(cat "$RS_U/w/done" 2>/dev/null)" != not-restored ] || _rsfr="$_rsfr, mode not restored"
    _rsfp=$(rs_upath "$_rsfa")
    if [ "$_rsfk" = busy ]; then
        # R136b: the walk did not run, so the path stays as it was for the ussd sent again
        rs_window_cancel "$_rsfa"
    else
        rm -rf "$_rsfp"
        if [ -d "$RS_U/w/path" ]; then
            mkdir -p "$RS_U/p" && mv "$RS_U/w/path" "$_rsfp" && nt_now >"$_rsfp/last"
            # who the path is for, as the SMS goes to it (R136i)
            [ ! -d "$_rsfp" ] || printf '%s\n' "$_rsfa" >"$_rsfp/admin"
        fi
        rs_window_end "$_rsfa"
        RS_MOVE=$(cat "$RS_U/notice" 2>/dev/null)
        rs_move_notice "$_rsfa"
    fi
    rs_log ussd "$_rsfa" "$(tr '\n' ' ' <"$RS_U/w/steps" | sed 's/ *$//')" "$_rsfr"
    rm -rf "$RS_U/walk" "$RS_U/w" "$RS_U/notice"
    rs_umark_clear
    rs_inbox_now
}

# rs_inbox_now (R135e): the walk is over, so the next pass reads the store whatever its count says: the
# count of the last read may not show an SMS that came while the modem was busy with the walk, and a
# command found only at the next change of the count would wait minutes (NT_FULL_EVERY passes).
rs_inbox_now() {
    rm -f "$NT_RUN/count" "$NT_RUN/next_inbox"
    : >"$NT_RUN/need_recv"
}

# rs_umark_set ADMIN STEPS (R136g): the walk's record on flash, at its start: the admin number and the
# steps of the path. One small write at the start and one removal at the end of each walk: a restart
# of the router during a walk is the one case no RAM record survives, and the admin must still be told
# not to send the ussd again. The write is synced, as the seen list is before a command runs (sc_run).
# A record that cannot be saved is logged and the walk runs: a restart during it is then not reported.
rs_umark_set() {
    mkdir -p "$NT_DIR"
    if printf 'admin=%s\nsteps=%s\n' "$1" "$2" | lw_write_atomic "$RS_UMARK"; then
        sync
    else
        lw_log "$RS_TAG" "remote: the USSD walk's record cannot be saved, a restart during it will not be reported"
    fi
}

rs_umark_clear() {
    [ ! -e "$RS_UMARK" ] || rm -f "$RS_UMARK"
}

# rs_cut_text STEP (R136g, R136h): the reply to the admin whose walk was cut short.
rs_cut_text() {
    printf '%s: USSD cut short at step %s, check the balance before you send it again.%s' \
        "$NT_NAME" "$1" "$(rs_ending)"
}

# rs_cut_owe ADMIN STEP: the walk was cut short; the admin is owed the notice of R136g, which rs_cut_tick
# sends. The walk's record on flash goes: its job, to tell a start about a walk, is done.
rs_cut_owe() {
    mkdir -p "$NT_DIR"
    printf '%s %s\n' "$1" "$2" >>"$RS_UCUT" ||
        lw_log "$RS_TAG" "remote: the notice of a cut-short USSD walk cannot be saved"
    rs_umark_clear
}

# rs_cut_tick (R136g): the owed notices go out, once the SIM's preset is known, so a reply says where the
# balance is checked (R136h), or after RS_UCUT_WAIT s without it; not while a walk runs (R135e). The list
# is taken first, so a kill in between loses a notice and never sends one twice. Counted as a reply, so
# none after the 30 (R137). A number that is no admin now (the profile changed) is told nothing.
rs_cut_tick() {
    [ -s "$RS_UCUT" ] || return 0
    rs_walking && return 0
    mkdir -p "$RS_U" || return 0
    if [ -z "$NT_P_STATE" ]; then
        [ -f "$RS_U/cut-wait" ] || { nt_now >"$RS_U/cut-wait"; return 0; }
        [ $(($(nt_now) - $(nt_get "$RS_U/cut-wait" 0))) -ge "$RS_UCUT_WAIT" ] || return 0
    fi
    cat "$RS_UCUT" >"$RS_U/cut-send" && rm -f "$RS_UCUT" "$RS_U/cut-wait" || return 0
    while read -r _rsca _rscs <&3; do
        sc_is_admin "$_rsca" || continue
        rs_reply "$_rsca" "$(rs_cut_text "$_rscs")" || :
    done 3<"$RS_U/cut-send"
    rm -f "$RS_U/cut-send"
}

# rs_ussd_recover: the modem, wwan and the session of a walk cut short are given back (R136d): `lw-ussd
# recover` reads the state file of the worker. What is left of the worker goes first (rs_ureap). The
# hold is not touched: it ends at its deadline with no tail, so the repair acts again within 7 min of
# the walk's start. Prints nothing; the result is the exit code, 0 when the mode is back.
rs_ussd_recover() {
    rs_ureap
    timeout -k 3 "$RS_URECOVER" /usr/sbin/lw-ussd recover </dev/null >/dev/null 2>&1 6>&- 7>&- 8>&- 9>&-
}

# rs_ussd_cut: the worker is gone and did not say it was done: a walk cut short (R136d), by a kill or a
# crash of it or by the stop of the service. The modem gets its mode back and wwan its place at once
# (rs_ussd_recover), the record goes so the other commands run again, and the path and the window of the
# admin with it. The admin is told, once the service runs (R136g, rs_cut_owe): the step is the one the
# worker had begun (the state file; 1 when none had), and the ussd is not run again, so no step goes out
# twice. A walk whose reply already went out owes no notice: the admin has its result.
rs_ussd_cut() {
    _rscu=$(cat "$RS_U/w/admin" 2>/dev/null)
    _rsco=$_rscu
    [ ! -f "$RS_U/w/sent" ] || _rsco=''
    _rscp=$(sed -n 's/^step=//p' "$RS_U/w/state" 2>/dev/null | head -n 1)
    case $_rscp in '' | *[!0-9]*) _rscp=1 ;; esac
    _rscr='mode back'
    rs_ussd_recover || _rscr='mode not restored'
    rs_log ussd "$_rscu" "$(tr '\n' ' ' <"$RS_U/w/steps" 2>/dev/null | sed 's/ *$//')" \
        "cut short at step $_rscp, $_rscr"
    [ -z "$_rscu" ] || rm -rf "$(rs_upath "$_rscu")"
    [ -z "$_rscu" ] || rs_window_end "$_rscu"
    rm -rf "$RS_U/walk" "$RS_U/w" "$RS_U/notice"
    if [ -n "$_rsco" ]; then rs_cut_owe "$_rsco" "$_rscp"; else rs_umark_clear; fi
    rs_inbox_now
}

# rs_ussd_lost (R136g): the service starts and finds the walk's record on flash but none in RAM: the
# router restarted during the walk. Nothing of it is known but the admin and the number of steps; the
# mode comes back through the start (R11), the hold and the paths are gone with the RAM. The admin is owed
# the notice as for any cut walk, the step being the last of the path: a step may have gone out, and which
# one is not known, so this is the number that tells the owner the most to check.
rs_ussd_lost() {
    _rsla=$(sed -n 's/^admin=//p' "$RS_UMARK" | head -n 1)
    _rsls=$(sed -n 's/^steps=//p' "$RS_UMARK" | head -n 1)
    case $_rsls in '' | *[!0-9]*) _rsls=1 ;; esac
    if sc_is_admin "$_rsla"; then
        rs_log ussd "$_rsla" '' "cut short by a restart of the router, step $_rsls at most"
        rs_window_end "$_rsla"
        rs_cut_owe "$_rsla" "$_rsls"
    else
        rs_umark_clear
    fi
}

# rs_ussd_start (R136d, R136g): at the start of the service, after it stopped a worker of the run
# before (rs_ukill) and before its first pass: the worker is given a moment to be gone and then ended;
# a record in RAM is then finished or cut short as every pass does it, and a record on flash with none
# in RAM is a walk the restart of the router cut short.
rs_ussd_start() {
    [ "${NT_REMOTE:-0}" = 1 ] || return 0
    _rsgw=0
    while [ "$_rsgw" -lt "$RS_UGONE" ] && rs_ualive "$(rs_uwalk pid)"; do
        sleep 1
        _rsgw=$((_rsgw + 1))
    done
    rs_ureap
    if [ -f "$RS_U/walk" ]; then
        rs_ussd_tick
    elif [ -f "$RS_UMARK" ]; then
        rs_ussd_lost
    fi
}

# rs_warn_tick (R136i): the link repair left the flag that it restarts the router one cycle from now
# (lw_ussd_restart_warn: `KEY UPTIME`): each admin number with a stored USSD path (R135d) and the number
# forwarding goes to get one SMS, counted toward the 30 and not sent once they are reached (rs_reply).
# Once per restart: the key is the repair's restart count, written to RAM before the sends, so a kill
# in between loses a warning and never repeats one. A flag that is damaged, in a directory that is not
# root's or older than RS_WARN_AGE s is no warning; the flag stays for the repair to remove (it does when
# the failure ends). While a walk runs nothing is sent (R135e): the next pass does it.
rs_warn_tick() {
    [ -e "$LW_USSD_WARN_FILE" ] || return 0
    lw_state_dir_ok "$LW_USSD_DIR" && [ -f "$LW_USSD_WARN_FILE" ] && [ ! -L "$LW_USSD_WARN_FILE" ] || return 0
    rs_walking && return 0
    _rswk='' _rswu='' _rswx=''
    read -r _rswk _rswu _rswx <"$LW_USSD_WARN_FILE" || :
    case $_rswk in '' | *[!0-9]*) return 0 ;; esac
    case $_rswu in '' | *[!0-9]*) return 0 ;; esac
    [ -z "$_rswx" ] || return 0
    _rswn=$(lw_uptime)
    [ "$_rswu" -le "$_rswn" ] && [ $((_rswn - _rswu)) -le "$RS_WARN_AGE" ] || return 0
    [ "$(nt_get "$RS_U/warned")" != "$_rswk" ] || return 0
    mkdir -p "$RS_U" && echo "$_rswk" >"$RS_U/warned" || return 0
    # who gets it: the admins with a path (their numbers are in the path's record), and where
    # forwarding goes, each once
    _rswl=' '
    for _rswp in "$RS_U"/p/*; do
        [ -d "$_rswp" ] || continue
        rs_upath_fresh "$_rswp" || continue
        _rswa=$(cat "$_rswp/admin" 2>/dev/null)
        [ -n "$_rswa" ] || continue
        case $_rswl in *" $_rswa "*) continue ;; esac
        _rswl="$_rswl$_rswa "
    done
    if rs_target; then
        case $_rswl in *" $RS_TO "*) ;; *) _rswl="$_rswl$RS_TO " ;; esac
    fi
    for _rswa in $_rswl; do
        rs_reply "$_rswa" "$NT_NAME: self-repair restarts the router in about 5 min. An open USSD menu will close." || :
    done
    lw_log "$RS_TAG" "remote: restart warning, $(printf '%s' "$_rswl" | wc -w | tr -d ' ') numbers"
}

# rs_ussd_tick: every pass of the service while a walk runs: the reply the worker left goes out, and a
# worker that is done or gone ends the record. Also forgets the paths that ran out (R135d).
rs_ussd_tick() {
    if [ -d "$RS_U/p" ]; then
        for _rstp in "$RS_U"/p/*; do
            [ -d "$_rstp" ] || continue
            rs_upath_fresh "$_rstp" || :
        done
    fi
    [ -f "$RS_U/walk" ] || return 0
    # the end is looked at before the reply: the worker writes the reply first, so a walk seen as over
    # never ends without the reply it left
    _rsud=0
    if [ -f "$RS_U/w/done" ] || ! rs_ualive "$(rs_uwalk pid)"; then _rsud=1; fi
    if [ -f "$RS_U/w/reply" ] && [ ! -f "$RS_U/w/sent" ]; then
        : >"$RS_U/w/sent"
        rs_ussd_reply
        # R136g: the admin has the walk's result, so a restart of the router from here on owes no notice
        # (the record's removal, moved from the walk's end)
        rs_umark_clear
    fi
    [ "$_rsud" = 1 ] || return 0
    if [ -f "$RS_U/w/done" ]; then rs_ussd_finish; else rs_ussd_cut; fi
    return 0
}

# rs_walk_inbox (R135e): the pass of the store scan while a walk runs. It does not skip when the lock
# is busy (R34b) but waits for it, up to a step and its margin, and says so in $RS_U/scan, so the worker
# starts no step while the scan has its turn (flock is not first come first served: a worker that
# takes the lock again at once could starve the scan). The scan then reads the list and sends the busy
# reply to a command it finds in one hold of the lock (the sends of rs_xmit are told the lock is
# held), and the worker's next step comes after it. Every command that arrives gets busy, so no
# other SMS goes out here.
rs_walk_inbox() {
    echo "$$" >"$RS_U/scan"
    if ! exec 6>"$LW_AT_LOCK"; then
        rm -f "$RS_U/scan"
        return 0
    fi
    if timeout "$RS_USCAN_WAIT" flock 6; then
        NT_AT_HELD=1 RS_LOCKED=locked RS_LIMIT=$NT_SEND_LIMIT
        if nt_balance_inbox_read; then
            sc_run
        fi
        NT_AT_HELD='' RS_LOCKED='' RS_LIMIT=''
    fi
    exec 6>&-
    rm -f "$RS_U/scan" "$NT_RUN/need_recv"
}

# R148d: only on has an age gate; both actions outlive the reply budget.
rs_data() {
    _rsda=$(nt_lower "${1:-}")
    case $#:${_rsda} in
        1:off | 1:on) ;;
        *) rs_nonshape "$(rs_usage_text data)" data usage; return 0 ;;
    esac
    if [ "$_rsda" = on ] && [ "$_rsf" != ok ]; then
        rs_reply "$_rsn" "$(rs_age_text 'data on' "$_rsf")" || :
        _rsds=on
        ! lw_data_off || _rsds=off
        rs_log data "$_rsn" '' "$_rsds, not done, $_rsf"
        return 0
    fi
    rs_act_data "$_rsn" "$_rsda"
}

# R148b, D476: publish the hold before waiting for a cycle that already owns the lock.
rs_data_wait() {
    _rsdw=0
    while [ -L /tmp/wwan-recover.lock ]; do
        _rsdp=$(readlink /tmp/wwan-recover.lock)
        _rsdp=${_rsdp%%:*}
        case $_rsdp in '' | *[!0-9]*) break ;; esac
        tr '\0' ' ' 2>/dev/null <"/proc/$_rsdp/cmdline" |
            grep -q wwan-recover || break
        [ "$_rsdw" -lt 40 ] || return 1
        sleep 1
        _rsdw=$((_rsdw + 1))
    done
}

# R148g: how long data off waits for wwan to go down.
RS_DATA_DOWN=${LW_DATA_DOWN:-20}

# R148g: up, down or unknown for wwan as netifd sees it now (same check as us_wwan_live in ussd.sh,
# which runs in the separate lw-ussd worker and is not sourced by lw-notify).
rs_wwan_live() {
    if ! _rswj=$(timeout 5 ifstatus wwan 2>&1); then
        case $_rswj in *'not found'*) echo down ;; *) echo unknown ;; esac
        return 0
    fi
    if [ "$(printf '%s\n' "$_rswj" | jsonfilter -e '@.up' 2>/dev/null)" = true ] ||
        [ "$(printf '%s\n' "$_rswj" | jsonfilter -e '@.pending' 2>/dev/null)" = true ]; then
        echo up
    else
        echo down
    fi
}

rs_act_data() {
    _rsdm=''
    if [ "$2" = off ]; then
        _rsdf=0
        if ! lw_data_off; then
            mkdir -p /var/run
            : >"$LW_DATA_RAM"
            if ! { mkdir -p "$LW_DATA_DIR" && lw_state_dir_ok "$LW_DATA_DIR" &&
                [ ! -e "$LW_DATA_DIR/off" ] && [ ! -L "$LW_DATA_DIR/off" ] &&
                printf 'off\n' | lw_write_atomic "$LW_DATA_DIR/off"; }; then
                _rsdm=' Data comes back at the next restart.'
            fi
            sync
            # R148f: separate RAM count, never cellular failure accounting.
            rm -f /var/run/lw-data-cycles
            rs_data_wait || :
            ifdown wwan
            _rsdf=1
        fi
        # R148g, D485: verify wwan is down on every data off, retrying ifdown up to RS_DATA_DOWN s.
        _rsw=$(rs_wwan_live)
        if [ "$_rsw" != down ]; then
            _rsd0=$(cut -d. -f1 /proc/uptime)
            while :; do
                if [ "$_rsdf" = 0 ]; then
                    ifdown wwan
                    _rsw=$(rs_wwan_live)
                    [ "$_rsw" != down ] || break
                fi
                _rsdf=0
                [ $(($(cut -d. -f1 /proc/uptime) - _rsd0)) -lt "$RS_DATA_DOWN" ] || break
                sleep 1
                _rsw=$(rs_wwan_live)
                [ "$_rsw" != down ] || break
            done
        fi
        [ "$(cat "$LW_DATA_DIR/off" 2>/dev/null)" = off ] || _rsdm=' Data comes back at the next restart.'
        if [ "$_rsw" = down ]; then
            _rsdt="$NT_NAME: data off. SMS, forward, sms and ussd still work. Send data on to turn internet back on."
            [ -z "$_rsdm" ] || _rsdt="$NT_NAME: data off. SMS, forward, sms and ussd still work.$_rsdm"
        else
            _rsdt="$NT_NAME: data off is set, but the link is still up. Send data off again, or reboot to stop it.$_rsdm"
        fi
    else
        if lw_data_off; then
            # R148a: never claim on if the persistent hold could not be removed.
            lw_ussd_hold_clear || :
            # R148a: a cycle finishing after this command must not restore its old counters.
            if [ -f "$LW_DATA_DIR/off" ]; then
                mv -f "$LW_DATA_DIR/off" "$LW_DATA_DIR/reset"
            else
                : >/var/run/lw-data-reset
            fi
            if [ -e "$LW_DATA_DIR/off" ]; then
                rs_log data "$1" '' 'off, could not remove state'
                return 0
            fi
            rm -f "$LW_DATA_RAM" /etc/wwan-recover.state /tmp/wwan-recover.run \
                /var/run/lw-data-cycles /tmp/lw-apn.fails /tmp/lw-link.first \
                /tmp/lw-link.closing "$LW_USSD_WARN_FILE"
            if [ "$(lw_link_get state /etc/lw-link.outage)" = open ]; then
                rm -f /etc/lw-link.outage
            fi
            # R148a/R11: end EDGE fallback before the new data call, as at a start.
            if [ "$(/usr/sbin/lw-fallback mode)" = edge ] && /usr/sbin/lw-fallback lte; then
                :
            else
                ifup wwan
            fi
        fi
        _rsdt="$NT_NAME: data on, internet in about 2 min."
    fi
    rs_reply "$1" "$_rsdt" || :
    rs_log data "$1" '' "$2"
}

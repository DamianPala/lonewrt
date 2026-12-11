# Remote SIM control by SMS, slice 1 (SPEC R132 to R132j, R137 to R137f): the three commands forward,
# sms and ussd from an admin number, their grammar, usage replies and refusals, the daily counters
# and the syslog entry. Sourced by /usr/sbin/lw-notify after smsctl.sh. POSIX sh for busybox ash;
# every name has the rs_ prefix. NT_* come from notify.sh, SC_* from smsctl.sh.
# shellcheck disable=SC2034,SC2153  # settings read by /usr/sbin/lw-notify; NT_* come from notify.sh
#
# The flow: sc_collect (smsctl.sh) notes a command as "KIND NUMBER FLAG N" in $NT_RUN/sc_todo, the
# free text in $NT_RUN/sc_txt.N (never on the note line: it holds spaces, quotes and line breaks),
# and sc_run calls rs_run once the seen list is on flash. A command that passes its checks reaches
# one of the rs_act_* functions at the end of this file: this slice leaves them empty, they only
# write the syslog entry, and the later slices fill them (forwarding, the send, the USSD walk).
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

# rs_xmit NUMBER TEXT: the one SMS send of this library, through nt_sms_send (R27). A failed send
# leaves one syslog entry and is not tried again (R46c).
rs_xmit() {
    nt_sms_send "$1" "$2" && return 0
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
# sends nothing, whoever calls it (R137).
rs_send() {
    [ "$(rs_used all)" -lt "$RS_MAX" ] || return 1
    if ! rs_note "$3"; then
        lw_log "$RS_TAG" "remote: the SMS counter cannot be saved, no SMS sent"
        return 1
    fi
    _rsrc=0
    rs_xmit "$1" "$2" || _rsrc=1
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

# rs_need KIND: the SMS a command of KIND needs room for (R137e): sms the send, its reply and the
# operator's answer; ussd a reply of up to 3 SMS and the answer. The notice of R133h, when the
# command moves forwarding, is added here by the forwarding slice.
rs_need() {
    case $1 in
        sms) echo 3 ;;
        ussd) echo 4 ;;
        *) echo 1 ;;
    esac
}

# rs_room KIND ADMIN (R137e): the count leaves room for all the SMS of a command of KIND; else the
# reason goes to ADMIN while an SMS is left, and nothing runs.
rs_room() {
    _rsleft=$((RS_MAX - $(rs_used all)))
    [ "$_rsleft" -lt "$(rs_need "$1")" ] || return 0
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
    if [ "$(rs_used all)" -ge "$RS_MAX" ]; then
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
    rs_act_sms "$_rsn" "${_rsd#+}" "$_rstext"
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

# The functions below are where the later slices act. This slice only writes the entry of R137b
# with the result "not built yet" and sends nothing, so a command that is well formed and has room
# does nothing (and gets no reply) until they are filled.

# rs_act_forward ADMIN ACTION ARG: forward status, on [ARG minutes], off or last [ARG], from ADMIN
# (R133 to R133h, R134a); the forwarding slice fills it.
rs_act_forward() {
    rs_log forward "$1" "$2${3:+ $3}" 'not built yet'
}

# rs_act_sms ADMIN NUMBER TEXT: send TEXT to NUMBER and answer ADMIN (R134 to R134c); the send slice
# fills it. TEXT is printable ASCII on one line.
rs_act_sms() {
    rs_log sms "$1" "$2" 'not built yet'
}

# rs_act_ussd ADMIN ACTION PATH: ACTION is code (PATH is the code and its choices), choice (PATH is
# the one choice) or back (R135 to R136i); the USSD walk fills it.
rs_act_ussd() {
    rs_log ussd "$1" "$3" 'not built yet'
}

# rs_forward_end WHY: forwarding ends because the daily limit is reached (R137c, R137f); the
# forwarding slice fills it and writes the entry of R137b.
rs_forward_end() { :; }

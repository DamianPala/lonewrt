# The Settings message and the presence entry of the bot (SPEC R85, R90, R90a, R91c, R91e, D240, D253,
# D254, D327). Sourced by /usr/sbin/lw-notify after notify.sh and lang.sh; POSIX sh for busybox ash.
# The stored values live in /etc/config/lw_state (lang.sh); the 2G message switch keeps its own
# file (R37c) and is only shown and turned here.

# nt_set_line KEY ON: one line of the Settings message, the state in its words.
nt_set_line() {
    if [ "$2" = 1 ]; then nt_t "set.$1.on"; else nt_t "set.$1.off"; fi
    echo
}

# nt_settings_text: the Settings message (R90). The presence lines are there only while presence is
# on; with it off one line says where it is turned on.
nt_settings_text() {
    printf '%s\n' "$(nt_t set.head)" "$(nt_t set.lang "$(nt_h "$(nt_lang_name "$NT_LANG")")")"
    _s2=0
    ! nt_2g_on || _s2=1
    printf '%s' "$(nt_set_line 2g "$_s2")"
    if nt_presence_on; then
        _sa=0
        _se=0
        ! nt_pa_on arrived || _sa=1
        ! nt_pa_on empty || _se=1
        printf '\n%s\n%s' "$(nt_set_line arr "$_sa")" "$(nt_set_line emp "$_se")"
        printf '\n%s' "$(nt_t set.theme "$(nt_t "theme.$(nt_theme)")")"
    else
        printf '\n%s' "$(nt_t set.pres.off)"
    fi
}

# nt_set_toggle KEY ON DATA: the button that turns the setting the other way; the data names the
# state it asks for, so a tap on an old message cannot flip the switch back (R37d).
nt_set_toggle() {
    if [ "$2" = 1 ]; then
        nt_btn "$(nt_t "set.b.$1.off")" "st:$3:off"
    else
        nt_btn "$(nt_t "set.b.$1.on")" "st:$3:on"
    fi
}

# nt_theme_buttons: one button per theme with its name and the chosen one marked (R90, D327)
nt_theme_buttons() {
    _tbr=
    for _tbc in light dark; do
        _tbn=$(nt_t "theme.$_tbc")
        [ "$_tbc" != "$(nt_theme)" ] || _tbn="$_tbn ✓"
        _tbr="$_tbr${_tbr:+,}$(nt_btn "$_tbn" "st:theme:$_tbc")"
    done
    printf '%s' "$_tbr"
}

# nt_settings_markup: one button per shipped language with its own name and the chosen one marked,
# then one button per switch (R90).
nt_settings_markup() {
    _sr=
    for _sc in $(nt_lang_codes); do
        _sn=$(nt_lang_name "$_sc")
        [ "$_sc" != "$NT_LANG" ] || _sn="$_sn ✓"
        _sr="$_sr${_sr:+,}$(nt_btn "$_sn" "st:lang:$_sc")"
    done
    _s2=0
    ! nt_2g_on || _s2=1
    _sk="[$_sr],[$(nt_set_toggle 2g "$_s2" 2g)]"
    if nt_presence_on; then
        _sa=0
        _se=0
        ! nt_pa_on arrived || _sa=1
        ! nt_pa_on empty || _se=1
        _sk="$_sk,[$(nt_set_toggle arr "$_sa" arr)],[$(nt_set_toggle emp "$_se" emp)]"
        _sk="$_sk,[$(nt_theme_buttons)]"
        _sk="$_sk,[$(nt_btn "$(nt_t set.b.hd)" hd:new)]"
    fi
    nt_markup "{\"inline_keyboard\":[$_sk]}"
}

# nt_settings_cmd: /settings and the keyboard button.
nt_settings_cmd() { nt_send "$(nt_settings_text)" "$(nt_settings_markup)"; }

# nt_settings_edit: the Settings message under the tapped button, in its new state.
nt_settings_edit() { nt_edit "$NT_CBMSG" "$(nt_settings_text)" "$(nt_settings_markup)" || :; }

# nt_settings_lang CODE: the language tap (R91c, R91e). A tap on the language already chosen only
# redraws. A new one is stored (flash is written only now), the message is edited in it, and the
# short confirmation goes out with the keyboard in it (not the greeting, which stays for a new
# keyboard after an upgrade), which is also marked as sent so R37h does not send it a second time.
# A code that is no shipped dictionary is ignored.
nt_settings_lang() {
    nt_answer "$NT_CB"
    nt_lang_code_ok "$1" || return 0
    if [ "$1" = "$NT_LANG" ]; then
        nt_settings_edit
        return 0
    fi
    nt_ls_set lang "$1" "$NT_LANG" || :
    nt_lang_load
    nt_settings_edit
    [ "$NT_LANG" != "$1" ] || nt_lang_confirm
}

# nt_settings_theme light|dark: the theme tap (R90, D327), built as the language tap is (nt_settings_lang): a
# new theme is stored, the Settings message is edited to it and a short confirmation goes out as a message,
# `✅ Theme: Dark` (R91e, D319). The pictures take the theme from the next answer on, and the keyboard does
# not change with it, so the confirmation carries none and, with no keyboard note to keep, a send that
# failed is not repeated. A write that failed gives no confirmation and one syslog entry; the message shows
# the theme that is stored. A tap on the chosen theme, or while presence is off, only redraws.
nt_settings_theme() {
    nt_answer "$NT_CB"
    if nt_presence_on && [ "$1" != "$(nt_theme)" ]; then
        if nt_ls_set theme "$1" light; then
            nt_settings_edit
            nt_send "$(nt_t theme.changed "$(nt_t "theme.$1")")" || :
            return 0
        fi
        lw_log "$NT_TAG" "theme not stored: the settings could not be written"
    fi
    nt_settings_edit
}

# nt_lang_confirm (R91e): the short confirmation with the keyboard of the new language. It is noted
# first (lang_note, in RAM, with the keyboard's fingerprint) so that a send that fails is repeated as
# the confirmation by nt_kb_tick and never as the greeting; a failed send is not an error here.
nt_lang_confirm() {
    nt_kb_sig_get
    printf '%s\n' "$NT_KB_SIG" >"$NT_RUN/lang_note"
    nt_greet "$(nt_t lang.changed)" || :
}

# nt_pa_one OPTION on|off: one presence alert; 1 when it could not be stored.
nt_pa_one() {
    _pv=0
    [ "$2" != on ] || _pv=1
    nt_ls_set "$1" "$_pv" 0
}

# nt_pa_set on|off: both presence alerts at once, as /presence alerts does (R85). The two writes share one
# wait for the state lock, LW_STATE_WAIT (10 s) in all, split so that the two portions sum to it (5 gives
# 2 and 3), so the bot stalls no longer than for one write; a portion is never 0, which `timeout` would
# read as no limit. Returns 1 when either was not stored (R85, R86h, D328).
nt_pa_set() {
    _pat=${LW_STATE_WAIT:-10}
    _pa1=$((_pat / 2))
    _pa2=$((_pat - _pa1))
    [ "$_pa1" -ge 1 ] || _pa1=1
    _pao=0
    LW_STATE_WAIT=$_pa1 nt_pa_one alert_arrived "$1" || _pao=1
    LW_STATE_WAIT=$_pa2 nt_pa_one alert_empty "$1" || _pao=1
    return "$_pao"
}

# nt_settings_tap: a tap in the Settings message, data "st:<what>:<value>". Every tap edits the
# message to the state that is true now, a changed or an unchanged one, so a tap on an old message
# shows the present state.
nt_settings_tap() {
    _stp=${NT_CBDATA#st:}
    case $_stp in
        lang:*)
            nt_settings_lang "${_stp#lang:}"
            return 0
            ;;
        theme:light | theme:dark)
            nt_settings_theme "${_stp#theme:}"
            return 0
            ;;
        2g:on | 2g:off) nt_2g_set "${_stp#2g:}" ;;
        arr:on | arr:off) ! nt_presence_on || nt_pa_one alert_arrived "${_stp#arr:}" ;;
        emp:on | emp:off) ! nt_presence_on || nt_pa_one alert_empty "${_stp#emp:}" ;;
    esac
    nt_answer "$NT_CB"
    nt_settings_edit
}

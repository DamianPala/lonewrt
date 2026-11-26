# The Settings message and the presence entry of the bot (SPEC R85, R90, R91c, R91e, D240, D253,
# D254). Sourced by /usr/sbin/lw-notify after notify.sh and lang.sh; POSIX sh for busybox ash.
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
    fi
    nt_markup "{\"inline_keyboard\":[$_sk]}"
}

# nt_settings_cmd: /settings and the keyboard button.
nt_settings_cmd() { nt_send "$(nt_settings_text)" "$(nt_settings_markup)"; }

# nt_settings_edit: the Settings message under the tapped button, in its new state.
nt_settings_edit() { nt_edit "$NT_CBMSG" "$(nt_settings_text)" "$(nt_settings_markup)" || :; }

# nt_settings_lang CODE: the language tap (R91c, R91e). A tap on the language already chosen only
# redraws. A new one is stored (flash is written only now), the message is edited in it, and the
# greeting goes out with the keyboard in it, which is also marked as sent so R37h does not send it
# a second time. A code that is no shipped dictionary is ignored.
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
    [ "$NT_LANG" != "$1" ] || nt_greet || :
}

# nt_pa_one OPTION on|off: one presence alert.
nt_pa_one() {
    _pv=0
    [ "$2" != on ] || _pv=1
    nt_ls_set "$1" "$_pv" 0 || :
}

# nt_pa_set on|off: both presence alerts at once, as /presence alerts does (R85).
nt_pa_set() {
    nt_pa_one alert_arrived "$1"
    nt_pa_one alert_empty "$1"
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
        2g:on | 2g:off) nt_2g_set "${_stp#2g:}" ;;
        arr:on | arr:off) ! nt_presence_on || nt_pa_one alert_arrived "${_stp#arr:}" ;;
        emp:on | emp:off) ! nt_presence_on || nt_pa_one alert_empty "${_stp#emp:}" ;;
    esac
    nt_answer "$NT_CB"
    nt_settings_edit
}

# nt_presence_cmd ARG1 ARG2: /presence and the keyboard button (R84a, R85). Presence off: the text of
# where to turn it on and nothing else, whatever the arguments. On: "alerts on|off" turns both
# presence alerts; the views of days and months are not in this build and give one line.
nt_presence_cmd() {
    if ! nt_presence_on; then
        nt_send "$(nt_t pres.off)"
        return 0
    fi
    if [ "$1" = alerts ]; then
        case $2 in
            on | off)
                nt_pa_set "$2"
                nt_send "$(nt_t "pres.alerts.$2" "$(nt_t alerts.l.arr)" "$(nt_t alerts.l.emp)")"
                return 0
                ;;
        esac
    fi
    nt_send "$(nt_t pres.placeholder)"
}

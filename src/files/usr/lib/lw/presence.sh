# The presence answers of the bot (SPEC R85, R85f, R86 to R86h, R90a, D226 to D235, D251, D263): the month
# photo with its stays, Hours, one day, the CSV files, the alert messages and the list of home devices.
# Sourced by /usr/sbin/lw-notify after settings.sh. POSIX sh for busybox ash; every name has the nt_pres_
# or nt_hd_ prefix. The data come from `lw-presence` (the recorder); this file only asks, words and draws.
# shellcheck disable=SC2034,SC2153,SC2154,SC2086  # NT_* are set by notify.sh and /usr/sbin/lw-notify;
# the word lists of the dictionary are split on purpose
#
# One answer is one `lw-presence query multi` (or `day`, or `csv`) call. The recorder keeps its class table
# in a cache that a write to flash or a class change makes again, about 30 s on the router; the bot never
# waits for that (R86): `lw-presence ready` tells, and the answer then is one line, "being prepared".
# The Year view (R86i) is the same call with `calendar:YM:12` and the stays of 366 days.
# Pictures: bot.awk and pic.awk (usr/share/lw/presence) make a colour PNM that `cjpeg` packs, in RAM, deleted
# after the upload; the words of the labels come from the chat's dictionary, and a letter the glyph atlas
# lacks gives the English labels (R86f, D313).

NT_PR_BIN=${LW_NOTIFY_PRESENCE:-/usr/sbin/lw-presence}
NT_PR_LIB=${LW_NOTIFY_PRESENCE_LIB:-/usr/share/lw/presence}
# where the recorder keeps its events, for the quick look before a pass forks anything (R85c)
NT_PR_FLASH=${LW_PRESENCE_FLASH:-/etc/lw-presence}
# and its files in RAM (the marker of a failed class table build)
NT_PR_RUN=${LW_PRESENCE_RUN:-/tmp/lw-presence}
# R37: an answer within 30 s; a read that takes longer is given up
NT_PR_LIMIT=${LW_NOTIFY_PR_LIMIT:-25}
# alerts sent in one pass; the rest wait for the next one
NT_PR_ALERTS=3
# R90a: seconds a list of home devices stands, devices in it
NT_HD_TTL=${LW_NOTIFY_HD_TTL:-600}
NT_HD_MAX=12
NT_HD_LIST=$NT_RUN/hd_list
NT_TAB=$(printf '\t')

# nt_pres_reset: the words and today are read again (the chat's language may have changed).
nt_pres_reset() { NT_PR_LOADED=; }

# nt_pres_load: the lists of words of the dictionary and today's date, once per answer.
nt_pres_load() {
    [ -z "$NT_PR_LOADED" ] || return 0
    NT_PR_MON=$(nt_t time.months)
    NT_PR_ONG=$(nt_traw pres.ongoing)
    NT_PR_MFULL=$(nt_t time.monthfull)
    NT_PR_MIN=$(nt_t time.monthin)
    NT_PR_WD=$(nt_t time.wdays)
    NT_PR_TODAY=$(date -d "@$(nt_wall)" +%Y-%m-%d)
    NT_PR_LOADED=1
}

# nt_pres_nth N WORD...: the Nth word.
nt_pres_nth() {
    _pn=$1
    shift
    eval "printf '%s' \"\${$_pn}\""
}

# nt_pres_dm DATE: "5 Nov" from "YYYY-MM-DD" (a time after it is ignored); nt_pres_dmy adds the year.
nt_pres_dm() {
    _pd=${1%% *}
    _pdm=${_pd#*-}
    _pdm=${_pdm%%-*}
    _pd=${_pd##*-}
    printf '%s %s' "${_pd#0}" "$(nt_pres_nth "${_pdm#0}" $NT_PR_MON)"
}
nt_pres_dmy() { printf '%s %s' "$(nt_pres_dm "$1")" "${1%%-*}"; }

# nt_pres_ymname YYYY-MM full|in: the name of the month for a button and for a sentence ("in
# November"), with the year when it is not this year's.
nt_pres_ymname() {
    _py=${1%%-*}
    _pym=${1#*-}
    if [ "$2" = in ]; then
        nt_pres_nth "${_pym#0}" $NT_PR_MIN
    else
        nt_pres_nth "${_pym#0}" $NT_PR_MFULL
    fi
    [ "$_py" = "${NT_PR_TODAY%%-*}" ] || printf ' %s' "$_py"
}

# nt_pq ARGS: one read of the recorder, within the limit.
nt_pq() { timeout "$NT_PR_LIMIT" "$NT_PR_BIN" query "$@" 2>/dev/null; }

# nt_pres_awk MODE ARGS: bot.awk with the month names, the "ongoing" text and the limits (D234).
nt_pres_awk() {
    _pam=$1
    shift
    awk -f "$NT_PR_LIB/bot.awk" -v mode="$_pam" -v mon="$NT_PR_MON" -v ong="$NT_PR_ONG" -v max=3 -v dmax=5 "$@"
}

# nt_pres_log_failed (R83i): one syslog line per failed build, not one per answer. The recorder numbers
# its failed builds (`cache.failid`); the last id logged stays next to it, in the recorder's RAM and out of
# the bot's scratch files, so a restart of the service does not log the same failure again.
nt_pres_log_failed() {
    _plk=$(cat "$NT_PR_RUN/cache.failid" 2>/dev/null) || _plk=
    : "${_plk:=unknown}"
    [ "$_plk" != "$(cat "$NT_PR_RUN/cache.failid.logged" 2>/dev/null)" ] || return 0
    lw_log "$NT_TAG" "presence data not shown: the class table could not be built"
    printf '%s\n' "$_plk" >"$NT_PR_RUN/cache.failid.logged"
}

# nt_pres_gate: the answer can be given now: the clock is right and the recorder's cache is ready. Not
# yet: a tap gets a pop-up and a command one line, nothing else (R86). Returns 1 then. `ready` exits 2
# when the cache build failed: that answer says the data cannot be read, not "being prepared". It exits
# 3 while the previous cache answers after a class change: that is ready, the views come from the old
# cache and say nothing about it (R83j).
nt_pres_gate() {
    _pgr=0
    if nt_clock_ok; then timeout 5 "$NT_PR_BIN" ready >/dev/null 2>&1 || _pgr=$?; else _pgr=1; fi
    case $_pgr in 0 | 3) return 0 ;; esac
    _pgt=$(nt_t pres.wait)
    if [ "$_pgr" = 2 ]; then
        # the build of the class table failed (not "still being made"): say so (R83i)
        _pgt=$(nt_t pres.unreadable)
        nt_pres_log_failed
    fi
    if [ -n "$NT_CB" ]; then
        nt_answer "$NT_CB" "&text=$(nt_urlencode "$_pgt")"
    else
        nt_send "$_pgt"
    fi
    return 1
}

# nt_pres_clean: the files of the answer in RAM
nt_pres_clean() { rm -f "$NT_RUN/pres.$$".* "$NT_RUN/pres.$$"; }

# nt_pres_lg KIND: the LG lines of a picture's legend (the words of pres.lg.*, D313), in the current language.
nt_pres_lg() {
    case $1 in
        cal | year) printf 'LG stay %s\nLG visit %s\nLG empty %s\n' "$(nt_t pres.lg.stay)" "$(nt_t pres.lg.visit)" \
            "$(nt_t pres.lg.empty)" ;;
        hours) printf 'LG nobody %s\nLG some %s\n' "$(nt_t pres.lg.nobody)" "$(nt_t pres.lg.some)" ;;
        *) printf 'LG notin %s\nLG some %s\n' "$(nt_t pres.lg.notin)" "$(nt_t pres.lg.some)" ;;
    esac
    printf 'LG nodata %s\n' "$(nt_t pres.lg.nodata)"
}

# nt_pres_labels own|en KIND: the MON, MONF, WD and LG lines of a picture, in the chat's language or in
# English.
nt_pres_labels() {
    if [ "$1" = en ]; then
        printf 'MON %s\nMONF %s\nWD %s\n' "$( NT_LANG=en; nt_t time.months )" "$( NT_LANG=en; nt_t time.monthfull )" \
            "$( NT_LANG=en; nt_t time.wdays )"
        ( NT_LANG=en; nt_pres_lg "$2" )
    else
        printf 'MON %s\nMONF %s\nWD %s\n' "$NT_PR_MON" "$NT_PR_MFULL" "$NT_PR_WD"
        nt_pres_lg "$2"
    fi
}

# nt_pres_spec own|en KIND BODYFILE: the input of pic.awk in $NT_RUN/pres.$$.spec. The labels are one
# line each after the dictionary lookup (nt_t turns a \n of the dictionary into a line break, which would
# split a record): a label with a line break or with no word at all fails, and the caller takes it as a language
# that cannot be drawn (R86f).
nt_pres_spec() {
    nt_pres_labels "$1" "$2" >"$NT_RUN/pres.$$.lab"
    _psn=7
    case $2 in cal | year) ;; *) _psn=6 ;; esac
    [ "$(wc -l <"$NT_RUN/pres.$$.lab" | tr -d ' ')" = "$_psn" ] || return 1
    # the fields the way pic.awk reads them (blanks between words, any number of them)
    awk '$1 == "MON" || $1 == "MONF" { if (NF != 13) bad = 1; next }
        $1 == "WD" { if (NF != 8) bad = 1; next }
        $1 == "LG" { if (NF < 3) bad = 1; next }
        { bad = 1 }
        END { exit bad }' "$NT_RUN/pres.$$.lab" || return 1
    { printf 'KIND %s\n' "$2"; cat "$NT_RUN/pres.$$.lab"; cat "$3"; } >"$NT_RUN/pres.$$.spec"
}

# nt_pres_image KIND BODYFILE: the picture in NT_IMG (a JPEG in RAM); fails, leaving no file, when it
# cannot be made. The labels check comes first (exit 3: a letter the atlas lacks, or labels that are not
# one line each: the English ones, R86f).
nt_pres_image() {
    NT_IMG=$NT_RUN/pres.$$.jpg
    rm -f "$NT_IMG"
    command -v cjpeg >/dev/null 2>&1 || return 1
    _pit=$(nt_theme)
    for _pil in own en; do
        nt_pres_spec "$_pil" "$1" "$2" || continue
        _pir=0
        awk -f "$NT_PR_LIB/pic.awk" -v atlas="$NT_PR_LIB/glyphs.txt" -v theme="$_pit" -v check=1 \
            <"$NT_RUN/pres.$$.spec" >/dev/null 2>&1 || _pir=$?
        [ "$_pir" != 3 ] || continue
        [ "$_pir" = 0 ] || return 1
        awk -f "$NT_PR_LIB/pic.awk" -v atlas="$NT_PR_LIB/glyphs.txt" -v theme="$_pit" <"$NT_RUN/pres.$$.spec" |
            cjpeg -quality 90 -outfile "$NT_IMG" >/dev/null 2>&1
        if [ -s "$NT_IMG" ]; then return 0; fi
        rm -f "$NT_IMG"
        return 1
    done
    return 1
}

# nt_pres_deliver KIND BODYFILE CAPTION BUTTONS (R86f): the answer as a photo, with the buttons (a JSON
# object or empty); a picture that cannot be made, a caption over the limit or a photo Telegram refuses
# send the caption as text and leave one ASCII line in the log. A photo that failed on the network or at
# Telegram is no different (D312: the presence answer is not lost in silence); the line says whether the
# text went out. The text is not queued or repeated, so it returns what nt_send returns.
nt_pres_deliver() {
    _pvc=$(nt_resolve "$3")
    _pvm=
    [ -z "$4" ] || _pvm=$(nt_markup "$4")
    _pvw=
    if [ "${#_pvc}" -gt "$NT_CAPTION_MAX" ]; then
        _pvw="the caption is too long"
    elif ! nt_pres_image "$1" "$2"; then
        _pvw="no picture could be made"
    else
        _pvr=0
        nt_photo "$NT_IMG" image/jpeg "$_pvc" "$4" presence.jpg || _pvr=$?
        rm -f "$NT_IMG"
        [ "$_pvr" = 0 ] && return 0
        if [ "$_pvr" = 1 ]; then
            _pvw="the upload failed"
        else
            _pvw="Telegram refused it (HTTP 400)"
        fi
    fi
    # the line says what happened to the text, so it is written after the try (D312)
    _pvs=0
    nt_send "$_pvc" "$_pvm" || _pvs=$?
    if [ "$_pvs" = 0 ]; then
        lw_log "$NT_TAG" "presence photo not sent: $_pvw, sent as text"
    else
        lw_log "$NT_TAG" "presence photo not sent: $_pvw, the text failed too"
    fi
    return "$_pvs"
}

# --- the month (R86, R86a, R86b) -----------------------------------------------------------------

# nt_pres_heading: the heading of the month caption from the M line facts _pmn nights, _pms stays, _pmh
# has data of the month _pm.
nt_pres_heading() {
    if [ "$_pmh" = 0 ]; then
        nt_h "$(nt_t pres.head.nodata "$(nt_pres_ymname "$_pm" full)")"
    elif [ "$_pms" = 0 ]; then
        nt_h "$(nt_t pres.head.none "$(nt_pres_ymname "$_pm" in)")"
    else
        nt_h "$(nt_t pres.head.some "$(nt_plural "$_pmn" pres.nights.one pres.nights.few pres.nights.many)" \
            "$(nt_pres_ymname "$_pm" in)" "$(nt_plural "$_pms" pres.stays.one pres.stays.few pres.stays.many)")"
    fi
}

# nt_pres_more COUNT: ", +2 more" for a list that was cut; nothing for none
nt_pres_more() {
    [ "$1" -gt 0 ] || return 0
    printf ', %s' "$(nt_t pres.more "$1")"
}

# nt_pres_block FILE: the stays of FILE (range, nights, devices, tab separated) as two lines each, the
# range in bold and the counts under it, no <pre> block that a phone would wrap mid-column (R86a, D322).
# Both lines are dictionary text, so they are escaped before the tags go around them (R37g).
nt_pres_block() {
    while IFS=$NT_TAB read -r _pa1 _pa2 _pa3; do
        printf '<b>%s</b>\n%s\n' "$(nt_h "$_pa1")" "$(nt_h "$(nt_t pres.stay.counts \
            "$(nt_plural "$_pa2" pres.nights.one pres.nights.few pres.nights.many)" \
            "$(nt_plural "$_pa3" pres.devices.one pres.devices.few pres.devices.many)")")"
    done <"$1"
}

# nt_pres_month_buttons: the inline buttons of a month: the older month, the newer one (only in a past
# month), Hours and CSV (R86, R86b).
nt_pres_month_buttons() {
    _pbr=
    [ "$_pmp" = - ] || _pbr="$(nt_btn "$(nt_t pres.b.prev "$(nt_pres_ymname "$_pmp" full)")" "pr:m:$_pmp"),"
    [ "$_pmx" = - ] || _pbr="$_pbr$(nt_btn "$(nt_t pres.b.next "$(nt_pres_ymname "$_pmx" full)")" "pr:m:$_pmx"),"
    # R86i: Year has a row of its own, so that the four buttons of a past month keep their width
    printf '{"inline_keyboard":[[%s%s,%s],[%s]]}' "$_pbr" "$(nt_btn "$(nt_t pres.b.hours)" pr:h)" \
        "$(nt_btn "$(nt_t pres.b.csv)" pr:csv)" "$(nt_btn "$(nt_t pres.b.year)" pr:y)"
}

# nt_pres_lists: the rest of a month or year caption in _pmc, from the facts the awk printed: the stays
# (two lines each), "+n more stays (CSV)", an empty line when more follows, then the short visits, the
# no-data line and the hint (R86a, D234, D322)
nt_pres_lists() {
    _plr=
    [ -z "$_pvl" ] || _plr="$_plr
$(nt_h "$(nt_t pres.visits "$_pvl$(nt_pres_more "${_pvm:-0}")")")"
    [ -z "$_pgl" ] || _plr="$_plr
$(nt_h "$(nt_t pres.nd "$_pgl$(nt_pres_more "${_pgm:-0}")")")"
    [ -z "$_pmd" ] || _plr="$_plr
$(nt_h "$(nt_t pres.hint.day "$_pmd")")"
    if [ -s "$_pb.st" ]; then
        _pmc="$_pmc
$(nt_pres_block "$_pb.st")"
        [ "${_pmm:-0}" = 0 ] || _pmc="$_pmc
$(nt_h "$(nt_plural "$_pmm" pres.stays.more.one pres.stays.more.few pres.stays.more.many)")"
        [ -z "$_plr" ] || _pmc="$_pmc
"
    fi
    _pmc="$_pmc$_plr"
}

# nt_pres_month [YYYY-MM] (R86): the answer for the month, the present one by default. A tap on a
# month without data (R86b) gets a pop-up and nothing else.
nt_pres_month() {
    _pm=${1:-}
    nt_pres_load
    [ -n "$_pm" ] || _pm=${NT_PR_TODAY%-??}
    _pb=$NT_RUN/pres.$$
    if ! nt_pq multi "calendar:$_pm" "stays:$_pm" gaps >"$_pb.q" ||
        ! nt_pres_awk month -v ym="$_pm" -v out="$_pb" <"$_pb.q" >"$_pb.s"; then
        nt_pres_clean
        # a tap gets the pop-up, as at the gate, so its spinner stops
        if [ -n "$NT_CB" ]; then
            nt_answer "$NT_CB" "&text=$(nt_urlencode "$(nt_t pres.wait)")"
        else
            nt_send "$(nt_t pres.wait)"
        fi
        return 0
    fi
    {
        read -r _pmn
        read -r _pms
        read -r _pmh
        read -r _pmp
        read -r _pmx
        read -r _pmm
        read -r _pvl
        read -r _pvm
        read -r _pgl
        read -r _pgm
        read -r _pmd
    } <"$_pb.s"
    if [ -n "$NT_CB" ]; then
        # R86i: "This month" (a second argument) shows the month now even before its first sample, as the
        # command does; only a dated button gets the pop-up
        if [ "${_pmh:-0}" = 0 ] && [ -z "${2:-}" ]; then
            nt_answer "$NT_CB" "&text=$(nt_urlencode "$(nt_t pres.pop.nodata "$(nt_pres_ymname "$_pm" full)")")"
            nt_pres_clean
            return 0
        fi
        nt_answer "$NT_CB"
    fi
    _pmc=$(nt_pres_heading)
    nt_pres_lists
    { printf 'CAL %s %s\n' "$_pm" "$NT_PR_TODAY"; cat "$_pb.d"; } >"$_pb.body"
    nt_pres_deliver cal "$_pb.body" "$_pmc" "$(nt_pres_month_buttons)" || :
    nt_pres_clean
}

# --- the year (R86i) -----------------------------------------------------------------------------

# nt_pres_year_start: the first of the 12 months that end with the current one, YYYY-MM
nt_pres_year_start() {
    _pys=${NT_PR_TODAY%%-*}
    _pyk=${NT_PR_TODAY#*-}
    _pyk=${_pyk%%-*}
    _pyk=$((${_pyk#0} - 11))
    if [ "$_pyk" -lt 1 ]; then
        _pyk=$((_pyk + 12))
        _pys=$((_pys - 1))
    fi
    printf '%04d-%02d' "$_pys" "$_pyk"
}

# nt_pres_year_buttons: back to the current month, Hours and CSV
nt_pres_year_buttons() {
    printf '{"inline_keyboard":[[%s,%s,%s]]}' "$(nt_btn "$(nt_t pres.b.cur)" pr:m:now)" \
        "$(nt_btn "$(nt_t pres.b.hours)" pr:h)" "$(nt_btn "$(nt_t pres.b.csv)" pr:csv)"
}

# nt_pres_year (R86i): the picture of the last 12 months and its caption, from one `multi` read like the
# month's. A year with no sample is a pop-up for a tap and a line for a command, nothing else.
nt_pres_year() {
    nt_pres_load
    _pb=$NT_RUN/pres.$$
    _pyf=$(nt_pres_year_start)
    if ! nt_pq multi "calendar:$_pyf:12" stays:366 gaps >"$_pb.q" ||
        ! nt_pres_awk year -v out="$_pb" <"$_pb.q" >"$_pb.s"; then
        nt_pres_clean
        if [ -n "$NT_CB" ]; then
            nt_answer "$NT_CB" "&text=$(nt_urlencode "$(nt_t pres.wait)")"
        else
            nt_send "$(nt_t pres.wait)"
        fi
        return 0
    fi
    {
        read -r _pmn
        read -r _pms
        read -r _pmh
        read -r _pmm
        read -r _pvl
        read -r _pvm
        read -r _pgl
        read -r _pgm
        read -r _pmd
    } <"$_pb.s"
    if [ "${_pmh:-0}" = 0 ]; then
        if [ -n "$NT_CB" ]; then
            nt_answer "$NT_CB" "&text=$(nt_urlencode "$(nt_t pres.pop.nodata "$(nt_t pres.year.full)")")"
        else
            nt_send "$(nt_t pres.nodata "$(nt_t pres.year.full)")"
        fi
        nt_pres_clean
        return 0
    fi
    [ -z "$NT_CB" ] || nt_answer "$NT_CB"
    # the heading is the month's, with the last 12 months where the month's has its name (R86a)
    if [ "${_pms:-0}" = 0 ]; then
        _pmc=$(nt_h "$(nt_t pres.head.none "$(nt_t pres.year.in)")")
    else
        _pmc=$(nt_h "$(nt_t pres.head.some "$(nt_plural "$_pmn" pres.nights.one pres.nights.few pres.nights.many)" \
            "$(nt_t pres.year.in)" "$(nt_plural "$_pms" pres.stays.one pres.stays.few pres.stays.many)")")
    fi
    nt_pres_lists
    { printf 'YEAR %s %s\n' "$_pyf" "$NT_PR_TODAY"; cat "$_pb.d"; } >"$_pb.body"
    nt_pres_deliver year "$_pb.body" "$_pmc" "$(nt_pres_year_buttons)" || :
    nt_pres_clean
}

# --- Hours (R86c) --------------------------------------------------------------------------------

nt_pres_hours() {
    nt_pres_load
    _pb=$NT_RUN/pres.$$
    if ! nt_pq multi hours:30 gaps now >"$_pb.q" ||
        ! nt_pres_awk hours -v out="$_pb" <"$_pb.q" >"$_pb.s"; then
        nt_pres_clean
        nt_send "$(nt_t pres.wait)"
        return 0
    fi
    {
        read -r _pf1
        read -r _pf2
        read -r _pgl
        read -r _pgm
        read -r _pst
        read -r _psi
        read -r _pne
    } <"$_pb.s"
    _phc=$(nt_t pres.hours.head "$_pf1" "$_pf2")
    case $_pst in
        someone) _phc="$_phc
$(nt_t pres.now.some "$(nt_when "$_psi")")" ;;
        empty) [ -z "$_psi" ] || _phc="$_phc
$(nt_t pres.now.empty "$(nt_when "$_psi")")" ;;
        nodata) case $_pne in '' | 0 | *[!0-9]*) ;; *) _phc="$_phc
$(nt_t pres.now.nodata "$(nt_when "$(nt_local "$_pne")")")" ;; esac ;;
    esac
    [ -z "$_pgl" ] || _phc="$_phc
$(nt_t pres.nd "$_pgl$(nt_pres_more "${_pgm:-0}")")"
    nt_pres_deliver hours "$_pb.h" "$_phc" "" || :
    nt_pres_clean
}

# --- one day (R86d, R86h) ------------------------------------------------------------------------

# nt_pres_day_arg ARG: "7.11" or "7.11.2026" as the date in NT_PD_DATE (YYYY-MM-DD); a day without a year
# is the latest such day that is not in the future. Fails for anything else, an impossible date included.
nt_pres_day_arg() {
    _pdx=$(printf '%s\n' "$1" |
        sed -n 's/^\([0-9]\{1,2\}\)\.\([0-9]\{1,2\}\)\(\.\([0-9]\{4\}\)\)\{0,1\}$/\1 \2 \4/p')
    [ -n "$_pdx" ] || return 1
    set -- $_pdx
    NT_PD_DATE=$(awk -v d="$1" -v m="$2" -v y="${3:-}" -v today="$NT_PR_TODAY" '
        function dim(y, m) {
            if (m == 2) return (y % 4 == 0 && (y % 100 != 0 || y % 400 == 0)) ? 29 : 28
            return (m == 4 || m == 6 || m == 9 || m == 11) ? 30 : 31
        }
        function ds(y, m, d) { return sprintf("%04d-%02d-%02d", y, m, d) }
        BEGIN {
            d += 0; m += 0
            if (m < 1 || m > 12 || d < 1) exit 1
            if (y != "") {
                if (y < 1970 || d > dim(y, m)) exit 1
                print ds(y, m, d); exit 0
            }
            for (y = substr(today, 1, 4) + 0; y > 1969 && y > substr(today, 1, 4) - 9; y--)
                if (d <= dim(y, m) && ds(y, m, d) <= today) { print ds(y, m, d); exit 0 }
            exit 1
        }') || return 1
}

# nt_pres_day DATE: the picture of one day and its caption
nt_pres_day() {
    nt_pres_load
    _pb=$NT_RUN/pres.$$
    if ! nt_pq day "$1" >"$_pb.q" ||
        ! nt_pres_awk day -v out="$_pb" -v unk="$(nt_traw dev.unknown)" -v dup="$(nt_traw pres.dupname)" \
            -v flat="$(nt_t pres.flat)" <"$_pb.q" >"$_pb.s"; then
        nt_pres_clean
        nt_send "$(nt_t pres.wait)"
        return 0
    fi
    {
        read -r _pds
        read -r _pd1
        read -r _pd2
        read -r _pdk
        read -r _pdp
        read -r _pdn
        read -r _pdo
    } <"$_pb.s"
    if [ "${_pdn:-0}" = 0 ]; then
        nt_send "$(nt_t pres.nodata "$(nt_pres_dmy "$1")")"
        nt_pres_clean
        return 0
    fi
    _pdw=$(date -d "$1 12:00:00" +%u)
    _pdt="$(nt_pres_nth "$_pdw" $NT_PR_WD) $(nt_pres_dm "$1")"
    [ "${1%%-*}" = "${NT_PR_TODAY%%-*}" ] || _pdt="$_pdt ${1%%-*}"
    case $_pds in
        stay) _pdv=$(nt_t pres.day.stay "$_pd1" "${_pd2:-$(nt_t pres.now)}") ;;
        visit) _pdv=$(nt_t pres.day.visit) ;;
        empty) _pdv=$(nt_t pres.day.empty) ;;
        *) _pdv=$(nt_t pres.day.nodata) ;;
    esac
    _pdc="$(nt_t pres.day.head "$_pdt" "$_pdv")"
    [ "${_pdp:-0}" = 0 ] || _pdc="$_pdc
$(nt_plural "$_pdp" pres.day.night.one pres.day.night.few pres.day.night.many)"
    _pdc="$_pdc
$(nt_pres_rownames "$_pb.n")"
    [ "${_pdo:-0}" = 0 ] || _pdc="$_pdc
$(nt_plural "$_pdo" pres.more.dev.one pres.more.dev.few pres.more.dev.many)"
    nt_pres_deliver day "$_pb.r" "$_pdc" "" || :
    nt_pres_clean
}

# nt_pres_rownames FILE: "1 Whole flat · 2 iPhone 13 ·...", the names of FILE one per line, as HTML text
nt_pres_rownames() {
    _prn=0
    _prs=
    _prp=$(nt_t pres.sep)
    while IFS= read -r _prl; do
        _prn=$((_prn + 1))
        _prs="$_prs${_prs:+ $_prp }$_prn $(nt_hd "$_prl")"
    done <"$1"
    printf '%s' "$_prs"
}

# --- the command and the taps (R86, R86b, R86h, R85) ---------------------------------------------

# nt_presence_cmd ARG1 ARG2: /presence and the keyboard button. Presence off: the text of where to turn
# it on and nothing else, whatever the arguments. On: no argument is the month, "alerts on|off" turns
# both presence alerts, a day is its picture; anything else gets the hint (R86h).
nt_presence_cmd() {
    nt_pres_reset
    if ! nt_presence_on; then
        nt_send "$(nt_t pres.off)"
        return 0
    fi
    case $1 in
        '')
            ! nt_pres_gate || nt_pres_month
            return 0
            ;;
        alerts)
            case $2 in
                on | off)
                    # a write that failed is not reported as done, and no state line is shown: a staged value
                    # must not pass for a stored one (D328)
                    if nt_pa_set "$2"; then
                        nt_send "$(nt_t "pres.alerts.$2" "$(nt_t alerts.l.arr)" "$(nt_t alerts.l.emp)")"
                    else
                        nt_send "$(nt_t pres.alerts.fail)"
                    fi
                    return 0
                    ;;
            esac
            ;;
        *)
            nt_pres_load
            if nt_pres_day_arg "$1"; then
                ! nt_pres_gate || nt_pres_day "$NT_PD_DATE"
                return 0
            fi
            ;;
    esac
    nt_send "$(nt_t pres.hint)"
}

# nt_pres_tap: a tap on a button "pr:..." of a presence answer: "m:YYYY-MM" a month, "m:now" the current
# one, "y" the last 12 months (R86i), "h" Hours, "csv".
# The old message stays as it is, the answer is a new one (R86b).
nt_pres_tap() {
    nt_pres_reset
    if ! nt_presence_on; then
        nt_answer "$NT_CB" "&show_alert=true&text=$(nt_urlencode "$(nt_t pres.off)")"
        return 0
    fi
    case $NT_CBDATA in
        pr:m:[0-9][0-9][0-9][0-9]-[01][0-9])
            ! nt_pres_gate || nt_pres_month "${NT_CBDATA#pr:m:}"
            ;;
        # R86i: the month now, whatever month the tapped message showed; the year ending with it
        pr:m:now) ! nt_pres_gate || nt_pres_month "" now ;;
        pr:y) ! nt_pres_gate || nt_pres_year ;;
        pr:h)
            if nt_pres_gate; then
                nt_answer "$NT_CB"
                nt_pres_hours
            fi
            ;;
        pr:csv)
            if nt_pres_gate; then
                nt_answer "$NT_CB"
                nt_pres_csv
            fi
            ;;
        *) nt_answer "$NT_CB" ;;
    esac
}

# --- the CSV files (R86e) ------------------------------------------------------------------------

# nt_pres_csv_cut KIND FILE WORDKEY: the note "Hours from 3 Jan 2026." for a file the recorder cut to its
# size limit, from its F line; nothing for a whole one.
nt_pres_csv_cut() {
    read -r _pcf _pck _pcb _pcd _pct <"$2" || return 0
    [ "${_pct:-0}" = 1 ] || return 0
    nt_t "$3" "$(nt_pres_dmy "$_pcd")"
}

nt_pres_csv() {
    nt_pres_load
    _pb=$NT_RUN/pres.$$
    if ! timeout "$NT_PR_LIMIT" "$NT_PR_BIN" query csv stays "$_pb.stays.csv" >"$_pb.f1" 2>/dev/null ||
        ! timeout "$NT_PR_LIMIT" "$NT_PR_BIN" query csv hours "$_pb.hours.csv" >"$_pb.f2" 2>/dev/null; then
        nt_pres_clean
        nt_send "$(nt_t pres.csv.fail)" || :
        return 0
    fi
    _pcn=$(nt_pres_csv_cut stays "$_pb.f1" pres.csv.from.stays)
    _pch=$(nt_pres_csv_cut hours "$_pb.f2" pres.csv.from.hours)
    if [ -n "$_pcn$_pch" ]; then
        _pcc=$(nt_t pres.csv.cut "$_pcn${_pcn:+${_pch:+ }}$_pch")
    else
        _pcc=$(nt_t pres.csv.cap)
    fi
    _pcr=0
    nt_document "$_pb.stays.csv" presence-stays.csv text/csv "" || _pcr=$?
    [ "$_pcr" != 0 ] || nt_document "$_pb.hours.csv" presence-hours.csv text/csv "$_pcc" || _pcr=$?
    nt_pres_clean
    [ "$_pcr" = 0 ] && return 0
    # D312: the answer to the tap says so and the log keeps the outcome (no name, no token); the status
    # stays 0 as before, an answer to a tap is not repeated
    if nt_send "$(nt_t pres.csv.fail)"; then
        lw_log "$NT_TAG" "presence csv not sent: the upload failed, an error text was sent"
    else
        lw_log "$NT_TAG" "presence csv not sent: the upload failed, the error text failed too"
    fi
    return 0
}

# --- the alerts (R85, R85a to R85f) --------------------------------------------------------------

# nt_pres_when EPOCH: when, as the alert says it: NT_PW_TIME "15:05" and NT_PW_DAY empty for today, else
# "yesterday" or "9 Nov" (R85b: the day is named when it is not today). Without a right clock the date.
nt_pres_when() {
    _pwl=$(nt_local "$1")
    NT_PW_TIME=${_pwl#* }
    NT_PW_DAY=
    _pwd=${_pwl% *}
    if nt_clock_ok; then
        [ "$_pwd" != "$NT_PR_TODAY" ] || return 0
        if [ "$_pwd" = "$(date -d "@$(($(nt_wall) - 86400))" +%Y-%m-%d)" ]; then
            NT_PW_DAY=$(nt_t time.yesterday)
            return 0
        fi
    fi
    NT_PW_DAY=$(nt_pres_dm "$_pwd")
}

# nt_pres_devname MAC: the name of a device for an alert (R83d), as HTML text; the recorder's list of
# devices has it. Fails when the recorder cannot answer now.
nt_pres_devname() {
    _pvn=$(nt_pq classes 0 | awk -F'\t' -v m="$1" '$1 == "V" && $2 == m { print $3; exit }') || return 1
    case $_pvn in
        'Unknown device (…'*) _pvn=$(nt_t dev.unknown "${1#??:??:??:??:}") ;;
        '') _pvn=$(nt_t dev.unknown "${1#??:??:??:??:}") ;;
    esac
    nt_hd "$_pvn"
}

# nt_pres_alert_text TYPE F1 F2 F3: the message of an event from its frozen facts (R85f); fails when a
# fact needs the recorder and it is not ready, so the event waits for the next pass.
nt_pres_alert_text() {
    case $1 in
        arrived)
            nt_pres_when "$2"
            _pas=$NT_PW_TIME
            [ -z "$NT_PW_DAY" ] || _pas="$NT_PW_DAY $NT_PW_TIME"
            _paa=
            if [ "$4" != - ]; then
                # 3 is the previous cache answering after a class change (R83j): the name is there
                _par=0
                timeout 5 "$NT_PR_BIN" ready >/dev/null 2>&1 || _par=$?
                case $_par in 0 | 3) ;; *) return 1 ;; esac
                _pan=$(nt_pres_devname "$4") || return 1
                _paa=$(nt_t pres.al.active "$_pan")
            fi
            nt_plural "$3" pres.al.arr.one pres.al.arr.few pres.al.arr.many "$_pas" "$_paa"
            ;;
        empty)
            nt_pres_when "$2"
            if [ -z "$NT_PW_DAY" ]; then
                nt_t pres.al.emp.at "$NT_PW_TIME"
            else
                nt_t pres.al.emp.day "$NT_PW_DAY" "$NT_PW_TIME"
            fi
            ;;
        *) return 1 ;;
    esac
}

# nt_pres_tick (R85c): the events the recorder holds are sent, each once, each with the facts it froze;
# the recorder is told after the send (`event-sent KEY`), so a restart sends no event twice and a
# failed send is tried again. At most NT_PR_ALERTS per pass. Returns 1 when Telegram could not be
# reached, like nt_flush. With nothing waiting (sent events stay in the file for days) it forks only
# the grep.
nt_pres_tick() {
    grep -q "${NT_TAB}pending${NT_TAB}" "$NT_PR_FLASH/events" 2>/dev/null || return 0
    nt_presence_on || return 0
    nt_pres_reset
    nt_pres_load
    _pen=0
    _pel=$(timeout 10 "$NT_PR_BIN" events 2>/dev/null </dev/null) || return 0
    [ -n "$_pel" ] || return 0
    # read on fd 3: the commands of the loop must not eat the rest of the events from stdin
    while IFS=$NT_TAB read -r _pek _pet _pec _pes _pe1 _pe2 _pe3 <&3; do
        [ -n "$_pek" ] && [ "$_pes" = pending ] || continue
        [ "$_pen" -lt "$NT_PR_ALERTS" ] || break
        # a message the owner has turned off since the event came is dropped, not kept for later (R85e)
        if ! nt_pa_on "$_pet"; then
            timeout 10 "$NT_PR_BIN" event-sent "$_pek" || :
            continue
        fi
        # a fact that needs the recorder's cache waits for the next pass, and the events behind it with it,
        # so the messages keep the order of the events
        _pex=$(nt_pres_alert_text "$_pet" "$_pe1" "$_pe2" "$_pe3") || break
        _pen=$((_pen + 1))
        _per=0
        nt_send "$_pex" || _per=$?
        [ "$_per" != 1 ] || return 1
        [ "$_per" = 0 ] || lw_log "$NT_TAG" "Telegram rejected a presence alert (HTTP 400), not sent again"
        timeout 10 "$NT_PR_BIN" event-sent "$_pek" || :
    done 3<<EVENTS
$_pel
EVENTS
    return 0
}

# --- the list of home devices (R90a, D258) -------------------------------------------------------

# nt_hd_stext SETTING CLASS: what the list shows: Auto (home), Auto (guest), Home or Guest
nt_hd_stext() {
    case $1 in
        home) nt_t hd.s.home ;;
        guest) nt_t hd.s.guest ;;
        *) if [ "$2" = home ]; then nt_t hd.s.autohome; else nt_t hd.s.autoguest; fi ;;
    esac
}

# nt_hd_markup: the keyboard of the open list (NT_HD_LIST) and a Cancel
nt_hd_markup() {
    _hdj=
    while IFS=$NT_TAB read -r _hdm _hds _hdc _hdn; do
        _hdd=$(printf '%s' "$_hdm" | tr -d ':')
        _hdb=$(nt_btn "$(nt_t hd.label "$_hdn" "$(nt_hd_stext "$_hds" "$_hdc")")" "hd:$_hdd")
        _hdj="$_hdj${_hdj:+,}[$_hdb]"
    done <"$NT_HD_LIST.devs"
    printf '{"inline_keyboard":[%s,[%s]]}' "$_hdj" "$(nt_btn "$(nt_t b.cancel)" hd:no)"
}

# nt_hd_load: the open list: its message in NT_HD_MSG and its start in NT_HD_AT; fails when there is none
# or it ran out (R90a: 10 min). The devices are in $NT_HD_LIST.devs.
nt_hd_load() {
    [ -f "$NT_HD_LIST" ] || return 1
    {
        read -r NT_HD_MSG
        read -r NT_HD_AT
    } <"$NT_HD_LIST"
    case $NT_HD_MSG$NT_HD_AT in '' | *[!0-9]*) return 1 ;; esac
    [ $(($(nt_now) - NT_HD_AT)) -lt "$NT_HD_TTL" ] && [ -f "$NT_HD_LIST.devs" ]
}

# nt_hd_close TEXT: the list ends: forgotten, its message shows TEXT without buttons
nt_hd_close() {
    rm -f "$NT_HD_LIST" "$NT_HD_LIST.devs"
    nt_edit "$NT_HD_MSG" "$1" "$NT_NOKB" || :
}

nt_hd_expired() {
    nt_answer "$NT_CB" "&show_alert=true&text=$(nt_urlencode "$(nt_t hd.expired)")"
}

# nt_hd_open: the list of the devices seen in the last 30 days, at most NT_HD_MAX, each a button with its
# setting; the home devices of Auto last (R90a). It replaces an open list.
nt_hd_open() {
    nt_pres_reset
    nt_presence_on || { nt_hd_expired; return 0; }
    nt_pres_gate || return 0
    nt_answer "$NT_CB"
    nt_pres_load
    if ! nt_pq classes 30 >"$NT_RUN/hd.q"; then
        rm -f "$NT_RUN/hd.q"
        nt_send "$(nt_t pres.wait)"
        return 0
    fi
    # the rows of the devices: a setting or a guest first, in the order of the recorder (newest seen
    # first), then the home devices of Auto; the names as plain text, cleaned, the unknown ones in words
    awk -F'\t' -v max="$NT_HD_MAX" '
        # R83j: the class column is what Auto gives (field 12), not the class of the stored setting,
        # so a device tapped back to Auto shows Auto (its class) even when it was Home or Guest when
        # the list opened
        $1 == "V" { m[++n] = $2; nm[n] = $3; st[n] = $5; cl[n] = ($12 != "" ? $12 : $6) }
        END {
            for (pass = 1; pass <= 2; pass++)
                for (i = 1; i <= n; i++)
                    if (((st[i] == "auto" && cl[i] == "home") ? 2 : 1) == pass && ++k <= max)
                        printf "%s\t%s\t%s\t%s\n", m[i], st[i], cl[i], nm[i]
        }' "$NT_RUN/hd.q" >"$NT_RUN/hd.rows"
    rm -f "$NT_RUN/hd.q"
    if [ ! -s "$NT_RUN/hd.rows" ]; then
        rm -f "$NT_RUN/hd.rows"
        nt_send "$(nt_t hd.none)"
        return 0
    fi
    : >"$NT_RUN/hd.new"
    while IFS=$NT_TAB read -r _hdm _hds _hdc _hdn; do
        case $_hdn in
            'Unknown device (…'*) _hdn=$(nt_t dev.unknown "${_hdm#??:??:??:??:}") ;;
        esac
        printf '%s\t%s\t%s\t%s\n' "$_hdm" "$_hds" "$_hdc" "$(nt_nm_clean "$_hdn" 28)" >>"$NT_RUN/hd.new"
    done <"$NT_RUN/hd.rows"
    rm -f "$NT_RUN/hd.rows"
    if nt_hd_load; then nt_hd_close "$(nt_t hd.closed)"; fi
    mv -f "$NT_RUN/hd.new" "$NT_HD_LIST.devs"
    if nt_send "$(nt_t hd.head)" "$(nt_markup "$(nt_hd_markup)")"; then
        case $NT_MSGID in
            '' | *[!0-9]*) rm -f "$NT_HD_LIST.devs" ;;
            *) printf '%s\n%s\n' "$NT_MSGID" "$(nt_now)" >"$NT_HD_LIST" ;;
        esac
    else
        rm -f "$NT_HD_LIST.devs"
    fi
}

# nt_hd_resettle: the setting of every device of the open list as the recorder stored it now (its class
# settings file), so a tap shows the stored state at once. R83j: what Auto gives is refreshed from the table
# the recorder can serve now (V fields 12 and 13), except for a device that table holds set to Guest: its
# estimate counts the device itself as a reference device, so the figure of the list stays. No table
# (the recorder is not ready) leaves every figure as it was.
nt_hd_resettle() {
    # the table goes through a file: with many devices it is larger than one exec argument or
    # environment string allows (about 128 KiB); a failed read only leaves the figures as they were
    : >"$NT_HD_LIST.q"
    _hrc=0
    timeout 5 "$NT_PR_BIN" ready >/dev/null 2>&1 || _hrc=$?
    case $_hrc in 0 | 3) nt_pq classes 30 >"$NT_HD_LIST.q" || : >"$NT_HD_LIST.q" ;; esac
    awk -F'\t' -v OFS='\t' -v cls="$NT_PR_FLASH/classes" '
        BEGIN {
            while ((getline line < cls) > 0) { split(line, f, " "); st[f[1]] = f[2] }
            close(cls)
        }
        FILENAME == ARGV[1] { if ($1 == "V" && $13 != "g" && $12 != "") qc[$2] = $12; next }
        { m = $1; if (m in qc) $3 = qc[m]; gsub(":", "", m); $2 = (m in st) ? st[m] : "auto"; print }' \
        "$NT_HD_LIST.q" "$NT_HD_LIST.devs" >"$NT_HD_LIST.new"
    rm -f "$NT_HD_LIST.q"
    [ ! -s "$NT_HD_LIST.new" ] || mv -f "$NT_HD_LIST.new" "$NT_HD_LIST.devs"
}

# nt_hd_next SETTING: the next in the cycle Auto, Home, Guest
nt_hd_next() {
    case $1 in
        auto) echo home ;;
        home) echo guest ;;
        *) echo auto ;;
    esac
}

# nt_hd_tap (R90a): a tap on a button "hd:...": "new" under Settings opens the list; in the list "no" is
# Cancel and twelve hex digits a device, which moves to its next setting. One `class` call at a time:
# a tap is handled to its end before the next one, and the lock is for the recorder's file. A button of
# a list that is gone, replaced or older than 10 min gets the pop-up and changes nothing.
nt_hd_tap() {
    _hdt=${NT_CBDATA#hd:}
    if [ "$_hdt" = new ]; then
        nt_hd_open
        return 0
    fi
    # R84e: bind a device tap before the list read can outlast an off/on cycle.
    case $_hdt in
        *[!0-9a-f]* | '') ;;
        ????????????)
            _hdi=$("$NT_PR_BIN" _class-admit) || { nt_hd_expired; return 0; }
            ;;
    esac
    # R84c: presence turned off deleted every setting; a list still open must not write one again
    if ! nt_presence_on || ! nt_hd_load || [ "$NT_CBMSG" != "$NT_HD_MSG" ]; then
        nt_hd_expired
        return 0
    fi
    case $_hdt in
        no)
            nt_answer "$NT_CB"
            nt_hd_close "$(nt_t hd.closed)"
            return 0
            ;;
        *[!0-9a-f]* | '') ;;
        ????????????)
            _hdm=$(printf '%s' "$_hdt" | sed 's/\(..\)/\1:/g; s/:$//')
            _hdl=$(awk -F'\t' -v m="$_hdm" '$1 == m { print; exit }' "$NT_HD_LIST.devs")
            if [ -n "$_hdl" ]; then
                _hds=$(printf '%s' "$_hdl" | cut -f2)
                _hdx=$(nt_hd_next "$_hds")
                nt_pres_reset
                if ! LW_PRESENCE_CLASS_ID="$_hdi" flock "$NT_RUN/class.lock" timeout 15 \
                    "$NT_PR_BIN" class "$_hdm" "$_hdx" >/dev/null 2>&1; then
                    nt_answer "$NT_CB" "&show_alert=true&text=$(nt_urlencode "$(nt_t hd.fail)")"
                    return 0
                fi
                nt_hd_resettle
                nt_answer "$NT_CB"
                nt_edit "$NT_HD_MSG" "$(nt_t hd.head)" "$(nt_markup "$(nt_hd_markup)")" || :
                return 0
            fi
            ;;
    esac
    nt_hd_expired
}

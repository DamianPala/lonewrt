# The bot's dictionaries and the settings the router stores (SPEC R84d, R91 to R91e, D237, D238,
# D254, D261, D262, D327). Sourced by /usr/sbin/lw-notify after common.sh; POSIX sh for busybox ash.
# shellcheck disable=SC2034,SC2153  # NT_* are read by the files that follow
#
# Every Telegram text is a line of /usr/share/lw/lang/<code>.txt, "<key><TAB><text>", with {1}..{9}
# for the values the code fills in and \n for a line break (R91a). The files are data: awk reads
# them, nothing sources or evaluates them. A value goes into its place by index and substr, never as
# the replacement of sub or gsub, where `&` and `\` of a device name or an SMS would be read as
# syntax. Stored settings live in /etc/config/lw_state, section settings (R84d, D261).

NT_LANG_DIR=/usr/share/lw/lang
NT_LANG=en
NT_KB_SIG=
NT_STATE_PKG=lw_state
NT_STATE_FILE=/etc/config/lw_state

# nt_ls_get OPTION [DEFAULT]: one stored setting, DEFAULT (empty) when the file, the section or the
# option is not there.
nt_ls_get() {
    _lsv=$(uci -q get "$NT_STATE_PKG.settings.$1") || _lsv=
    printf '%s\n' "${_lsv:-${2-}}"
}

# nt_ls_set OPTION VALUE [DEFAULT]: stores a setting; flash is written only when the value changes,
# an option that is not there counting as DEFAULT (R84d). It returns 1 when it cannot store the
# value, with nothing left staged; lw_state_set (common.sh, D328) holds the one lock of every writer.
nt_ls_set() { lw_state_set "$@"; }

# nt_theme: the look of the presence pictures, light or dark (R86c, R91c, D327); light when it is not
# stored or holds anything else. The Bot API does not tell the bot the chat's theme, so the owner picks.
nt_theme() {
    _lth=$(nt_ls_get theme light)
    case $_lth in light | dark) ;; *) _lth=light ;; esac
    printf '%s\n' "$_lth"
}

# nt_presence_on: presence is switched on (R84): the LuCI switch or the profile set it, no command of
# the bot does (R84b).
nt_presence_on() { [ "$(lw_presence_committed)" = 1 ]; }

# nt_pa_on arrived|empty: that presence alert (R85) is on, which it can be only while presence is.
nt_pa_on() { nt_presence_on && [ "$(nt_ls_get "alert_$1" 0)" = 1 ]; }

# nt_lang_code_ok CODE: CODE has the shape of a dictionary name and a dictionary of it is shipped.
# The shape check comes first, so a code from a tap or from uci never reaches a path.
nt_lang_code_ok() {
    case $1 in
        '' | *[!a-z0-9_-]* | [!a-z]*) return 1 ;;
    esac
    [ -r "$NT_LANG_DIR/$1.txt" ]
}

# nt_lang_load: the chat's language from the stored settings into NT_LANG; English when it is not
# stored or its dictionary is gone (an image without it).
nt_lang_load() {
    NT_LANG=$(nt_ls_get lang)
    nt_lang_code_ok "$NT_LANG" || NT_LANG=en
    NT_KB_SIG=
}

# nt_lang_codes: the codes of the shipped dictionaries, one per line, in the order of the file names.
nt_lang_codes() {
    for _lcf in "$NT_LANG_DIR"/*.txt; do
        [ -f "$_lcf" ] || continue
        _lcc=${_lcf##*/}
        _lcc=${_lcc%.txt}
        ! nt_lang_code_ok "$_lcc" || printf '%s\n' "$_lcc"
    done
}

# nt_lang_name CODE: the language's own name, its lang.name (R91a); the code when it has none.
nt_lang_name() {
    _lcn=$(awk -F'\t' '$1 == "lang.name" { print substr($0, index($0, "\t") + 1); exit }' \
        "$NT_LANG_DIR/$1.txt" 2>/dev/null)
    printf '%s\n' "${_lcn:-$1}"
}

# nt_lang_miss: the keys the last nt_t call took from English (R91b), one syslog entry per key and
# service start; the marker files are in RAM, so the next start logs them again.
nt_lang_miss() {
    while IFS= read -r _lmk; do
        [ ! -e "$NT_RUN/langmiss/$_lmk" ] || continue
        mkdir -p "$NT_RUN/langmiss"
        : >"$NT_RUN/langmiss/$_lmk"
        lw_log "$NT_TAG" "dictionary $NT_LANG: key $_lmk is missing or has other placeholders" \
            "than en.txt, the English text is used"
    done <"$NT_RUN/langmiss.$$"
    rm -f "$NT_RUN/langmiss.$$"
}

# nt_t KEY [VALUE...]: the text of KEY in the chat's language with the values in {1}, {2}... (up to
# 9). A key missing from the chat's language, or one with other placeholders than the English text,
# gives the English text (R91b); a key that English lacks too gives the key itself, which a test
# catches. Values go to awk through the environment, which reads no escapes, and are put in by index
# and substr, one pass from left to right: a value that holds `{2}` stays as it is. The result has
# no line break at its end (command substitution drops it), so the dictionary has none either.
# With _nt_raw=1 the placeholders stay in the text (nt_traw).
nt_t() {
    _ttk=$1
    shift
    _ttl="$NT_LANG_DIR/$NT_LANG.txt"
    [ -r "$_ttl" ] || _ttl="$NT_LANG_DIR/en.txt"
    _tte="$NT_LANG_DIR/en.txt"
    A1=${1-} A2=${2-} A3=${3-} A4=${4-} A5=${5-} A6=${6-} A7=${7-} A8=${8-} A9=${9-} \
        awk -F'\t' -v key="$_ttk" -v miss="$NT_RUN/langmiss.$$" -v raw="${_nt_raw:-0}" \
        -v enf="$_tte" -v lang="$NT_LANG" '
        # the placeholders of a text as "1,3,", for the comparison with the English text
        function phs(s,    i, c, seen, k, r) {
            while ((i = index(s, "{")) > 0) {
                c = substr(s, i + 1, 1)
                if (c >= "1" && c <= "9" && substr(s, i + 2, 1) == "}") seen[c] = 1
                s = substr(s, i + 1)
            }
            r = ""
            for (k = 1; k <= 9; k++) if (k in seen) r = r k ","
            return r
        }
        function nl(s,    o, i) {
            o = ""
            while ((i = index(s, "\\n")) > 0) { o = o substr(s, 1, i - 1) "\n"; s = substr(s, i + 2) }
            return o s
        }
        function fill(s,    o, i, c) {
            o = ""
            while ((i = index(s, "{")) > 0) {
                c = substr(s, i + 1, 1)
                if (c >= "1" && c <= "9" && substr(s, i + 2, 1) == "}") {
                    o = o substr(s, 1, i - 1) ENVIRON["A" c]
                    s = substr(s, i + 3)
                } else {
                    o = o substr(s, 1, i)
                    s = substr(s, i + 1)
                }
            }
            return o s
        }
        /^#/ { next }
        {
            p = index($0, "\t")
            if (p == 0 || substr($0, 1, p - 1) != key) next
            slot = (FILENAME == enf) ? 2 : 1
            if (slot in txt) next
            txt[slot] = substr($0, p + 1)
        }
        END {
            if (!(2 in txt)) { printf "%s", key; exit }
            use = txt[2]
            if (1 in txt) {
                if (phs(txt[1]) == phs(txt[2])) use = txt[1]
                else print key > miss
            } else if (lang != "en") print key > miss
            use = nl(use)
            printf "%s", (raw == 1 ? use : fill(use))
        }' "$_ttl" "$_tte"
    [ ! -s "$NT_RUN/langmiss.$$" ] || nt_lang_miss
}

# nt_traw KEY: the text of KEY with its placeholders in it (for a part that is matched, not shown).
nt_traw() { (
    _nt_raw=1
    nt_t "$1"
); }

# nt_plural COUNT KEY_ONE KEY_FEW KEY_MANY [VALUE...]: the text of the key that fits COUNT, with
# COUNT as {1} and the other values after it. The rule is the one of Polish, the richest of the
# shipped languages, written once here: 1 is "one"; 2 to 4, also after tens above 20, but not 12 to
# 14, is "few"; anything else, 0 included, is "many". A language with fewer forms repeats a text
# (English: few and many are the same).
nt_plural() {
    _pc=$1
    _pk1=$2
    _pk2=$3
    _pk5=$4
    shift 4
    case $_pc in
        '' | *[!0-9]*) _pc=0 ;;
    esac
    _pc=${_pc#"${_pc%%[!0]*}"}
    _pc=${_pc:-0}
    _pk=$_pk5
    if [ "${#_pc}" -le 9 ]; then
        _pln=$((_pc % 10))
        _phn=$((_pc % 100))
        if [ "$_pc" = 1 ]; then
            _pk=$_pk1
        elif [ "$_pln" -ge 2 ] && [ "$_pln" -le 4 ] && { [ "$_phn" -lt 12 ] || [ "$_phn" -gt 14 ]; }; then
            _pk=$_pk2
        fi
    fi
    nt_t "$_pk" "$_pc" "$@"
}

# nt_json TEXT: TEXT for the inside of a JSON string (a label, a name: a quote or a backslash in it
# must not end the string).
nt_json() { printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'; }

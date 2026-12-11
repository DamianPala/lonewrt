# Remote SIM control by SMS, the text library (SPEC R133b, R133d, R133f): a text of the router's own
# words and a text from outside (a forwarded SMS, later a USSD screen) made ASCII or kept as UCS2,
# and split into at most 3 SMS. Sourced by /usr/sbin/lw-notify after remote.sh. POSIX sh for busybox
# ash; every name has the rs_ prefix. The send is not here: rs_send in remote.sh sends each part.
# shellcheck disable=SC2034,SC2153  # NT_* come from notify.sh
#
# The text is UTF-8 and is handled as bytes, in awk with LC_ALL=C: busybox ${#var} counts bytes, and
# awk counts bytes too in the test rootfs (measured: "Ваш čđ" is 11 bytes in both), so no length here
# is taken from either on a text with a character outside ASCII. The awk decodes the UTF-8 itself.
#
# The contract with sms_tool (runs/active/remote-sim/sms-tool-upstream.md): the script hands
# sms_tool the text and no flag, and the tool takes any byte >= 0x80 as UCS2. So a GSM-7 text is
# plain ASCII (R133b), a UCS2 text (R133f) is the UTF-8 text with each 4-byte character replaced by
# "?" (the tool cannot encode it), and every part is within one SMS, so the tool never splits it:
# 160 septets with "[ \ ] ^ { | } ~" counted as 2, or 67 UCS2 characters.

# rs_pack MAXPARTS DIR [ENDING [AFTER]]: the text on stdin (the router's own line or lines, then the text)
# into DIR/1 .. DIR/n, n at most MAXPARTS and at most 3 (R133d); prints "<n> <gsm|ucs2>", n 0 when
# MAXPARTS is below 1. The text goes as GSM-7 made ASCII (R133b), or, when R133b would turn a
# character other than ` into ?, as UCS2 with its characters as received (R133f). One SMS that fits
# has no part mark; else each part starts with "(<i>/<n>) " within the limit (R133d). A text that
# still does not fit in MAXPARTS parts is cut and ends with "...", and ENDING (ASCII, " [end]" of
# R135b or the last line of R135g) comes after that and stays whole, and never starts a part: the last
# part holds the last word of the text (its last character when the word does not fit). AFTER (ASCII,
# the line of R135i) is part of that ending only when the reply has the same number of parts with it
# as without it and a text whole without it stays whole (R135i); no space starts a part after its mark.
# Trailing spaces and line breaks of the text are dropped, a CR before an LF is dropped and a lone CR is
# an LF (R133b).
rs_pack() {
    rm -rf "$2"
    mkdir -p "$2"
    RS_ENDING=${3:-} RS_AFTER=${4:-} LC_ALL=C awk -v maxp="${1:-3}" -v dir="$2" '
function gu(str,   i, n, u) {
    n = length(str); u = 0
    for (i = 1; i <= n; i++) u += (index("[\\]^{|}~", substr(str, i, 1)) ? 2 : 1)
    return u
}
function take(from, cap,   used) {
    used = 0
    while (from <= m && used + U[from] <= cap) { used += U[from]; from++ }
    return from
}
function sum(a, b,   i, s) { s = 0; for (i = a; i <= b; i++) s += U[i]; return s }
function join(a, b,   i, s) { s = ""; for (i = a; i <= b; i++) s = s T[i]; return s }
# the spaces at a place where a text is cut stay out of the parts: none at the start of a part (a double
# space after the part mark) and none at its end
function skipsp(pos) { while (pos <= m && T[pos] == " ") pos++; return pos }
# pk(ENDING): the text in the fewest parts (at most maxp) with ENDING after it, in P[1..n]; returns n,
# and CUT is 1 when the text had to be cut. A part holds at least one character of the text besides
# ENDING, so ENDING never starts a part: it takes the last word of the text with it, or the last
# character when that word does not fit. The last part holds a part mark (6), the "..." of a cut text
# (3) and ENDING.
function pk(ending,   E, n2, pos, p, c, e, cap, np2, w) {
    split("", P); CUT = 0
    E = ucs2 ? length(ending) : gu(ending)
    if (sum(1, m) + E <= L) { P[1] = join(1, m) ending; return 1 }
    for (n2 = 2; n2 <= maxp; n2++) {
        pos = 1
        for (p = 1; p < n2; p++) {
            S[p] = pos; pos = take(pos, L - 6); X[p] = pos - 1
            while (X[p] > S[p] && T[X[p]] == " ") X[p]--
            pos = skipsp(pos)
        }
        if (pos > m && X[n2 - 1] > S[n2 - 1]) {
            w = X[n2 - 1]
            while (w > S[n2 - 1] && T[w - 1] != " " && T[w - 1] != "\n") w--
            if (w == S[n2 - 1] || sum(w, m) + E > L - 6) w = X[n2 - 1]
            pos = w; X[n2 - 1] = w - 1
            while (X[n2 - 1] > S[n2 - 1] && (T[X[n2 - 1]] == " " || T[X[n2 - 1]] == "\n")) X[n2 - 1]--
        }
        if (pos <= m && sum(pos, m) + E <= L - 6) {
            for (p = 1; p < n2; p++) P[p] = "(" p "/" n2 ") " join(S[p], X[p])
            P[n2] = "(" n2 "/" n2 ") " join(pos, m) ending
            return n2
        }
    }
    np2 = maxp; cap = (np2 == 1) ? L : L - 6; pos = 1
    for (p = 1; p < np2; p++) {
        S[p] = pos; pos = take(pos, cap); X[p] = pos - 1
        while (X[p] > S[p] && T[X[p]] == " ") X[p]--
        pos = skipsp(pos)
    }
    c = cap - E - 3; if (c < 0) c = 0
    e = take(pos, c); CUT = 1
    for (p = 1; p < np2; p++) P[p] = "(" p "/" np2 ") " join(S[p], X[p])
    P[np2] = ((np2 > 1) ? "(" np2 "/" np2 ") " : "") join(pos, e - 1) "..." ending
    return np2
}
BEGIN {
    for (i = 1; i < 256; i++) ord[sprintf("%c", i)] = i
    q = sprintf("%c", 39); dq = sprintf("%c", 34)
    # R133b: a Latin letter with a diacritic is its base letter; "-" is a sign with none
    split("A A A A A A AE C E E E E I I I I D N O O O O O - O U U U U Y Th ss a a a a a a ae c e e e e i i i i d n o o o o o - o u u u u y th y", l1, " ")
    for (i = 1; i <= 64; i++) if (l1[i] != "-") tr[191 + i] = l1[i]
    split("A a A a A a C c C c C c C c D d Dj dj E e E e E e E e E e G g G g G g G g H h H h I i I i I i I i I i IJ ij J j K k k L l L l L l L l L l N n N n N n n N n O o O o O o OE oe R r R r R r S s S s S s S s T t T t T t U u U u U u U u U u U u W w Y y Y Z z Z z Z z s", l2, " ")
    for (i = 1; i <= 128; i++) tr[255 + i] = l2[i]
    tr[536] = "S"; tr[537] = "s"; tr[538] = "T"; tr[539] = "t"
    for (i = 8208; i <= 8213; i++) tr[i] = "-"
    tr[8722] = "-"
    tr[8216] = q; tr[8217] = q; tr[8218] = q; tr[8219] = q
    tr[8220] = dq; tr[8221] = dq; tr[8222] = dq; tr[8223] = dq
    tr[8230] = "..."; tr[8364] = "EUR"
}
{ buf = buf $0 "\n" }
END {
    s = buf; n = length(s); m = 0; nbad = 0; hi = 0; j = 1
    while (j <= n) {
        ch = substr(s, j, 1); c = ord[ch] + 0
        raw = ch; rep = ch; bad = 0; w = 1
        if (c == 13) {
            if (substr(s, j + 1, 1) == "\n") { j++; continue }
            raw = "\n"; rep = "\n"
        } else if (c == 9) { raw = " "; rep = " " }
        else if (c == 10 || (c >= 32 && c <= 126 && c != 96)) { }
        else if (c == 96) { rep = q }
        else if (c < 128) { raw = "?"; rep = "?"; bad = 1 }
        else {
            need = 0; cp = 0
            if (c >= 194 && c <= 223) { need = 1; cp = c - 192 }
            else if (c >= 224 && c <= 239) { need = 2; cp = c - 224 }
            else if (c >= 240 && c <= 244) { need = 3; cp = c - 240 }
            ok = 0
            if (need) {
                ok = 1
                for (k = 1; k <= need; k++) {
                    d = ord[substr(s, j + k, 1)] + 0
                    if (d < 128 || d > 191) { ok = 0; break }
                    cp = cp * 64 + d - 128
                }
                if (ok && need == 2 && (cp < 2048 || (cp >= 55296 && cp <= 57343))) ok = 0
                if (ok && need == 3 && (cp < 65536 || cp > 1114111)) ok = 0
            }
            if (!ok) { raw = "?"; rep = "?"; bad = 1 }
            else {
                w = need + 1; raw = substr(s, j, w)
                if (need == 3) { raw = "?"; rep = "?"; bad = 1 }
                else {
                    hi++
                    if (cp in tr) rep = tr[cp]
                    else { rep = "?"; bad = 1 }
                }
            }
        }
        m++; R[m] = rep; W[m] = raw; nbad += bad
        j += w
    }
    # UCS2 only for a text that keeps a character of its own: with none left (a 4-byte character
    # became ?) the tool would send GSM-7 anyway, so the text is the GSM-7 one, a backtick included
    ucs2 = nbad > 0 && hi > 0
    ending = ENVIRON["RS_ENDING"]
    after = ENVIRON["RS_AFTER"]
    for (i = 1; i <= m; i++) { T[i] = ucs2 ? W[i] : R[i]; U[i] = ucs2 ? 1 : gu(R[i]) }
    while (m > 0 && (T[m] == "\n" || T[m] == " ")) m--
    L = ucs2 ? 67 : 160
    if (maxp > 3) maxp = 3
    np = (maxp >= 1) ? pk(ending) : 0
    # R135i: the replay line goes only where it costs no SMS: the reply has as many parts with it as
    # without it (and the line fits a part with the part mark and the "..." of a cut text), and no
    # text either: a text whole without it is not cut for it
    if (after != "" && np > 0 && (ucs2 ? length(ending after) : gu(ending after)) + 9 <= L) {
        n1 = np; c1 = CUT
        for (p = 1; p <= n1; p++) K[p] = P[p]
        if (pk(ending after) != n1 || CUT > c1) { np = n1; for (p = 1; p <= n1; p++) P[p] = K[p] }
    }
    # a UCS2 part with no byte of 0x80 or more goes as GSM-7 (the tool chooses by the bytes), which
    # has no ` (R133b)
    for (p = 1; ucs2 && p <= np; p++) {
        h = 0; n = length(P[p])
        for (i = 1; i <= n; i++) if (ord[substr(P[p], i, 1)] >= 128) h = 1
        if (!h) gsub(/`/, q, P[p])
    }
    for (p = 1; p <= np; p++) { printf "%s", P[p] > (dir "/" p); close(dir "/" p) }
    print np, (ucs2 ? "ucs2" : "gsm")
}'
}

# rs_fwd_text SENDER WHEN FILE (R133): the forwarded SMS as one text for rs_pack: the line
# "<name>: SMS from <sender> at <WHEN>" and the text of FILE on the next line (D460). The sender comes
# from outside, so its line breaks and TABs are spaces; a number of 9 or more digits gets a "+", as in
# the chat (R39a).
rs_fwd_text() {
    _rfs=$(printf '%s' "$1" | tr '\r\n\t' '   ')
    case $_rfs in
        '' | *[!0-9]*) ;;
        *) [ "${#_rfs}" -lt 9 ] || _rfs=+$_rfs ;;
    esac
    printf '%s: SMS from %s at %s\n' "$NT_NAME" "${_rfs:-unknown}" "$2"
    cat "$3"
}

# rs_when TIMESTAMP [dated] (R133, R133g): the modem's "MM/DD/YY hh:mm:ss" as "HH:MM"; with dated
# (forward last, R133g) "<D Mon> HH:MM" for a day before today; "unknown" when the time is missing.
# A day after today (a clock behind) shows the time only.
rs_when() {
    _rww=$(nt_wallstr "$1")
    [ -n "$_rww" ] || { echo unknown; return 0; }
    _rwd=${_rww%% *}
    _rwt=${_rww#* }
    _rwn=$(nt_local "$(nt_wall)")
    if [ "${2:-}" = dated ] && [ "$(printf '%s' "$_rwd" | tr -d '-')" -lt "$(printf '%s' "${_rwn%% *}" | tr -d '-')" ]; then
        _rwm=${_rwd#*-}
        _rwm=${_rwm%-*}
        _rwo=$(printf '%s\n' "$_rwm" |
            awk '{ split("Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec", a, " "); print a[$1 + 0] }')
        _rwd=${_rwd##*-}
        echo "${_rwd#0} $_rwo $_rwt"
    else
        echo "$_rwt"
    fi
}

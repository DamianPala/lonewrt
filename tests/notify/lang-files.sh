# R91a, D238: every dictionary of the image (src/files/usr/share/lw/lang/<code>.txt) is a UTF-8 file
# of lines "<key><TAB><text>" that gives every key of en.txt and no other, each text with the same
# placeholders as the English one, no tags but those of the HTML rule (R37g) and each of them closed,
# no line break at either end, and `lang.name`. Polish has its diacritics. Every key the scripts ask
# for by name is in en.txt, so a typo in a script shows here and not as a key printed in the chat.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
D=/fw/src/files/usr/share/lw/lang
S=/fw/src/files

[ -f "$D/en.txt" ] || lw_fail "no en.txt"
[ -f "$D/pl.txt" ] || lw_fail "no pl.txt"
files="$D/en.txt"
for f in "$D"/*.txt; do
    [ "$f" = "$D/en.txt" ] || files="$files $f"
done

# one awk over all files, English first: its keys and placeholders are the reference
# shellcheck disable=SC2086  # the file list is words
errors=$(awk -F'\t' '
    # the placeholders of a text as "1,3,"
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
    function count(s, pat,    n) {
        n = 0
        while ((i = index(s, pat)) > 0) { n++; s = substr(s, i + length(pat)) }
        return n
    }
    function tags(t, where,    rest, i, o, c, names, n) {
        # every "<" starts an allowed tag; what is left after taking the tags out has no "<" or ">"
        rest = t
        n = split("b i code blockquote pre", names, " ")
        for (i = 1; i <= n; i++) {
            o = count(rest, "<" names[i] ">")
            c = count(rest, "</" names[i] ">")
            if (o != c) print where ": tag " names[i] " is not closed"
            gsub("<" names[i] ">", "", rest)
            gsub("</" names[i] ">", "", rest)
        }
        if (index(rest, "<") || index(rest, ">")) print where ": a tag that is not allowed, or a bare < or >"
    }
    FNR == 1 { file++; name = FILENAME; sub(".*/", "", name) }
    /^#/ || /^$/ { next }
    {
        where = name ":" FNR
        if (NF != 2) { print where ": not <key><TAB><text>"; next }
        key = $1; text = $2
        if (key !~ /^[a-z][a-z0-9.]*$/) print where ": odd key " key
        if (text == "") print where ": empty text of " key
        if (index($0, "\r")) print where ": carriage return"
        if (substr(text, 1, 2) == "\\n" || substr(text, length(text) - 1) == "\\n")
            print where ": " key " starts or ends with a line break"
        if ((name SUBSEP key) in seen) print where ": " key " twice"
        seen[name SUBSEP key] = 1
        t = text
        p = phs(t)
        r = t
        gsub(/\{[1-9]\}/, "", r)
        if (index(r, "{") || index(r, "}")) print where ": " key " has a stray brace"
        tags(t, where ": " key)
        if (file == 1) { ref[key] = p; keys[++nk] = key }
        else {
            if (!(key in ref)) print where ": " key " is not in en.txt"
            else if (ref[key] != p) print where ": " key " has placeholders [" p "], en.txt has [" ref[key] "]"
        }
        if (key == "lang.name") ln[name] = 1
        have[name SUBSEP key] = 1
        names[name] = 1
    }
    END {
        for (n in names) {
            if (!(n in ln)) print n ": no lang.name"
            for (i = 1; i <= nk; i++) if (!((n SUBSEP keys[i]) in have)) print n ": lacks " keys[i]
        }
    }' $files)
lw_expect_eq "$errors" "" "problems in the dictionaries"

lw_expect_eq "$(sed -n 's/^lang.name\t//p' "$D/en.txt")" English "lang.name of en"
lw_expect_eq "$(sed -n 's/^lang.name\t//p' "$D/pl.txt")" Polski "lang.name of pl"

# Polish with its diacritics: every letter of the alphabet that has one is in the file
for ch in ą ć ę ł ń ó ś ź ż; do
    grep -q "$ch" "$D/pl.txt" || lw_fail "no $ch in pl.txt: the diacritics are missing"
done

# the file names are codes the profile and the bot take: lower case letters, digits, - and _
for f in "$D"/*.txt; do
    code=${f##*/}
    code=${code%.txt}
    case $code in
        [a-z]*) ;;
        *) lw_fail "code $code does not start with a letter" ;;
    esac
    case $code in
        *[!a-z0-9_-]*) lw_fail "code $code has a character outside a-z 0-9 - _" ;;
    esac
    [ "${#code}" -le 16 ] || lw_fail "code $code is longer than 16 characters"
done

# the keys the scripts ask for by name are all in en.txt (a key put together at run time, such as
# alerts.l.$2, is covered by the tests of the message it belongs to)
used=$(
    {
        grep -rhoE 'nt_(t|traw) [a-z][a-z0-9]*\.[a-z0-9.]*' "$S/usr" | sed 's/^[a-z_]* //'
        grep -rhoE 'nt_plural [^ ]+ [a-z][a-z0-9.]* [a-z][a-z0-9.]* [a-z][a-z0-9.]*' "$S/usr" |
            cut -d' ' -f3-5 | tr ' ' '\n'
        grep -rhoE 'nt_kb_btn [a-z]+' "$S/usr" | sed 's/^nt_kb_btn /kb./'
    } | sort -u
)
[ -n "$used" ] || lw_fail "no key of a script found: the pattern is wrong"
missing=
for k in $used; do
    grep -q "^$k	" "$D/en.txt" || missing="$missing $k"
done
lw_expect_eq "$missing" "" "keys of the scripts that en.txt lacks"
echo ok

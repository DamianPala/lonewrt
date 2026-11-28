# R86f, R91, D313 (SPEC): the glyph atlas holds every letter the pictures draw from the shipped
# dictionaries (the month and weekday words, the month names of the calendar's title and the legend
# texts), so a dictionary change that brings a new letter fails here until tools/glyph-atlas is run
# again; the labels reach pic.awk through the bot's own lookup (nt_t, with the expansion of \n) and must
# be one line each; and pic.awk's exit codes: 3 for a letter the atlas lacks (the bot then draws the
# English labels), 2 for an input it cannot read or a text that does not fit; and its weekdays, which
# are the ones of `date`. Runs the bot's own functions and pic.awk alone, no network.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
cp -a /fw/src/files/. /
P=/usr/share/lw/presence
D=/usr/share/lw/lang
NT_RUN=/tmp/lw-notify
NT_TAG=lw-notify
mkdir -p "$NT_RUN"
# shellcheck source=src/files/usr/lib/lw/common.sh
. /usr/lib/lw/common.sh
# shellcheck source=src/files/usr/lib/lw/lang.sh
. /usr/lib/lw/lang.sh
# shellcheck source=src/files/usr/lib/lw/presence.sh
. /usr/lib/lw/presence.sh
nt_wall() { date +%s; }
tab=$(printf '\t')
T=/tmp/pic-atlas
mkdir -p "$T"

[ -s "$P/glyphs.txt" ] || lw_fail "no glyph atlas"
[ -s "$P/glyphs.LICENSE" ] || lw_fail "the glyph atlas is shipped without the licence of the font"

printf 'CAL 2026-11 2026-11-27\nD 2026-11-02 stay\nD 2026-11-03 nodata\nD 2026-11-04 visit\n' >"$T/body-cal"
printf 'YEAR 2025-12 2026-11-27\nD 2025-12-02 stay\nD 2026-03-03 nodata\nD 2026-11-04 visit\n' >"$T/body-year"
printf 'H 2026-10-29 nnnnnnnnnnnnnnnnnnnnnnnn\nH 2026-10-30 eeeeqq1234eeeeqq1234eeee\n' >"$T/body-hours"
printf 'DATE 2026-11-27\nR 1 eeeeqq1234eeeeqq1234eeee\nR 2 eeeeeeeeee1234eeeeeeeeee\n' >"$T/body-day"

# spec CODE KIND: the bot's own input of pic.awk (nt_pres_spec) in the language CODE, in $NT_RUN/pres.$$.spec;
# fails when the bot would not use these labels
spec() {
    NT_LANG=$1
    nt_pres_reset
    nt_pres_load
    nt_pres_spec own "$2" "$T/body-$2"
}
check() { # check FILE [ATLAS]: the exit code of pic.awk on FILE
    _rc=0
    awk -f "$P/pic.awk" -v atlas="${2:-$P/glyphs.txt}" -v check=1 <"$1" >/dev/null 2>&1 || _rc=$?
    echo "$_rc"
}
SPEC=$NT_RUN/pres.$$.spec

# every dictionary of the image gives pictures of the three kinds with its own words; when one does not,
# the record that has the missing letter is named (each of its records against the English ones)
for f in "$D"/*.txt; do
    code=${f##*/}
    code=${code%.txt}
    for kind in cal year hours day; do
        spec "$code" "$kind" || lw_fail "$code.txt: the labels of the $kind picture are not one line each"
        rc=$(check "$SPEC")
        [ "$rc" = 0 ] && continue
        cp "$NT_RUN/pres.$$.lab" "$T/lab.$code"
        spec en "$kind"
        cp "$NT_RUN/pres.$$.lab" "$T/lab.en"
        why=
        n=$(wc -l <"$T/lab.en" | tr -d ' ')
        i=1
        while [ "$i" -le "$n" ]; do
            { printf 'KIND %s\n' "$kind"; sed "${i}d" "$T/lab.en" | head -n $((i - 1)); sed -n "${i}p" "$T/lab.$code"
                sed "1,${i}d" "$T/lab.en"; cat "$T/body-$kind"; } >"$T/probe"
            [ "$(check "$T/probe")" = 0 ] || why="$why $(sed -n "${i}p" "$T/lab.$code" | cut -d' ' -f1-2)"
            i=$((i + 1))
        done
        lw_fail "$code.txt has a letter the glyph atlas lacks (exit $rc, $kind, in:${why:- ?}): run tools/glyph-atlas/atlas.py"
    done
done

# a letter the atlas lacks in any of the records is exit 3, whatever the picture's kind (the bot then asks
# again with the English words). The atlas of these cases is the real one without one glyph, a letter of
# both of its faces that the English records do not use, so the English pictures stay drawable; that
# letter is put into the record under test.
: >"$T/en.labels"
for kind in cal year hours day; do
    spec en "$kind"
    cat "$NT_RUN/pres.$$.lab" >>"$T/en.labels"
done
g=$(awk -F'\t' 'FNR == NR { txt = txt $0 "\n"; next }
    $1 == "R16" { r[$2] = 1 }
    $1 == "B17" { b[$2] = 1 }
    END { for (c in r) if ((c in b) && (length(c) == 2 || c ~ /^[A-Za-z]$/) && !index(txt, c) && !index(txt, toupper(c)) && !index(txt, tolower(c))) { print c; exit } }' \
    "$T/en.labels" "$P/glyphs.txt")
[ -n "$g" ] || lw_fail "no glyph of the atlas that the English records leave out"
grep -v "^[A-Z0-9]*$tab$g$tab" "$P/glyphs.txt" >"$T/atlas-x"
[ "$(wc -l <"$T/atlas-x")" -lt "$(wc -l <"$P/glyphs.txt")" ] || lw_fail "the fixture atlas still has $g"
for kind in cal year hours day; do
    spec en "$kind"
    cp "$SPEC" "$T/en.spec"
    lw_expect_eq "$(check "$T/en.spec")" 0 "English words, $kind"
    lw_expect_eq "$(check "$T/en.spec" "$T/atlas-x")" 0 "English words without the glyph $g, $kind"
    for rec in "LG nodata $g" "WD $g $g $g $g $g $g $g" "MONF $g $g $g $g $g $g $g $g $g $g $g $g" \
        "MON $g $g $g $g $g $g $g $g $g $g $g $g"; do
        name=${rec%% *}
        case $name in LG) name='LG nodata' ;; esac
        sed "s/^$name .*/$rec/" "$T/en.spec" >"$T/x"
        lw_expect_eq "$(check "$T/x")" 0 "the real atlas draws $g in '$name', $kind"
        lw_expect_eq "$(check "$T/x" "$T/atlas-x")" 3 "an atlas without $g, '$name' with it, $kind"
    done
done
# an atlas that lacks a whole face cannot draw: exit 2
grep -v -e "^R16$tab" -e "^@${tab}R16$tab" "$P/glyphs.txt" >"$T/atlas-no-r16"
lw_expect_eq "$(check "$T/en.spec" "$T/atlas-no-r16")" 2 "an atlas without a face"

# exit 2: no atlas, a record that is missing, a text that does not fit, a date that is none, a level
# that is none
spec en cal
cp "$SPEC" "$T/cal.spec"
lw_expect_eq "$(check "$T/cal.spec" /nonexistent)" 2 "no atlas"
lw_expect_eq "$(check "$T/cal.spec" "$D/en.txt")" 2 "a file that is no atlas"
for kind in cal year hours day; do
    spec en "$kind"
    cp "$SPEC" "$T/k.spec"
    for rec in MON MONF WD $(grep '^LG ' "$T/k.spec" | cut -d' ' -f1-2 | tr ' ' '#'); do
        pat=$(printf '%s' "$rec" | tr '#' ' ')
        grep -v "^$pat " "$T/k.spec" >"$T/x"
        lw_expect_eq "$(check "$T/x")" 2 "the record '$pat' missing, $kind"
    done
    grep -v '^KIND ' "$T/k.spec" >"$T/x"
    lw_expect_eq "$(check "$T/x")" 2 "no KIND"
done
spec en cal
sed 's/^LG empty .*/LG empty aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a legend text wider than the picture"
sed 's/^CAL .*/CAL 2026-13 -/' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a month that is none"
sed 's/^CAL .*/CAL 2026-11 2026-11-31/' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a today that is none"
sed 's/^D 2026-11-02 stay/D 2026-11-02 sleeping/' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a day state that is none"
sed 's/^D 2026-11-02 stay/D 2026-02-30 stay/' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a day that does not exist"
sed 's/^D 2026-11-02 stay/D 2026-10-02 stay/' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a day of another month"
spec en hours
sed 's/^H 2026-10-30 /H 2026-02-31 /' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "an Hours row dated 2026-02-31"
sed 's/^H 2026-10-30 /H 2026-10-3x /' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "an Hours row with a date that is no date"
sed 's/^H 2026-10-30 eeeeqq1234eeeeqq1234eeee/H 2026-10-30 xxxxxxxxxxxxxxxxxxxxxxxx/' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "an Hours row with levels that are none"
sed 's/^H 2026-10-30 eeeeqq1234eeeeqq1234eeee/H 2026-10-30 eeeeqq1234eeeeqq1234eee/' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "an Hours row with 23 levels"
sed 's/^H /R /' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "rows of the day kind in an Hours picture"
# a record of another view is no silent drop: it is exit 2, the headers included
spec en cal
cp "$SPEC" "$T/cal.spec"
spec en hours
cp "$SPEC" "$T/hours.spec"
spec en day
cp "$SPEC" "$T/day.spec"
lw_expect_eq "$(check "$T/hours.spec")" 0 "the Hours picture as it is"
{ cat "$T/hours.spec"; echo 'D 2026-11-02 stay'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a D record in an Hours picture"
{ cat "$T/hours.spec"; echo 'DATE 2026-10-30'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a DATE record in an Hours picture"
{ cat "$T/hours.spec"; echo 'CAL 2026-10 -'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a CAL record in an Hours picture"
{ cat "$T/day.spec"; echo 'D 2026-11-02 stay'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a D record in a day picture"
{ cat "$T/day.spec"; echo 'CAL 2026-11 -'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a CAL record in a day picture"
{ cat "$T/cal.spec"; echo 'DATE 2026-11-02'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a DATE record in a calendar"
{ cat "$T/cal.spec"; echo 'H 2026-11-02 eeeeeeeeeeeeeeeeeeeeeeee'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "an H row in a calendar"
# the calendar's own convention stays valid: today's date, however far from the month shown
sed 's/^CAL .*/CAL 2026-08 2026-11-26/' "$T/cal.spec" | grep -v '^D 2026-11' >"$T/x"
lw_expect_eq "$(check "$T/x")" 0 "a past month with today's date as TODAY"
# the year picture (R86i) reads its own YEAR record and the dated days of its 12 months, nothing else
spec en year
cp "$SPEC" "$T/year.spec"
lw_expect_eq "$(check "$T/year.spec")" 0 "the year picture as it is"
{ cat "$T/year.spec"; echo 'CAL 2026-11 -'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a CAL record in a year picture"
{ cat "$T/year.spec"; echo 'DATE 2026-11-02'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a DATE record in a year picture"
{ cat "$T/year.spec"; echo 'H 2026-11-02 eeeeeeeeeeeeeeeeeeeeeeee'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "an H row in a year picture"
{ cat "$T/year.spec"; echo 'YEAR 2025-12 -'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "two YEAR records"
grep -v '^YEAR ' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a year picture without its YEAR record"
{ cat "$T/cal.spec"; echo 'YEAR 2025-12 -'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a YEAR record in a calendar"
{ cat "$T/hours.spec"; echo 'YEAR 2025-12 -'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a YEAR record in an Hours picture"
sed 's/^YEAR .*/YEAR 2025-13 -/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a first month that is none"
sed 's/^YEAR .*/YEAR 2025-12 2026-11-31/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a today that is none in a year picture"
sed 's/^YEAR .*/YEAR 2025-12 -/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 0 "a year picture with no today"
sed 's/^D 2025-12-02 stay/D 2025-11-30 stay/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a day before the 12 months"
sed 's/^D 2025-12-02 stay/D 2026-12-01 stay/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a day after the 12 months"
sed 's/^D 2025-12-02 stay/D 2026-11-30 stay/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 0 "the last day of the 12 months"
sed 's/^D 2025-12-02 stay/D 2026-02-29 stay/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "29 February of a year that has none"
sed 's/^D 2025-12-02 stay/D 2025-12-02 sleeping/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a day state that is none in a year picture"
sed 's/^LG stay .*/LG stay aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a legend text wider than the year picture"
# a month name that does not fit its label place (44 pixels) is exit 2, like a text too wide anywhere
sed 's/^MON .*/MON Jan Feb Mar Apr May Jun Jul Aug Sepsepsep Oct Nov Dec/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a month abbreviation wider than the label place"
# malformed records are exit 2, not a silent replacement of an earlier one (R86i)
{ cat "$T/year.spec"; echo 'KIND year'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a second KIND (the same)"
{ cat "$T/year.spec"; echo 'KIND cal'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a second KIND (another)"
{ cat "$T/cal.spec"; echo 'KIND hours'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a second KIND in a calendar"
sed 's/^KIND year/KIND year extra/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a KIND with a stray field"
sed 's/^YEAR .*/YEAR 2025-12 2026-11-27 stray/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a YEAR record with a stray field"
sed 's/^YEAR .*/YEAR 2025-12/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a YEAR record without today"
{ cat "$T/year.spec"; echo 'D 2025-12-02 empty'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "two different states for one day of a year"
{ cat "$T/year.spec"; echo 'D 2025-12-02 stay'; } >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a day of a year given twice"
sed 's/^D 2025-12-02 .*/D 2025-12-02 stay empty/' "$T/year.spec" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a day record with two states"
spec en day
sed 's/^DATE .*/DATE 2026-02-30/' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "an impossible date"
grep -v '^DATE ' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a day picture without its date"
sed 's/^R 2 /R x /' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a row number that is none"
sed 's/^R 2 eeeeeeeeee1234eeeeeeeeee/R 2 eeeeeeeeee1234eeeeeeeeeeX/' "$SPEC" >"$T/x"
lw_expect_eq "$(check "$T/x")" 2 "a level outside the alphabet, a row of 25"

# the labels are one line each after the dictionary lookup: a \n in a text that a picture draws (nt_t makes
# it a line break) is a language that cannot be drawn, and only for the pictures that draw that text
mkdir -p "$T/lang"
cp "$D"/*.txt "$T/lang/"
NT_LANG_DIR=$T/lang
for code in en pl; do
    for key in pres.lg.empty pres.lg.some time.months time.wdays time.monthfull; do
        awk -F'\t' -v OFS='\t' -v k="$key" '$1 == k { n = split($2, w, " "); $2 = w[1] "\\n" w[1] (n > 1 ? " " w[2] : "") } { print }' \
            "$D/$code.txt" >"$T/lang/$code.txt"
        grep -q "^$key$tab.*\\\\n" "$T/lang/$code.txt" || lw_fail "the fixture has no \\n in $key of $code"
        for kind in cal year hours day; do
            want=1
            case $key:$kind in
                pres.lg.empty:hours | pres.lg.empty:day | pres.lg.some:cal | pres.lg.some:year) want=0 ;;
            esac
            rc=0
            spec "$code" "$kind" || rc=1
            lw_expect_eq "$rc" "$want" "$code: \\n in $key, the $kind picture"
        done
        cp "$D/$code.txt" "$T/lang/$code.txt"
    done
done
NT_LANG_DIR=$D

# blanks the renderer skips are no reason to refuse a language: a leading space or a double blank in a
# dictionary value still gives a spec that draws
for key in time.months time.wdays time.monthfull pres.lg.some; do
    awk -F'\t' -v OFS='\t' -v k="$key" '$1 == k { $2 = " " $2; sub(/ /, "  ", $2) } { print }' \
        "$D/pl.txt" >"$T/lang/pl.txt"
    grep -q "^$key$tab  " "$T/lang/pl.txt" || lw_fail "the fixture has no leading blanks in $key"
    NT_LANG_DIR=$T/lang
    for kind in cal year hours day; do
        rc=0
        spec pl "$kind" || rc=1
        lw_expect_eq "$rc" 0 "pl: leading blanks in $key, the $kind picture is specified"
        [ "$rc" != 0 ] || lw_expect_eq "$(check "$SPEC")" 0 "pl: leading blanks in $key, $kind draws"
    done
done
cp "$D/pl.txt" "$T/lang/pl.txt"
NT_LANG_DIR=$D

# the weekdays of the picture are the ones of `date`, in a leap year after February too
wd_ok() {
    _names='Mon Tue Wed Thu Fri Sat Sun'
    _u=$(date -d "$1 12:00:00" +%u)
    _w=$(printf '%s\n' "$_names" | cut -d' ' -f"$_u")
    for v in a b; do
        {
            printf 'KIND day\nMON Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec\n'
            printf 'MONF January February March April May June July August September October November December\n'
            if [ "$v" = a ]; then echo "WD $_names"; else echo "WD $_w $_w $_w $_w $_w $_w $_w"; fi
            printf 'LG notin a\nLG some a\nLG nodata a\nDATE %s\nR 1 eeeeeeeeeeeeeeeeeeeeeeee\n' "$1"
        } >"$T/w.$v"
        awk -f "$P/pic.awk" -v atlas="$P/glyphs.txt" <"$T/w.$v" >"$T/w.$v.ppm"
        # the title stripe: scanlines 8 to 33 of the picture, after the 3 header lines
        sed -n '12,37p' "$T/w.$v.ppm" >"$T/w.$v.title"
    done
    cmp -s "$T/w.a.title" "$T/w.b.title" || lw_fail "the day picture of $1 does not have its weekday ($_w)"
}
for d in 2028-03-04 2024-03-01 2032-12-31 2100-03-01 2026-11-27; do wd_ok "$d"; done
# a calendar of a month after February in a leap year starts on the right weekday: the stay on the 1st is
# in the column of its weekday
for ym in 2028-03 2024-03 2032-12 2100-03; do
    {
        printf 'KIND cal\n'
        grep -v -e '^KIND ' -e '^CAL' -e '^D ' < "$T/cal.spec"
        printf 'CAL %s -\nD %s-01 stay\n' "$ym" "$ym"
    } >"$T/c.spec"
    awk -f "$P/pic.awk" -v atlas="$P/glyphs.txt" <"$T/c.spec" >"$T/c.ppm"
    col=$(($(date -d "$ym-01 12:00:00" +%u) - 1))
    px=$(awk -v x=$((8 + col * 96 + 4)) 'NR > 3 && NR - 4 == 63 { print $(3 * x + 1), $(3 * x + 2), $(3 * x + 3); exit }' "$T/c.ppm")
    lw_expect_eq "$px" "31 95 153" "1 $ym in column $col of the calendar"
done

# a year across a leap February (R86i): 29 February has its square, the 30th and 31st have none; the
# rows start 56 pixels down (8 + title 26 + day numbers 22) and are 22 apart, the squares start at 60
# and are 20 apart
{
    printf 'KIND year\n'
    grep -v -e '^KIND ' -e '^YEAR' -e '^D ' <"$T/year.spec"
    printf 'YEAR 2027-04 2028-03-15\nD 2028-02-28 stay\nD 2028-02-29 stay\nD 2028-03-01 visit\n'
} >"$T/y.spec"
lw_expect_eq "$(check "$T/y.spec")" 0 "a year across a leap February"
awk -f "$P/pic.awk" -v atlas="$P/glyphs.txt" <"$T/y.spec" >"$T/y.ppm"
ysq() { # ysq MONTH_INDEX DAY DX DY: the colour DX, DY pixels into the day's square
    awk -v x=$((60 + ($2 - 1) * 20 + $3)) -v y=$((56 + $1 * 22 + $4)) \
        'NR > 3 && NR - 4 == y { print $(3 * x + 1), $(3 * x + 2), $(3 * x + 3); exit }' "$T/y.ppm"
}
lw_expect_eq "$(ysq 10 28 4 5)" "31 95 153" "28 Feb 2028 is a stay"
lw_expect_eq "$(ysq 10 29 4 5)" "31 95 153" "29 Feb 2028 has its square, a stay"
lw_expect_eq "$(ysq 10 29 17 17)" "31 95 153" "the last pixel of the square of 29 Feb"
lw_expect_eq "$(ysq 10 30 0 0)" "255 255 255" "30 Feb is no square"
lw_expect_eq "$(ysq 10 31 8 8)" "255 255 255" "31 Feb is no square"
lw_expect_eq "$(ysq 11 1 4 5)" "158 197 232" "1 Mar 2028 is a short visit"
lw_expect_eq "$(ysq 11 31 0 0)" "232 236 240" "31 Mar has a square (a day without a record is empty)"
lw_expect_eq "$(ysq 11 15 0 0)" "23 33 43" "today, 15 Mar, is framed dark"
lw_expect_eq "$(ysq 11 15 1 1)" "23 33 43" "the frame of today is 2 pixels"
lw_expect_eq "$(ysq 11 15 2 2)" "232 236 240" "inside the frame of today (an empty day)"
lw_expect_eq "$(ysq 11 16 0 0)" "232 236 240" "16 Mar, the day after today, has no frame"
# the same row in the year before is a February of 28 days
sed 's/^YEAR .*/YEAR 2026-04 2027-03-15/; /^D /d' "$T/y.spec" >"$T/y2.spec"
awk -f "$P/pic.awk" -v atlas="$P/glyphs.txt" <"$T/y2.spec" >"$T/y.ppm"
lw_expect_eq "$(ysq 10 28 0 0)" "232 236 240" "28 Feb 2027 has its square"
lw_expect_eq "$(ysq 10 29 0 0)" "255 255 255" "29 Feb 2027 is no square"

# a picture of every kind is a PNM of the width R86g asks for (640 to 800) with as many pixels as it says
for kind in cal year hours day; do
    spec pl "$kind"
    awk -f "$P/pic.awk" -v atlas="$P/glyphs.txt" <"$SPEC" >"$T/p.ppm"
    lw_expect_eq "$(sed -n 1p "$T/p.ppm")" P3 "PNM kind, $kind"
    dims=$(sed -n 2p "$T/p.ppm")
    pw=${dims% *}
    ph=${dims#* }
    [ "$pw" -ge 640 ] && [ "$pw" -le 800 ] || lw_fail "$kind picture is $pw pixels wide (R86g: 640 to 800)"
    lw_expect_eq "$(tail -n +4 "$T/p.ppm" | wc -l | tr -d ' ')" "$ph" "scanlines of the $kind picture"
    lw_expect_eq "$(sed -n 4p "$T/p.ppm" | wc -w | tr -d ' ')" $((pw * 3)) "numbers of a scanline of the $kind picture"
done
echo ok

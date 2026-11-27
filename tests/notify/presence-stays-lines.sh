# R86a, R86i (SPEC), D322, D323: the stays of a month or year caption are two lines each, the range in <b>
# and then "<n> nights, <n> devices", no <pre>; the heading of a list of stays ends with a colon; an empty
# line stands between the stays and what follows, only when something follows; the range of a stay within
# one month, across months and still going on; the Polish forms of "urządzenie" (1, 2, 5, 12, 22); the
# worst-case month and Year captions of every shipped dictionary stay within the caption limit counted in
# bytes with the markup (R51), measured with the longest month words of that dictionary; the dictionary's
# own text is escaped (R37g). The recorder's answer is a made-up `query multi`, the caption is what the
# bot would send.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
cp -a /fw/src/files/. /
NT_RUN=/tmp/lw-notify
NT_TAG=lw-notify
mkdir -p "$NT_RUN"
# shellcheck source=src/files/usr/lib/lw/common.sh
. /usr/lib/lw/common.sh
# shellcheck source=src/files/usr/lib/lw/lang.sh
. /usr/lib/lw/lang.sh
# shellcheck source=src/files/usr/lib/lw/notify.sh
. /usr/lib/lw/notify.sh
# shellcheck source=src/files/usr/lib/lw/presence.sh
. /usr/lib/lw/presence.sh
nt_wall() { date -u -d '2026-11-27 12:00:00' +%s; }
NT_CAPTION_MAX=$(sed -n 's/^NT_CAPTION_MAX=//p' /usr/lib/lw/devices.sh)
NT_CB=
nt_btn() { printf "{%s,%s}" "$1" "$2"; }
nt_pq() { cat /tmp/fix.multi; }
nt_pres_deliver() { CAP=$3; }

# month_fix STAYS_FILE [VISIT [GAP]]: the answer of `query multi` for November 2026, the stays from a
# file of S lines (newest first), a short visit and a gap when asked, one future day only (so no hint)
month_fix() {
    {
        echo '## calendar 2026-11'
        printf 'M\t2026-11\t12\t%s\t1\t2026-10\t-\n' "$(grep -c . "$1")"
        printf 'D\t2026-11-30\tfuture\n'
        echo '## stays 2026-11'
        cat "$1"
        [ -z "${2:-}" ] || printf 'S\tvisit\t%s\t%s\t0\t1\t0\t0\n' "$2" "$2"
        echo '## gaps'
        [ -z "${3:-}" ] || printf 'G\t%s 22\t%s 06\t9\n' "$3" "$3"
    } >/tmp/fix.multi
}
month() { # month LANG [YYYY-MM]: the caption of the month (November 2026 by default) in CAP
    NT_LANG=$1
    nt_pres_reset
    nt_pres_load
    CAP=
    nt_pres_month "${2:-2026-11}"
    [ -n "$CAP" ] || lw_fail "$1: no caption for the month"
}
cap_bytes() { printf '%s' "$CAP" | wc -c | tr -d ' '; }

# --- one month, across months, across years and still going on (R86a, D322)
printf 'S\tstay\t2026-11-24\t\t3\t3\t0\t0\nS\tstay\t2026-11-14\t2026-11-18\t4\t2\t0\t0\nS\tstay\t2026-11-04\t2026-11-06\t2\t1\t0\t0\nS\tstay\t2026-10-29\t2026-11-03\t5\t1\t0\t0\nS\tstay\t2025-12-29\t2026-01-03\t5\t1\t0\t0\n' >/tmp/st.txt
month_fix /tmp/st.txt
month en
lw_expect_eq "$CAP" '🏠 12 nights in November, across 5 stays:
<b>since 24 Nov, ongoing</b>
3 nights, 3 devices
<b>14–18 Nov</b>
4 nights, 2 devices
<b>4–6 Nov</b>
2 nights, 1 device
<b>29 Oct – 3 Nov</b>
5 nights, 1 device
<b>29 Dec – 3 Jan</b>
5 nights, 1 device' "English: a range in one month, across months and years, and ongoing; nothing follows, so no empty line"
case $CAP in *'<pre>'*) lw_fail "a <pre> block is back: $CAP" ;; esac
month pl
lw_expect_eq "$CAP" '🏠 12 nocy w listopadzie, 5 pobytów:
<b>od 24 lis, trwa</b>
3 noce, 3 urządzenia
<b>14–18 lis</b>
4 noce, 2 urządzenia
<b>4–6 lis</b>
2 noce, 1 urządzenie
<b>29 paź – 3 lis</b>
5 nocy, 1 urządzenie
<b>29 gru – 3 sty</b>
5 nocy, 1 urządzenie' "Polish: the same ranges"

# --- the boundaries of a range (R86a, D322): November of one year to November of the next is not one month,
# and a stay that starts and ends on one day, with times as the recorder gives them, shows that day once
printf 'S\tstay\t2026-11-14 20:00\t2026-11-14 22:30\t0\t1\t0\t0\nS\tstay\t2025-11-28 20:00\t2026-11-03 09:55\t340\t1\t0\t0\n' >/tmp/st.txt
month_fix /tmp/st.txt
month en
case $CAP in *'<b>14 Nov</b>
0 nights, 1 device
<b>28 Nov – 3 Nov</b>
340 nights, 1 device') ;; *) lw_fail "a same-day stay and November to November: $CAP" ;; esac
case $CAP in *'14–14'*) lw_fail "a same-day stay shows a range of one day: $CAP" ;; esac

# --- the empty line stands between the stays (with "+n more") and what follows, and only then (R86a, D322)
printf 'S\tstay\t2026-11-20\t2026-11-21\t1\t1\t0\t0\nS\tstay\t2026-11-17\t2026-11-18\t1\t1\t0\t0\nS\tstay\t2026-11-14\t2026-11-15\t1\t1\t0\t0\nS\tstay\t2026-11-11\t2026-11-12\t1\t1\t0\t0\nS\tstay\t2026-11-08\t2026-11-09\t1\t1\t0\t0\nS\tstay\t2026-11-05\t2026-11-06\t1\t1\t0\t0\nS\tstay\t2026-11-02\t2026-11-03\t1\t1\t0\t0\n' >/tmp/st.txt
month_fix /tmp/st.txt 2026-11-10
month en
lw_expect_eq "$CAP" '🏠 12 nights in November, across 7 stays:
<b>20–21 Nov</b>
1 night, 1 device
<b>17–18 Nov</b>
1 night, 1 device
<b>14–15 Nov</b>
1 night, 1 device
<b>11–12 Nov</b>
1 night, 1 device
<b>8–9 Nov</b>
1 night, 1 device
+2 more stays (CSV)

Short visits: 10 Nov.' "a visit follows the stays and the +n more line: one empty line"
month_fix /tmp/st.txt '' 2026-11-16
month en
case $CAP in *'+2 more stays (CSV)

No data: 16 Nov 22–07.') ;; *) lw_fail "a gap follows the stays: $CAP" ;; esac
printf 'S\tvisit\t2026-11-10\t2026-11-10\t0\t1\t0\t0\n' >/tmp/vi.txt
{
    echo '## calendar 2026-11'
    printf 'M\t2026-11\t0\t0\t1\t2026-10\t-\n'
    printf 'D\t2026-11-30\tfuture\n'
    echo '## stays 2026-11'
    cat /tmp/vi.txt
    echo '## gaps'
} >/tmp/fix.multi
month en
lw_expect_eq "$CAP" '🏠 No stays in November
Short visits: 10 Nov.' "no stays: no colon, no empty line"
{ echo '## calendar 2026-11'; printf 'M\t2026-11\t0\t0\t0\t2026-10\t-\nD\t2026-11-30\tfuture\n'; echo '## stays 2026-11'; echo '## gaps'; } >/tmp/fix.multi
CAP=
nt_pres_month 2026-11
lw_expect_eq "$CAP" '🏠 No data for November' "no data: no colon"

# --- Polish plural forms of "urządzenie" (R86a, D323): 1, 2, 5, 12 and 22; nights 1, 2, 5, 12, 22 too
: >/tmp/st.txt
for n in 22 12 5 2 1; do
    printf 'S\tstay\t2026-11-%02d\t2026-11-%02d\t%s\t%s\t0\t0\n' "$((n % 20 + 2))" "$((n % 20 + 3))" "$n" "$n" >>/tmp/st.txt
done
month_fix /tmp/st.txt
month pl
for want in '22 noce, 22 urządzenia' '12 nocy, 12 urządzeń' '5 nocy, 5 urządzeń' '2 noce, 2 urządzenia' '1 noc, 1 urządzenie'; do
    case $CAP in *"$want"*) ;; *) lw_fail "Polish plural '$want' missing: $CAP" ;; esac
done
month_fix /tmp/st.txt
month en
for want in '22 nights, 22 devices' '2 nights, 2 devices' '1 night, 1 device'; do
    case $CAP in *"$want"*) ;; *) lw_fail "English plural '$want' missing: $CAP" ;; esac
done

year_fix() {
    {
        echo '## calendar 2025-12 12'
        for m in 2025-12 2026-01 2026-02 2026-03 2026-04 2026-05 2026-06 2026-07 2026-08 2026-09 2026-10 2026-11; do
            printf 'M\t%s\t30\t12\t1\t-\t-\n' "$m"
            printf 'D\t%s-01\tstay\n' "$m"
        done
        printf 'D\t2026-11-28\tstay\n'
        echo '## stays 366'
        printf 'S\tstay\t2026-11-29 20:00\t\t122\t122\t0\t0\n'
        for i in 1 2 3 4 5 6 7 8 9 10 11; do
            printf 'S\tstay\t2026-%02d-28 22:00\t2026-%02d-03 09:55\t122\t122\t0\t0\n' "$i" "$((i + 1))"
        done | sort -r
        for i in 1 2 3 4 5; do printf 'S\tvisit\t2026-%02d-%02d\t2026-%02d-%02d\t0\t1\t0\t0\n' "$i" "$((i + 20))" "$i" "$((i + 20))"; done | sort -r
        echo '## gaps'
        for i in 1 2 3 4 5; do printf 'G\t2026-%02d-28 22\t2026-%02d-10 06\t9\n' "$i" "$((i + 1))"; done
    } >/tmp/fix.multi
}
# --- the dictionary's own text is escaped before the tags go round it (R37g): a made-up dictionary "xx" with
# <, > and & in every text of the stays, visits, no-data, hint, "+n more" and heading lines
raw_left() { printf '%s\n' "$1" | sed 's|</\{0,1\}b>||g' | grep -Eq '[<>]|&([^alg]|$)|&[alg][^mt]'; }
cat >/tmp/xx.sed <<'EOS'
s/^time\.months\t.*/time.months\tJa\&n Fe<b Ma>r Ap\&r Ma<y Ju>n Ju\&l Au<g Se>p Oc\&t No<v De>c/
s/^pres\.head\.some\t.*/pres.head.some\t{1} \& {2} <i>, {3}:/
s/^pres\.ongoing\t.*/pres.ongoing\tsince {1}, <ongoing> \& more/
s/^pres\.stay\.counts\t.*/pres.stay.counts\t{1} \& {2} <c>/
s/^pres\.nights\.\(one\|few\|many\)\t.*/pres.nights.\1\t{1} <n>/
s/^pres\.devices\.\(one\|few\|many\)\t.*/pres.devices.\1\t{1} >d/
s/^pres\.stays\.\(one\|few\|many\)\t.*/pres.stays.\1\t{1} <s>/
s/^pres\.stays\.more\.\(one\|few\|many\)\t.*/pres.stays.more.\1\t+{1} \& <more>/
s/^pres\.visits\t.*/pres.visits\tVisits \& {1} <v>/
s/^pres\.nd\t.*/pres.nd\tGaps \& {1} <g>/
s/^pres\.more\t.*/pres.more\t+{1} <m> \& n/
s/^pres\.hint\.day\t.*/pres.hint.day\tDay \& {1} <h>/
EOS
sed -f /tmp/xx.sed /usr/share/lw/lang/en.txt >/usr/share/lw/lang/xx.txt
printf 'S\tstay\t2026-11-24\t\t3\t3\t0\t0\nS\tstay\t2026-10-29\t2026-11-03\t5\t1\t0\t0\nS\tstay\t2026-11-12\t2026-11-13\t1\t1\t0\t0\nS\tstay\t2026-11-10\t2026-11-11\t1\t1\t0\t0\nS\tstay\t2026-11-08\t2026-11-09\t1\t1\t0\t0\nS\tstay\t2026-11-06\t2026-11-07\t1\t1\t0\t0\n' >/tmp/st.txt
{
    echo '## calendar 2026-11'
    printf 'M\t2026-11\t12\t6\t1\t2026-10\t-\nD\t2026-11-25\tstay\n'
    echo '## stays 2026-11'
    cat /tmp/st.txt
    for i in 1 2 3 4 5; do printf 'S\tvisit\t2026-11-%02d\t2026-11-%02d\t0\t1\t0\t0\n' "$((i + 14))" "$((i + 14))"; done | sort -r
    echo '## gaps'
    for i in 1 2 3 4 5; do printf 'G\t2026-11-%02d 22\t2026-11-%02d 06\t9\n' "$((i * 4))" "$((i * 4 + 1))"; done
} >/tmp/fix.multi
month xx
case $CAP in *'<b>since 24 No&lt;v, &lt;ongoing&gt; &amp; more</b>'*) ;; *) lw_fail "the ongoing text is not escaped: $CAP" ;; esac
! raw_left "$CAP" || lw_fail "a raw <, > or & is left in the month caption: $CAP"
for want in '&lt;n&gt;' '&gt;d' '+1 &amp; &lt;more&gt;' 'Visits &amp;' 'Gaps &amp;' 'Day &amp;' '&lt;m&gt; &amp; n' '29 Oc&amp;t'; do
    case $CAP in *"$want"*) ;; *) lw_fail "'$want' is not escaped in: $CAP" ;; esac
done
year_fix
NT_LANG=xx
nt_pres_reset
nt_pres_load
CAP=
nt_pres_year
! raw_left "$CAP" || lw_fail "a raw <, > or & is left in the Year caption: $CAP"
case $CAP in *'&lt;s&gt;:'*) ;; *) lw_fail "the Year heading is not escaped: $CAP" ;; esac
rm -f /usr/share/lw/lang/xx.txt

# --- the worst case in every shipped dictionary (D234, R51): a made-up dictionary "zz" with the longest
# month word of the shipped one in every place of a month (abbreviation, "in <month>"), a month of an earlier
# year (the year follows the name), ten stays (five shown) across a month border with 122 nights and 122 devices, three of
# the five visits and gaps, a two-digit hint day, and the "+n more" of each list
longest() { # longest WORDS: the word with the most bytes
    best=
    for w in $1; do
        [ "$(printf '%s' "$w" | wc -c)" -le "$(printf '%s' "$best" | wc -c)" ] || best=$w
    done
    printf '%s' "$best"
}
mkzz() { # mkzz CODE: zz is the dictionary CODE with the longest month word everywhere
    la=$(longest "$(nt_t time.months)")
    lf=$(longest "$(nt_t time.monthfull)")
    li=$(longest "$(nt_t time.monthin)")
    rep() { for _i in 1 2 3 4 5 6 7 8 9 10 11 12; do printf '%s ' "$1"; done; }
    awk -F'\t' -v OFS='\t' -v a="$(rep "$la")" -v f="$(rep "$lf")" -v i="$(rep "$li")" '
        $1 == "time.months" { $2 = a } $1 == "time.monthfull" { $2 = f } $1 == "time.monthin" { $2 = i } { print }' \
        "/usr/share/lw/lang/$1.txt" >/usr/share/lw/lang/zz.txt
}
month_worst_fix() {
    : >/tmp/st.txt
    for i in 1 2 3 4 5 6 7 8 9 10; do
        printf 'S\tstay\t2025-%02d-28 22:00\t2025-%02d-03 09:55\t122\t122\t0\t0\n' "$((12 - i))" "$((13 - i))" >>/tmp/st.txt
    done
    {
        echo '## calendar 2025-12'
        printf 'M\t2025-12\t120\t10\t1\t2025-11\t-\nD\t2025-12-28\tstay\n'
        echo '## stays 2025-12'
        cat /tmp/st.txt
        for i in 1 2 3 4 5; do printf 'S\tvisit\t2025-12-%02d\t2025-12-%02d\t0\t1\t0\t0\n' "$((i + 20))" "$((i + 20))"; done | sort -r
        echo '## gaps'
        for i in 1 2 3 4 5; do printf 'G\t2025-12-%02d 22\t2025-12-%02d 06\t9\n' "$((i * 4 + 6))" "$((i * 4 + 7))"; done
    } >/tmp/fix.multi
}
# worst_check LABEL STAYS_MORE (the stays beyond five): the caption in CAP has all of its parts before it is measured; the lines are
# the heading, five stays of two lines, "+n more stays", an empty line, visits, no-data and the hint
worst_check() {
    lines=$(printf '%s\n' "$CAP" | wc -l | tr -d ' ')
    [ "$lines" = 16 ] || lw_fail "$1: the caption has $lines lines, not 16: $CAP"
    lw_expect_eq "$(printf '%s\n' "$CAP" | grep -c '^<b>')" 5 "$1: five stays"
    case $(printf '%s\n' "$CAP" | sed -n 12p) in *"+$2"*) ;; *) lw_fail "$1: no +$2 more stays on line 12: $CAP" ;; esac
    lw_expect_eq "$(printf '%s\n' "$CAP" | sed -n 13p)" "" "$1: the empty line"
    for ln in 14 15; do
        lw_expect_eq "$(printf '%s\n' "$CAP" | sed -n ${ln}p | tr -cd ,)" ",,," "$1: three entries and an overflow on line $ln"
        case $(printf '%s\n' "$CAP" | sed -n ${ln}p) in *+2*) ;; *) lw_fail "$1: no +2 overflow on line $ln: $CAP" ;; esac
    done
    case $(printf '%s\n' "$CAP" | sed -n 16p) in *28.1*) ;; *) lw_fail "$1: no two-digit hint day on the last line: $CAP" ;; esac
}
for code in $(nt_lang_codes); do
    NT_LANG=$code
    mkzz "$code"
    month_worst_fix
    month zz 2025-12
    case $(printf '%s\n' "$CAP" | sed -n 1p) in *2025*) ;; *) lw_fail "$code month: the heading has no year of the earlier year: $CAP" ;; esac
    worst_check "$code month" 5
    n=$(cap_bytes)
    [ "$n" -le "$NT_CAPTION_MAX" ] || lw_fail "$code: the worst-case month caption has $n bytes, the limit is $NT_CAPTION_MAX: $CAP"
    echo "$code: the worst-case month caption has $n bytes with markup (limit $NT_CAPTION_MAX)" >&2
    year_fix
    NT_LANG=zz
    nt_pres_reset
    nt_pres_load
    CAP=
    nt_pres_year
    worst_check "$code Year" 7
    n=$(cap_bytes)
    [ "$n" -le "$NT_CAPTION_MAX" ] || lw_fail "$code: the worst-case Year caption has $n bytes, the limit is $NT_CAPTION_MAX: $CAP"
    echo "$code: the worst-case Year caption has $n bytes with markup (limit $NT_CAPTION_MAX)" >&2
done
rm -f /usr/share/lw/lang/zz.txt
echo ok

# R104o, R104p, R104q: the guard turns the rotated log into one gzip piece in /root/log/ on every run, at
# any level of free space; the piece names carry a sequence number, so the order never depends on the
# clock; the pieces have a cap that depends on the image (1 024 KiB with Tailscale, 3 072 KiB without) and
# the newest piece always stays; a gzip that fails keeps the rotated log and leaves no temp file; the
# pieces and the live log together are the whole history. The guard's own removal of pieces (R104c) is
# here too.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/space/helpers.inc
. /fw/tests/space/helpers.inc

exp() { lw_expect_eq "$1" "$2" "$3"; }
L=/root/openwrt.log
D=/root/log
KIB=1024

# fresh [ts]: an image without Tailscale, or with it (the service's file is what tells them apart)
fresh() {
    sp_setup
    rm -rf "$D" /usr/sbin/lw-tailscale
    if [ "${1:-}" = ts ]; then
        printf '#!/bin/sh\nexit 0\n' >/usr/sbin/lw-tailscale
        chmod 755 /usr/sbin/lw-tailscale
    fi
    lw_df_free 2000
}
# pieces: the names in $D, one line
pieces() { ls "$D" 2>/dev/null | tr '\n' ' ' | sed 's/ $//'; }
# bigpiece N SIZE: a file of SIZE bytes with the name of piece number N
bigpiece() {
    mkdir -p "$D"
    head -c "$2" /dev/zero >"$D/$(printf 'log-%06d.gz' "$1")"
}
# rotate: what logread does at the limit: the live log becomes the .old file and a new one starts
rotate() {
    mv "$L" "$L.old"
    : >"$L"
}
# failgzip: a gzip that fails, first in the PATH of the next command that uses FAILPATH
mkdir -p "$T/failbin"
printf '#!/bin/sh\nexit 1\n' >"$T/failbin/gzip"
chmod 755 "$T/failbin/gzip"
FAILPATH=$T/failbin:$PATH

# --- one piece per rotated log, the rotated log gone, no line, no temp file
fresh
printf 'a1\na2\na3\n' >"$L.old"
printf 'live\n' >"$L"
lw-space
exp "$(pieces)" log-000001.gz "the piece"
[ ! -e "$L.old" ] || lw_fail "the rotated log stays after it was archived"
exp "$(zcat "$D/log-000001.gz" | tr '\n' ' ')" "a1 a2 a3 " "what the piece holds"
exp "$(cat "$L")" live "the live log is not touched"
exp "$(sp_nlines)" 0 "no log line for a routine archive"
exp "$(lw_df_calls)" 1 "one question for the free space"
exp "$(sp_exists /tmp/lw-space.cooldown /tmp/lw-space.arch-logged)" "" "no marker"
# the next rotation is the next piece
printf 'b1\n' >"$L.old"
lw-space
exp "$(pieces)" "log-000001.gz log-000002.gz" "two pieces"
exp "$(zcat "$D"/*.gz | tr '\n' ' ')" "a1 a2 a3 b1 " "the pieces in the order of the rotations"

# --- nothing to archive: no write at all, not even the directory
fresh
echo keep >"$L"
sp_listing >"$T/before.list"
lw-space
sp_listing >"$T/after.list"
cmp -s "$T/before.list" "$T/after.list" || lw_fail "a run with no rotated log wrote to flash"
[ ! -e "$D" ] || lw_fail "the directory of the pieces was made with nothing to archive"
# an empty rotated log is no history: it goes, and there is no empty piece
: >"$L.old"
lw-space
[ ! -e "$L.old" ] || lw_fail "an empty rotated log stays"
exp "$(pieces)" "" "no piece of an empty file"

# --- the archive is made in the cooldown and with a df that fails: it needs no reading of the space
fresh
echo x >"$L.old"
lw_df_free fail
lw-space
exp "$(pieces)" log-000001.gz "a piece with a df that fails"
echo y >"$L.old"
lw_df_free 300
echo "900 300" >/tmp/lw-space.cooldown
lw-space
exp "$(pieces)" "log-000001.gz log-000002.gz" "a piece in the cooldown"

# --- the order is the number in the name, never the clock, and a leading zero is no octal (08, 09)
fresh
for n in 7 8 9; do bigpiece "$n" 100; done
touch -d '2030-01-01 00:00:00' "$D/log-000007.gz"
touch -d '2020-01-01 00:00:00' "$D/log-000009.gz"
echo x >"$L.old"
lw-space
exp "$(pieces)" "log-000007.gz log-000008.gz log-000009.gz log-000010.gz" "the number after 9 is 10, whatever the times say"
# the guard takes the lowest number first, although its time is the newest
lw_df_free 500 1100
lw-space
exp "$(pieces)" "log-000008.gz log-000009.gz log-000010.gz" "the guard takes the lowest number first"
exp "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed pieces=1, now 1100 KiB free" "the line of the guard"
# the cap drops the oldest by number too: a piece of 2 MiB with the time of the newest and the lowest number
fresh ts
bigpiece 1 $((600 * KIB))
bigpiece 2 $((600 * KIB))
touch -d '2030-01-01 00:00:00' "$D/log-000001.gz"
touch -d '2020-01-01 00:00:00' "$D/log-000002.gz"
echo x >"$L.old"
lw-space
exp "$(pieces)" "log-000002.gz log-000003.gz" "the cap dropped number 1 although its time is the newest"

# --- R104p: the cap, 3 072 KiB without Tailscale, 1 024 KiB with it; the new piece is a few bytes
fresh
for n in 1 2 3 4 5 6 7 8 9 10 11; do bigpiece "$n" $((300 * KIB)); done
echo x >"$L.old"
lw-space
exp "$(pieces)" "log-000002.gz log-000003.gz log-000004.gz log-000005.gz log-000006.gz log-000007.gz log-000008.gz log-000009.gz log-000010.gz log-000011.gz log-000012.gz" "3 300 KiB without Tailscale: one piece goes, 3 000 KiB stay"
fresh ts
for n in 1 2 3 4 5 6 7 8 9 10 11; do bigpiece "$n" $((300 * KIB)); done
echo x >"$L.old"
lw-space
exp "$(pieces)" "log-000009.gz log-000010.gz log-000011.gz log-000012.gz" "3 300 KiB with Tailscale: the three newest of 300 KiB and the new one stay"
# a total under the cap loses nothing
fresh ts
bigpiece 1 $((400 * KIB))
bigpiece 2 $((400 * KIB))
echo x >"$L.old"
lw-space
exp "$(pieces)" "log-000001.gz log-000002.gz log-000003.gz" "800 KiB with Tailscale: nothing goes"
# the newest piece stays when it alone is over the cap (a log of random bytes does not compress)
fresh ts
bigpiece 1 $((300 * KIB))
bigpiece 2 $((300 * KIB))
head -c $((1500 * KIB)) /dev/urandom >"$L.old"
lw-space
exp "$(pieces)" log-000003.gz "the newest piece stays, over the cap, and everything older went"
[ "$(wc -c <"$D/log-000003.gz")" -gt $((1024 * KIB)) ] || lw_fail "the test piece is not over the cap"
# the same size without Tailscale fits and keeps the others
fresh
bigpiece 1 $((300 * KIB))
bigpiece 2 $((300 * KIB))
head -c $((1500 * KIB)) /dev/urandom >"$L.old"
lw-space
exp "$(pieces)" "log-000001.gz log-000002.gz log-000003.gz" "1 500 KiB and two pieces of 300 KiB fit 3 072 KiB"

# --- R104q: a gzip that fails keeps the rotated log, leaves no temp file and says so once per boot
fresh
echo old-history >"$L.old"
PATH=$FAILPATH lw-space
exp "$(cat "$L.old.arch")" old-history "the rotated log, under the guard's own name, after a failed gzip"
exp "$(sp_exists "$L.old")" "" "the .old name is free for the next rotation"
exp "$(ls -A "$D" | wc -l | tr -d ' ')" 0 "no piece and no temp file after a failed gzip"
PATH=$FAILPATH lw-space
exp "$(sp_nlines)" 1 "one line per boot for a failed archive"
exp "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "cannot archive the rotated log, it stays until it can" "the line"
# the next run, with a working gzip, archives it
lw-space
exp "$(pieces)" log-000001.gz "archived by the next run"
exp "$(zcat "$D/log-000001.gz")" old-history "the content kept"
exp "$(sp_exists "$L.old" "$L.old.arch")" "" "the rotated log after the retry"
# a directory that cannot be made keeps it too
fresh
echo old-history >"$L.old"
echo not-a-directory >"$D"
lw-space
exp "$(cat "$L.old")" old-history "the rotated log when the directory cannot be made"
exp "$(sp_nlines)" 1 "the line when the directory cannot be made"
# the guard removes a rotated log that stays, as before, after the pieces (R104c)
fresh
bigpiece 1 100
bigpiece 2 100
bigpiece 3 100
echo old-history >"$L.old"
lw_df_free 500 600 700 800 1100
PATH=$FAILPATH lw-space
exp "$(sp_exists "$L.old" "$L.old.arch")" "" "the rotated log is the last step of level 1 before the SMS dumps"
exp "$(pieces)" "" "all pieces went first"
exp "$(sp_lines | sed -n '2p' | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed pieces=3 log.old, now 1100 KiB free" "the line names the pieces and the log"

# --- R104q: a rotation by logread while gzip runs makes a new .old, which survives and is the next piece
fresh
REALGZ=$(command -v gzip)
mkdir -p "$T/rotbin"
printf '#!/bin/sh\nprintf "new1\\n" >%s.old\nexec %s "$@"\n' "$L" "$REALGZ" >"$T/rotbin/gzip"
chmod 755 "$T/rotbin/gzip"
echo first >"$L.old"
PATH=$T/rotbin:$PATH lw-space
exp "$(zcat "$D/log-000001.gz")" first "the piece of the file that was rotated before"
exp "$(cat "$L.old" 2>/dev/null)" new1 "the .old of the rotation during the gzip"
lw-space
exp "$(zcat "$D"/*.gz | tr '\n' ' ')" "first new1 " "the new .old is the next piece"
# a copy left under the guard's name by a run that stopped is older history: it is packed first
fresh
echo left >"$L.old.arch"
echo newer >"$L.old"
lw-space
exp "$(zcat "$D"/*.gz | tr '\n' ' ')" "left newer " "the leftover first, then the rotated log"
exp "$(sp_exists "$L.old" "$L.old.arch")" "" "both packed"
# under pressure with a gzip that fails, the leftover goes before the newer rotated log
fresh
echo left >"$L.old.arch"
echo newer >"$L.old"
lw_df_free 500 1100
PATH=$FAILPATH lw-space
exp "$(sp_exists "$L.old" "$L.old.arch")" "$L.old" "the leftover went first, the newer one stayed"
exp "$(sp_lines | sed -n '2p' | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed log.old, now 1100 KiB free" "the line"

# --- R104c: the guard removes the oldest piece first, one at a time, and stops at the target
fresh
for n in 1 2 3 4 5 6; do bigpiece "$n" 100; done
lw_df_free 500 600 700 1100
lw-space
exp "$(pieces)" "log-000004.gz log-000005.gz log-000006.gz" "three pieces went, the target was reached"
exp "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay low (500 KiB free), removed pieces=3, now 1100 KiB free" "the line"
exp "$(lw_df_calls)" 4 "a reading before and after each piece"
# a reading that fails stops it
fresh
for n in 1 2 3; do bigpiece "$n" 100; done
lw_df_free 500 fail
lw-space
exp "$(pieces)" "log-000002.gz log-000003.gz" "one piece, then the failing df stopped the step"
# the other kinds of file in the directory are no pieces
fresh
bigpiece 1 100
echo x >"$D/notes.txt"
echo x >"$D/log-1.gz"
echo x >"$D/log-000002.gz.old"
lw_df_free 500 1100
lw-space
exp "$(pieces)" "log-000002.gz.old log-1.gz notes.txt" "only the files of the piece names go"

# --- the whole history: pieces in order, then the live log, for a scripted run of rotations; the clock
# runs backwards and one run in the middle has a gzip that fails
fresh
: >"$L"
want=
k=1
while [ "$k" -le 8 ]; do
    for j in 1 2 3; do
        echo "r$k-$j" >>"$L"
        want="$want r$k-$j"
    done
    rotate
    if [ "$k" = 4 ]; then
        PATH=$FAILPATH lw-space
        [ -e "$L.old.arch" ] || lw_fail "a failed archive lost the rotated log"
    fi
    lw-space
    for f in "$D"/*.gz; do [ ! -e "$f" ] || touch -d "@$((2000000000 - k * 100000))" "$f"; done
    k=$((k + 1))
done
echo tail >>"$L"
want="$want tail"
exp "$(
    zcat "$D"/*.gz
    cat "$L"
)" "$(printf '%s\n' $want)" "the history of the pieces and the live log"
exp "$(pieces | wc -w | tr -d ' ')" 8 "a piece per rotation"
exp "$(sp_exists "$L.old" "$L.old.arch")" "" "no rotated log left"
echo ok

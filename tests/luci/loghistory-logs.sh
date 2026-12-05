# The program behind the LuCI tab Log History, /usr/libexec/lw-loghistory-action (SPEC R116 to R116a, R109d, D396): `info` from
# metadata, and the log history download: the pieces in order, then the rotated files and the live log, every line once, also
# when a rotation or an archiving runs during the request; a damaged piece left out and counted; empty sources; the memory
# check; the size announced before the bytes; nothing of the request left in RAM, after a good end, a refusal or a kill.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/luci/loghistory.inc
. /fw/tests/luci/loghistory.inc
lh_hooks
BASEPATH=$PATH

# --- calls the page never makes ------------------------------------------------------------------------------
lh_world
for args in '' 'status' 'info now' 'logs now' 'bundle x' 'sms 1' 'INFO' 'logs bundle'; do
    # shellcheck disable=SC2086
    act $args
    lw_expect_eq "$RC" 2 "usage exit of '$args'"
    lw_expect_eq "$(wc -c <"$T/out" | tr -d ' ')" 0 "usage: nothing on stdout for '$args'"
    case $ERR in *"usage: lw-loghistory-action"*) ;; *) lw_fail "no usage line for '$args'" ;; esac
done

# --- info with nothing: a name from the HOSTNAME with only safe characters, no pieces, no archive ------------------------
info
lw_expect_eq "$(jv '@.host')" "My-Router-1" "the HOSTNAME as a file name part"
lw_expect_eq "$(jv '@.date')" "$(date +%Y%m%d)" "the router's date"
lw_expect_eq "$(jv '@.logs.pieces')" 0 "no pieces"
lw_expect_eq "$(jv '@.logs.damaged')" 0 "no damaged piece"
lw_expect_eq "$(jv '@.logs.oldest')" "" "no oldest entry"
lw_expect_eq "$(jv '@.sms.files')" 0 "no SMS archive"
lw_expect_eq "$(jv '@.sms.last')" "" "no SMS time"
lw_expect_eq "$(jv '@.last.kind')" "" "nothing downloaded yet"

# --- info with pieces, rotated files and an archive: sizes and times from the files, the one piece decoded for the time -----
lh_piece 1 1 20
lh_piece 2 21 40
lh_piece 3 41 60
lh_lines 61 70 >"$L.old"
lh_lines 71 80 >"$L"
mkdir -p "$SMSD"
echo '{"msg":[]}' >"$SMSD/20261102-041000.json"
echo '{"msg":[]}' >"$SMSD/20261204-041000.json"
echo '{"msg":[]}' >"$SMSD/notes.txt"
info
lw_expect_eq "$(jv '@.logs.pieces')" 3 "three pieces"
want=$(($(wc -c <"$D/log-000001.gz") + $(wc -c <"$D/log-000002.gz") + $(wc -c <"$D/log-000003.gz") + $(wc -c <"$L.old") + $(wc -c <"$L")))
lw_expect_eq "$(jv '@.logs.bytes')" "$want" "the size is the pieces and the log files"
lw_expect_eq "$(jv '@.logs.oldest')" "2026-12-05 10:00" "the oldest entry is the first line of the oldest piece"
lw_expect_eq "$(jv '@.sms.files')" 3 "every file of the archive"
lw_expect_eq "$(jv '@.sms.last')" "2026-12-04 04:10" "the newest dump by its name"
# a file with a name of its own is dated by its modification time
rm -f "$SMSD"/2026*
touch -d '2026-11-30 03:20:00' "$SMSD/notes.txt"
info
lw_expect_eq "$(jv '@.sms.last')" "2026-11-30 03:20" "a file with no dump name is dated by its time"
rm -f "$SMSD/notes.txt"
# an empty piece counts as damaged in the metadata; the oldest entry comes from the first piece that decodes
: >"$D/log-000001.gz"
info
lw_expect_eq "$(jv '@.logs.damaged')" 1 "an empty piece counts as damaged"
lw_expect_eq "$(jv '@.logs.oldest')" "2026-12-05 10:00" "the oldest entry comes from the first piece that decodes"
lh_piece 1 1 20
# with no pieces the oldest entry is the first line of the rotated or the live log
rm -rf "$D"
info
lw_expect_eq "$(jv '@.logs.pieces')" 0 "no pieces"
lw_expect_eq "$(jv '@.logs.oldest')" "2026-12-05 10:01" "the first line of the rotated log"
rm -f "$L.old"
info
lw_expect_eq "$(jv '@.logs.oldest')" "2026-12-05 10:01" "the first line of the live log"
printf 'no time here\n' >"$L"
info
lw_expect_eq "$(jv '@.logs.oldest')" "" "a first line of another form gives no time"

# --- reading changes nothing and asks nothing of the modem or the network (R109d) -----------------------------------------
lh_world
mkdir -p "$T/failbin"
for t in sms_tool ping tailscale uqmi; do
    printf '#!/bin/sh\necho "%s $*" >>%s\nexit 99\n' "$t" "$T/forbidden" >"$T/failbin/$t"
    chmod 755 "$T/failbin/$t"
done
lh_piece 1 1 20
lh_lines 21 30 >"$L"
mkdir -p "$SMSD"
echo '{"msg":[]}' >"$SMSD/20261204-041000.json"
find /etc /root -type f -exec ls -l --time-style=full-iso {} + 2>/dev/null | sort >"$T/before"
PATH=$T/failbin:$BASEPATH info
find /etc /root -type f -exec ls -l --time-style=full-iso {} + 2>/dev/null | sort >"$T/after"
cmp -s "$T/before" "$T/after" || lw_fail "info changed the files of /etc or /root"
[ ! -e "$T/forbidden" ] || lw_fail "info called the modem or the network: $(cat "$T/forbidden")"

# --- logs: the pieces in order, then .old.arch, .old, the live log, every line once ---------------------------------------
lh_world
lh_piece 1 1 20
lh_piece 2 21 40
lh_piece 3 41 60
lh_lines 61 70 >"$L.old.arch"
lh_lines 71 80 >"$L.old"
lh_lines 81 90 >"$L"
PATH=$T/failbin:$BASEPATH act logs
lw_expect_eq "$RC" 0 "logs: exit"
lw_expect_eq "$(head -c 2 "$T/out" | hexdump -e '2/1 "%02x"')" 1f8b "the file is gzip (magic)"
lw_expect_eq "$(lh_zcat_numbers "$T/out")" "$(lh_seq 1 90)" "every line once, in order"
lw_expect_eq "$(lh_work)" "" "nothing of the request is left in RAM"
[ ! -e "$T/forbidden" ] || lw_fail "the download called the modem or the network"
sent=$(wc -c <"$T/out" | tr -d ' ')
info
lw_expect_eq "$(jv '@.last.kind')" logs "the announcement names the download"
lw_expect_eq "$(jv '@.last.bytes')" "$sent" "the announced size is the size that was sent"
lw_expect_eq "$(jv '@.last.damaged')" 0 "no piece was left out"
lw_expect_eq "$(jv '@.last.error')" "" "no error"

# --- with no pieces: the current log only -----------------------------------------------------------------------------------
rm -rf "$D" "$L.old.arch" "$L.old"
act logs
lw_expect_eq "$RC" 0 "logs without pieces: exit"
lw_expect_eq "$(lh_zcat_numbers "$T/out")" "$(lh_seq 81 90)" "the live log alone"

# --- a damaged piece is left out and counted; a piece that has no bytes too ------------------------------------------------
lh_world
lh_piece 1 1 20
lh_piece 2 21 40
lh_piece 3 41 60
lh_piece 4 61 80
lh_lines 81 90 >"$L"
head -c 40 "$D/log-000002.gz" >"$T/cut"
cp "$T/cut" "$D/log-000002.gz"
: >"$D/log-000004.gz"
act logs
lw_expect_eq "$RC" 0 "damaged: exit"
lw_expect_eq "$(lh_zcat_numbers "$T/out")" "$(lh_seq 1 20)$(lh_seq 41 60)$(lh_seq 81 90)" "the readable pieces and the live log, in order"
info
lw_expect_eq "$(jv '@.last.damaged')" 2 "two pieces left out and counted"
# a piece that is gzip but has a changed byte in the middle (the checksum fails)
lh_world
lh_piece 1 1 20
awk 'BEGIN { srand(7); for (i = 1; i <= 4000; i++) printf "Sat Dec  5 11:00:00 2026 daemon.notice lw-x: line %d %d%d%d\n", i + 100, rand() * 1e9, rand() * 1e9, rand() * 1e9 }' | gzip -c >"$D/log-000002.gz"
lh_lines 61 70 >"$L"
size=$(wc -c <"$D/log-000002.gz")
{ head -c $((size / 2)) "$D/log-000002.gz"; printf 'Z'; tail -c +$((size / 2 + 2)) "$D/log-000002.gz"; } >"$T/flip"
cp "$T/flip" "$D/log-000002.gz"
act logs
lw_expect_eq "$RC" 0 "a piece with a wrong checksum: exit"
lw_expect_eq "$(lh_zcat_numbers "$T/out")" "$(lh_seq 1 20)$(lh_seq 61 70)" "a piece that does not decode is left out"
info
lw_expect_eq "$(jv '@.last.damaged')" 1 "and counted"

# --- empty sources: nothing to send, a refusal with its code, no output -----------------------------------------------------
lh_world
act logs
lw_expect_eq "$RC" 1 "no log at all: refused"
lw_expect_eq "$(wc -c <"$T/out" | tr -d ' ')" 0 "nothing on stdout"
info
lw_expect_eq "$(jv '@.last.error')" empty "the code is empty"
lw_expect_eq "$(jv '@.last.bytes')" 0 "nothing announced"
: >"$L"
act logs
lw_expect_eq "$RC" 1 "an empty live log: refused"
lw_expect_eq "$(lh_work)" "" "nothing left"
rm -f "$L"
mkdir -p "$D"
act logs
lw_expect_eq "$RC" 1 "an empty directory of pieces: refused"

# --- not enough memory: refused with its code, nothing built ---------------------------------------------------------------
lh_world
lh_piece 1 1 20
lh_lines 21 30 >"$L"
printf 'MemTotal: 100000 kB\nMemFree: 2000 kB\nMemAvailable: 3000 kB\nCached: 500 kB\n' >"$T/meminfo"
LW_LOGHISTORY_MEMINFO=$T/meminfo act logs
lw_expect_eq "$RC" 1 "too little memory: refused"
lw_expect_eq "$(wc -c <"$T/out" | tr -d ' ')" 0 "nothing on stdout"
lw_expect_eq "$(lh_work)" "" "nothing built"
info
lw_expect_eq "$(jv '@.last.error')" ram "the code is ram"
# a kernel with no MemAvailable: MemFree and Cached count
printf 'MemTotal: 100000 kB\nMemFree: 60000 kB\nCached: 20000 kB\n' >"$T/meminfo"
LW_LOGHISTORY_MEMINFO=$T/meminfo act logs
lw_expect_eq "$RC" 0 "memory by MemFree and Cached: allowed"
printf 'MemTotal: 100000 kB\nMemFree: 7000 kB\nMemAvailable: 8000 kB\n' >"$T/meminfo"
LW_LOGHISTORY_MEMINFO=$T/meminfo act logs
lw_expect_eq "$RC" 1 "the reserve of 8 MiB is kept"
printf 'nothing useful\n' >"$T/meminfo"
LW_LOGHISTORY_MEMINFO=$T/meminfo act logs
lw_expect_eq "$RC" 1 "an unreadable meminfo: refused, not guessed"

# --- an archiving and a rotation during the request change nothing in the result ---------------------------------------------------
# (1) the guard archives the rotated log while the request starts: sp_pack moves the new piece into place and removes
# `.old.arch` only after that. The guard holds its lock for the whole run, and the request takes the same lock for its copy,
# so it copies before or after the archiving, never between the two steps (the lines of `.old.arch` once, not twice)
mkdir -p "$T/slowbin"
cat >"$T/slowbin/rm" <<'WRAP'
#!/bin/sh
case "$*" in *.old.arch*) sleep 2 ;; esac
exec /bin/rm "$@"
WRAP
chmod 755 "$T/slowbin/rm"
lh_guard() { # SECONDS: the guard archives with a slow rm of .old.arch, or only holds its lock for SECONDS
    (
        exec 9>/tmp/lw-space.lock
        flock -x 9
        if [ "$1" = hold ]; then
            sleep "$2"
        else
            PATH=$T/slowbin:$PATH
            . /usr/lib/lw/common.sh
            . /usr/lib/lw/space.sh
            sp_archive
        fi
    ) &
    LH_GUARD=$!
}
lh_world
lh_piece 1 1 20
lh_lines 21 40 >"$L.old.arch"
lh_lines 41 50 >"$L"
lh_guard archive
n=0
until [ -f "$D/log-000002.gz" ] || [ "$n" -gt 200000 ]; do n=$((n + 1)); done
[ -f "$L.old.arch" ] || lw_fail "the guard was not between the move and the removal"
act logs
wait "$LH_GUARD" || :
lw_expect_eq "$RC" 0 "archiving between the move and the removal: exit"
[ ! -e "$L.old.arch" ] || lw_fail "the guard did not finish"
lw_expect_eq "$(lh_zcat_numbers "$T/out")" "$(lh_seq 1 50)" "archiving between the move and the removal: every line once, in order"
# a guard that holds its lock for longer than the request waits for it: the request ends `busy`, nothing left (and
# the request lets go of the lock as soon as it has copied: the next case, the first one above, copies after a guard)
lh_world
lh_piece 1 1 20
lh_lines 21 30 >"$L"
lh_guard hold 4
LW_LOGHISTORY_SPACE_WAIT=1 act logs
kill "$LH_GUARD" 2>/dev/null || :
wait "$LH_GUARD" 2>/dev/null || :
lw_expect_eq "$RC" 1 "the guard holds its lock too long: refused"
lw_expect_eq "$(wc -c <"$T/out" | tr -d ' ')" 0 "nothing on stdout"
info
lw_expect_eq "$(jv '@.last.error')" busy "the code is busy"
lw_expect_eq "$(lh_work)" "" "nothing left"
# (2) a rotation during the copy: the live log becomes .old and a new live log starts (what logread does)
lh_world
lh_piece 1 1 20
lh_lines 21 40 >"$L"
lh_lines 41 45 >"$T/newlive"
lh_hook cp "mv $L $L.old; /bin/cp $T/newlive $L"
PATH=$T/hookbin:$BASEPATH act logs
lw_expect_eq "$RC" 0 "rotation during the copy: exit"
[ -f "$L.old" ] || lw_fail "the hook did not rotate"
lw_expect_eq "$(lh_zcat_numbers "$T/out")" "$(lh_seq 1 45)" "rotation during the copy: every line once, in order"
# (3) a rotation and an archiving after the files are copied (the first gzip of the build): the result is the lines of the start
lh_world
lh_piece 1 1 20
lh_lines 21 40 >"$L.old"
lh_lines 41 50 >"$L"
lh_lines 51 55 >"$T/newlive"
lh_hook gzip "lw-space; mv $L $L.old; /bin/cp $T/newlive $L"
PATH=$T/hookbin:$BASEPATH act logs
lw_expect_eq "$RC" 0 "change during the build: exit"
[ -f "$D/log-000002.gz" ] && [ -f "$L.old" ] || lw_fail "the hook did not run"
lw_expect_eq "$(lh_zcat_numbers "$T/out")" "$(lh_seq 1 50)" "change during the build: the lines of the start of the request, each once"

# --- a request that never gets a stable copy gives up with its code ----------------------------------------------------------------------
lh_world
lh_piece 1 1 20
lh_lines 21 30 >"$L"
mkdir -p "$T/churnbin"
cat >"$T/churnbin/cp" <<WRAP
#!/bin/sh
/bin/cp "\$@"
n=\$(cat $T/cps 2>/dev/null || echo 0)
echo \$((n + 1)) >$T/cps
/bin/cp $D/log-000001.gz \$(printf "$D/log-%06d.gz" \$((900000 + n)))
WRAP
chmod 755 "$T/churnbin/cp"
PATH=$T/churnbin:$BASEPATH act logs
lw_expect_eq "$RC" 1 "log files that change on every copy: refused"
info
lw_expect_eq "$(jv '@.last.error')" busy "the code is busy"
lw_expect_eq "$(lh_work)" "" "nothing left"

# --- the work directory: gone after a good end, and no file is on disk while the bytes are sent ---------------------------------------
lh_world
mkdir -p "$D"
head -c 300000 /dev/urandom | gzip -c >"$D/log-000001.gz"
lh_lines 1 10 >"$L"
mkfifo "$T/fifo"
sleep 30 <>"$T/fifo" &
holder=$!
"$ACT" logs >"$T/fifo" 2>/dev/null &
req=$!
n=0
until grep -q '^logs ' /tmp/lw-loghistory.last 2>/dev/null || [ "$n" -gt 20 ]; do
    sleep 1
    n=$((n + 1))
done
sleep 1
kill -0 "$req" 2>/dev/null || lw_fail "the request ended before its bytes were read: the test needs a bigger file"
lw_expect_eq "$(lh_work)" "" "while the bytes are sent no work directory is left"
lw_expect_eq "$(find /tmp -name 'lw-loghistory.last.new.*' | wc -l | tr -d ' ')" 0 "and no temp file of the announcement"
kill -9 "$req" 2>/dev/null || :
for p in $(ps | awk '$0 ~ /cat/ && $0 !~ /awk/ { print $1 }'); do kill -9 "$p" 2>/dev/null || :; done
kill "$holder" 2>/dev/null || :
wait 2>/dev/null || :
lw_expect_eq "$(lh_work)" "" "after a killed request nothing is left"
rm -f "$T/fifo"
act logs
lw_expect_eq "$RC" 0 "the next download works"

# --- a request killed while it builds leaves a work directory that the next call removes ---------------------------------------------------
lh_world
lh_piece 1 1 20
lh_lines 21 30 >"$L"
lh_hook cp "sleep 30"
PATH=$T/hookbin:$BASEPATH "$ACT" logs >/dev/null 2>&1 &
req=$!
n=0
until [ -n "$(lh_work)" ] && [ ! -e "$T/hook" ] || [ "$n" -gt 20 ]; do sleep 1; n=$((n + 1)); done
[ -n "$(lh_work)" ] || lw_fail "no work directory while the request builds"
kill -9 "$req"
for p in $(ps | awk '$0 ~ /sleep 30/ && $0 !~ /awk/ { print $1 }'); do kill -9 "$p" 2>/dev/null || :; done
wait 2>/dev/null || :
[ -n "$(lh_work)" ] || lw_fail "a kill -9 should leave the directory for the sweep"
info
lw_expect_eq "$(lh_work)" "" "the next info removes the work directory of a request that is gone"
act logs
lw_expect_eq "$RC" 0 "the next download works, the lock of the killed one is free"

# --- one download at a time: a second one is refused without touching what the first announced -----------------------------------------------
lh_world
lh_lines 1 10 >"$L"
(
    exec 9>/tmp/lw-loghistory.lock
    flock -x 9
    rc=0
    LW_LOGHISTORY_WAIT=1 "$ACT" logs >"$T/out2" 2>/dev/null || rc=$?
    echo "$rc" >"$T/rc2"
)
lw_expect_eq "$(cat "$T/rc2")" 1 "a download while another holds the lock: refused"
lw_expect_eq "$(wc -c <"$T/out2" | tr -d ' ')" 0 "nothing sent"
[ ! -e /tmp/lw-loghistory.last ] || lw_fail "the refused call changed what the running download announced"
echo ok

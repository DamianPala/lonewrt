# R104a, R104: a df that fails, prints nothing or prints no number leaves everything as it is, with at most
# one line per boot; missing directories and files (an image without Tailscale, a first start with
# nothing on flash) are no error; a second guard while one runs does nothing.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/space/helpers.inc
. /fw/tests/space/helpers.inc

# --- R104a
for answer in fail garbage empty; do
    sp_setup
    sp_plant
    rm -f /root/openwrt.log.old    # archiving a rotated log needs no reading of the free space (R104o)
    sp_listing >"$T/before.list"
    lw_df_free "$answer"
    lw-space || lw_fail "the guard failed with a df that answers '$answer'"
    lw-space
    sp_listing >"$T/after.list"
    cmp -s "$T/before.list" "$T/after.list" || lw_fail "files changed with a df that answers '$answer'"
    lw_expect_eq "$(sp_nlines)" 1 "log lines for two runs with '$answer'"
    lw_expect_eq "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "cannot read the free space of /overlay, nothing was removed" "the line for '$answer'"
done
# the next boot says it once more
lw_reboot_sim
lw-space
lw_expect_eq "$(sp_nlines)" 2 "one line per boot"
# a number that is not whole, a number with a sign: not a reading either
for answer in 12.5 -300 x1; do
    sp_setup
    sp_plant
    lw_df_free "$answer"
    lw-space
    [ -e /root/sms-archive/dump-1.json ] || lw_fail "'$answer' was taken for a reading"
done

# --- nothing there at all: no log file in the settings, no directories, no presence program
sp_setup
: >/etc/config/system
uci -q add system system >/dev/null
uci -q commit system
lw_df_free 300
rc=0
lw-space 2>"$T/err" || rc=$?
lw_expect_eq "$rc" 0 "exit code with nothing to remove"
[ ! -s "$T/err" ] || { cat "$T/err" >&2; lw_fail "the guard wrote to stderr with nothing to remove"; }
lw_expect_eq "$(sp_lines | sed 's/^[0-9]* lw-space: //')" "overlay still low (300 KiB free) after the cleaning" "only the still-low line"
# the same with a log file in the settings that does not exist
sp_setup
lw_df_free 300
rc=0
lw-space 2>"$T/err" || rc=$?
lw_expect_eq "$rc" 0 "exit code with a log that is not there"
[ ! -s "$T/err" ] || { cat "$T/err" >&2; lw_fail "stderr with a log that is not there"; }
# no recorder
sp_setup
sp_plant
mv /usr/sbin/lw-presence /usr/sbin/lw-presence.off
lw_df_free 300
lw-space 2>"$T/err" || lw_fail "the guard failed without the recorder"
[ ! -s "$T/err" ] || lw_fail "stderr without the recorder"
lw_expect_eq "$(sp_months)" "202511 202512 202601 202602 202603" "months without the recorder"
mv /usr/sbin/lw-presence.off /usr/sbin/lw-presence

# --- two guards: the lock
sp_setup
sp_plant
sp_listing >"$T/before.list"
flock /tmp/lw-space.lock sleep 20 &
holder=$!
sleep 1
lw_df_free 300
lw-space || lw_fail "the second guard failed"
lw_expect_eq "$(lw_df_calls)" 0 "the second guard asked for the free space"
sp_listing >"$T/after.list"
cmp -s "$T/before.list" "$T/after.list" || lw_fail "the second guard changed files"
lw_expect_eq "$(sp_nlines)" 0 "the second guard wrote a line"
kill "$holder" 2>/dev/null || :
echo ok

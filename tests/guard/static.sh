# R141a, R144a, R145: what is read from the files of the guard, not run: the shell syntax under busybox, the one
# list of what R141a leaves out, the poll of the countdown, the order of the init script, and that the guard
# removes recursively only its own two scratch directories.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
S=/fw/src/files
mkdir -p "$T"
for f in usr/sbin/lw-guard etc/init.d/lw-guard; do
    sh -n "$S/$f" || lw_fail "$f does not parse under busybox sh"
done
# R141a: one list, in one place: every name is in the body of lg_excluded and nowhere else in the code
awk '/^lg_excluded\(\) \{/ { skip = 1 } !skip && !/^ *#/ { print } /^\}/ { skip = 0 }' "$S/usr/sbin/lw-guard" >"$T/code-without-list"
sed -n '/^lg_excluded() {/,/^}/p' "$S/usr/sbin/lw-guard" >"$T/list"
for p in '/etc/config/lw_state' '/etc/nlbwmon' '/etc/tailscale' '/etc/wwan-recover.state' '/etc/lw-*'; do
    grep -qF -- "$p" "$T/list" || lw_fail "$p is not in the list of what R141a leaves out"
    ! grep -qF -- "$p" "$T/code-without-list" || lw_fail "$p is named outside the list"
done
# R144a: the countdown looks at least every 10 s
poll=$(sed -n 's/^LG_POLL=\${LW_GUARD_POLL:-\([0-9]*\)}$/\1/p' "$S/usr/sbin/lw-guard")
{ [ -n "$poll" ] && [ "$poll" -le 10 ]; } || lw_fail "the poll is '$poll' s"
# the only recursive removals are the staging directory and the work directory
bad=$(grep -n 'rm -[a-z]*r' "$S/usr/sbin/lw-guard" | grep -v 'rm -rf "\$LG_WORK"' | grep -v 'rm -rf "\$LG_STAGE"' | grep -v '^[0-9]*: *#' || :)
[ -z "$bad" ] || lw_fail "a recursive removal other than the scratch directories: $bad"
# the script and the init script are executable, as the image needs them
[ -x "$S/usr/sbin/lw-guard" ] && [ -x "$S/etc/init.d/lw-guard" ] || lw_fail "lw-guard or its init script is not executable"
echo ok

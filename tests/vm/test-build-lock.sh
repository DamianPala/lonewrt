#!/usr/bin/env bash
# Host-only regression test for the shared VM build lock. No ImageBuilder or QEMU.
set -euo pipefail
VMDIR=$(cd "$(dirname "$0")" && pwd)
scratch=$(mktemp -d "${TMPDIR:-/var/tmp}/lwvm-lock.XXXXXX")
runner=
cleanup() {
    if [ -n "$runner" ]; then
        kill -TERM "$runner" 2>/dev/null || true
        if [ -s "$scratch/worker.pid" ]; then
            kill -TERM "$(cat "$scratch/worker.pid")" 2>/dev/null || true
        fi
        wait "$runner" 2>/dev/null || true
    fi
    rm -r -- "$scratch"
}
trap cleanup EXIT

fail() { echo "FAIL $*" >&2; exit 1; }

await_file() {
    local end=$((SECONDS + 5))
    until [ -s "$1" ]; do
        [ "$SECONDS" -lt "$end" ] || fail "timed out waiting for $1"
        sleep 0.05
    done
}

vm=$scratch/repo/tests/vm
mkdir -p "$vm" "$scratch/cache"
ln -s "$scratch/cache" "$scratch/cache-alias"
cp "$VMDIR/"{96-lan6.sh,run-all.sh,build-lock.bash} "$vm/"
cat >"$vm/lib.sh" <<'STUB'
set -euo pipefail
VMDIR=$(cd "$(dirname "$0")" && pwd)
FW=$VMDIR/../..
VMWORK=$LWVM_WORK
vm_init() { exit 0; }
vm_cleanup() { :; }
STUB
cat >"$vm/build-image.sh" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=tests/vm/build-lock.bash
source "$(dirname "$0")/build-lock.bash"

build() {
    case ${1:-} in
        nested)
            LWVM_WORK=$HARNESS/cache-alias "$0" leaf
            ;;
        leaf) echo nested-ok ;;
        slow)
            # A descendant of the build worker must receive TERM and must never own the lock.
            bash -c '
                [ ! -e "/proc/$BASHPID/fd/9" ] || exit 1
                trap "echo stopped >\"$HARNESS/stopped\"; exit" TERM
                echo "$$" >"$HARNESS/worker.pid"
                while :; do sleep 1; done
            '
            ;;
        *)
            mkdir -p "$HARNESS/result"
            touch "$HARNESS/result/disk.img"
            echo stub >"$HARNESS/result/overlay.txt"
            echo "$HARNESS/result"
            ;;
    esac
}
vm_locked_build "$LWVM_WORK" build "$@"
STUB
chmod +x "$vm/build-image.sh"

export HARNESS=$scratch LWVM_WORK=$scratch/cache LW_WORK=$scratch/cache
export LWVM_BUILD_LOCK=$LWVM_WORK/build.lock
unset LWVM_IMAGE_DIR LWVM_BUILD_LOCK_OWNER

# This used to self-deadlock when the scenario's optional lock named the shared lock.
timeout -k 1s 5s "$vm/96-lan6.sh" >"$scratch/lan6.out" ||
    fail "standalone LAN6 build (exit $?)"
grep -q 'ok    image build' "$scratch/lan6.out" || fail "LAN6 did not use the stub image"
echo "PASS standalone LAN6 delegates locking to the builder"

# An alias for the same shared directory must not take a second lock in the nested builder.
timeout -k 1s 5s "$vm/build-image.sh" nested >"$scratch/nested.out" ||
    fail "nested builder (exit $?)"
grep -qx nested-ok "$scratch/nested.out" || fail "nested builder did not complete"
echo "PASS nested build reuses the outer lock across a cache symlink"

"$vm/run-all.sh" -j 2 lan6 >"$scratch/runner.out"
grep -q 'ok    image of the runner' "$LWVM_WORK/logs/96-lan6.log" ||
    fail "runner did not publish the scenario log at the usual path"
echo "PASS runner publishes logs at the usual path"

# Interrupt the build before the runner reaches the scenario.
"$vm/run-all.sh" --overlay slow lan6 >"$scratch/runner.out" 2>&1 &
runner=$!
await_file "$scratch/worker.pid"
rc=0
timeout -k 1s 0.5s "$vm/build-image.sh" leaf >"$scratch/waiter.out" 2>&1 || rc=$?
[ "$rc" -eq 124 ] || fail "concurrent builder did not wait (exit $rc)"
grep -q 'waiting for the shared ImageBuilder lock' "$scratch/waiter.out" ||
    fail "concurrent builder did not report contention"
kill -TERM "$runner"
await_file "$scratch/stopped"
rc=0
wait "$runner" || rc=$?
runner=
[ "$rc" -eq 130 ] || fail "interrupted runner exited $rc"
flock -w 2 "$LWVM_BUILD_LOCK" true || fail "interrupted build left the lock held"
echo "PASS runner interrupt stops build descendants and releases the lock"

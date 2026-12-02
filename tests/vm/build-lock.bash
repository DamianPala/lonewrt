# Both VM image builders mutate the same ImageBuilder.
# shellcheck shell=bash
vm_locked_build() {
    local dir=$1 lock=$1/build.lock owner=$BASHPID
    shift
    # A nested builder sharing this cache runs under the outer builder's lock.
    if [[ "$lock" -ef /proc/${LWVM_BUILD_LOCK_OWNER:-0}/fd/9 ]]; then
        "$@"
        return
    fi
    mkdir -p "$dir"
    exec 9>"$lock"
    if ! flock -n 9; then
        echo "VM build: waiting for the shared ImageBuilder lock ($lock)" >&2
        flock 9
    fi
    (
        # Keep the descriptor in the lock owner only, even if a build starts a detached child.
        exec 9>&-
        export LWVM_BUILD_LOCK_OWNER=$owner
        "$@"
    )
    exec 9>&-
}

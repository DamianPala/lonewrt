# Helpers for the host tests of the kept sms_tool source (tests/smstool/[0-9][0-9]-*.sh), sourced by bash.
# shellcheck shell=bash disable=SC2034  # the variables are used by the tests that source this file
set -euo pipefail

FW="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

fail() {
    echo "$*" >&2
    exit 1
}

# build_tool OUT [CC_FLAGS...]: the kept source of third_party/sms_tool with the host gcc. The
# default flags are AddressSanitizer and UBSan with no recovery: a report ends the tool non-zero.
build_tool() {
    local out=$1
    shift
    command -v gcc >/dev/null || fail "tests/smstool needs gcc with AddressSanitizer (apt: gcc, libasan)"
    local flags=("$@")
    [ "${#flags[@]}" -gt 0 ] || flags=(-O1 -g "-fsanitize=address,undefined" -fno-sanitize-recover=all -fno-omit-frame-pointer)
    local src=$FW/third_party/sms_tool
    gcc -Wall "${flags[@]}" -o "$out" "$src/sms_main.c" "$src/pdu_lib/pdu.c" "$src/pdu_lib/ucs2_to_utf8.c" -lm \
        2>"$out.log" || { cat "$out.log" >&2; fail "sms_tool did not compile (is libasan installed?)"; }
}

# scratch NAME: a temporary directory for this test, removed when it ends
scratch() {
    local base=${TMPDIR:-/var/tmp}
    SCRATCH=$(mktemp -d "$base/smstool-$1.XXXXXX")
    trap 'rm -rf -- "$SCRATCH"' EXIT
}

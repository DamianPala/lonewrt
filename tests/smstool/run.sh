#!/usr/bin/env bash
# Run the host-side tests of the kept sms_tool source (tests/smstool/[0-9][0-9]-*.sh) in order, one
# PASS/FAIL line each, like tests/skill/run.sh. They compile third_party/sms_tool with the host gcc and
# AddressSanitizer and UBSan, and play the modem on a pty (python3): no router, no network, no root, no
# SDK. Exit code 1 when any test failed.
set -euo pipefail
FW="$(cd "$(dirname "$0")/../.." && pwd)"
fail=0
for t in "$FW"/tests/smstool/[0-9][0-9]-*.sh; do
    if out=$("$t" 2>&1); then
        echo "PASS ${t#"$FW"/} ${out##*$'\n'}"
    else
        echo "FAIL ${t#"$FW"/}"
        printf '%s\n' "$out" | tail -n 20 | sed 's/^/    /'
        fail=1
    fi
done
exit "$fail"

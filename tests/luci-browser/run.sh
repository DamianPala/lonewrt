#!/usr/bin/env bash
# Run the host-side browser tests of the LuCI page (tests/luci-browser/[0-9][0-9]-*.sh) in order, one
# PASS/FAIL/SKIP line each, like tests/configurator/run.sh. They need agent-browser and the rootfs of
# ./fetch-deps.sh (its luci.js) and print SKIP without them. Exit code 1 when any test failed.
set -euo pipefail
FW="$(cd "$(dirname "$0")/../.." && pwd)"
fail=0
for t in "$FW"/tests/luci-browser/[0-9][0-9]-*.sh; do
    if out=$("$t" 2>&1); then
        last=${out##*$'\n'}
        if [[ $last == SKIP* ]]; then
            echo "SKIP ${t#"$FW"/} (${last#SKIP: })"
        else
            echo "PASS ${t#"$FW"/} $last"
        fi
    else
        echo "FAIL ${t#"$FW"/}"
        printf '%s\n' "$out" | tail -n 20 | sed 's/^/    /'
        fail=1
    fi
done
exit "$fail"

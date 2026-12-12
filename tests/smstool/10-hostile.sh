#!/usr/bin/env bash
# R138d: see smstool_test.py (area hostile). The kept source runs with AddressSanitizer and UBSan.
# shellcheck source=tests/smstool/lib.bash
source "$(dirname "$0")/lib.bash"
scratch hostile
build_tool "$SCRATCH/sms_tool"
python3 -I "$FW/tests/smstool/smstool_test.py" "$SCRATCH/sms_tool" hostile

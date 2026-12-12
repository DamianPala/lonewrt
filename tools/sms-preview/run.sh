#!/usr/bin/env bash
# The picture of an SMS thread with the router, as a phone shows it (made-up data), for the README.
#   tools/sms-preview/run.sh [OUT.png]     default docs/img/sms-remote.png
# Environment: SMP_ZOOM (default 1.75: the 412 px phone becomes 721 px), SMP_THEME (dark, the default, or light). Needs python3 and agent-browser
# (the one of tests/luci-browser/). The texts of chat.json are the router's own; test.sh checks them against the
# scripts. Laptop only; nothing here goes to a router or into the image.
set -euo pipefail

FW="$(cd "$(dirname "$0")/../.." && pwd)"
HERE=$FW/tools/sms-preview
out=${1:-$FW/docs/img/sms-remote.png}
zoom=${SMP_ZOOM:-1.75}
ab=$(command -v agent-browser || echo "$HOME/.local/bin/agent-browser")
[ -x "$ab" ] || { echo "sms-preview: agent-browser is needed" >&2; exit 1; }

work=$(mktemp -d)
session=smp-$$
trap '"$ab" --session "$session" close >/dev/null 2>&1 || true; rm -rf -- "$work"' EXIT
python3 -I "$HERE/render.py" "$HERE/chat.json" "$zoom" "${SMP_THEME:-dark}" >"$work/chat.html"
"$ab" --session "$session" --allow-file-access set viewport 900 1400 >/dev/null
"$ab" --session "$session" --allow-file-access open "file://$work/chat.html" >/dev/null
mkdir -p "$(dirname "$out")"
"$ab" --session "$session" --allow-file-access screenshot '#phone' "$out" >/dev/null
echo "$out"

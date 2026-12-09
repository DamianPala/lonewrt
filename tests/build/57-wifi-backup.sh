#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
path=etc/lw-wifi-backup/networks.json
grep -Fxq "/$path" src/files/lib/upgrade/keep.d/lw-wifi-backup
grep -Fq "test -f /$path && echo $path" skills/lonewrt/SKILL.md
python3 - <<'PY'
import json
from pathlib import Path

acl = json.loads(Path("src/files/usr/share/rpcd/acl.d/lw-wifi-backup.json").read_text())
group = acl["lw-wifi-backup"]
assert group["read"] == {"ubus": {"lw-wifi-backup": ["read"]}}
assert group["write"] == {"ubus": {"lw-wifi-backup": ["add", "remove", "move", "edit", "scan", "now", "back", "test"]}}
PY
echo ok

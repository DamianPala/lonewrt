#!/usr/bin/env bash
# R59h, D359: run both documented archive commands with an isolated router filesystem and df.
# shellcheck source=tests/build/lib.bash
source "$(dirname "$0")/../build/lib.bash"
scratch keep-archive

python3 - "$FW" "$SCRATCH" <<'PY'
import os
import random
import re
import shlex
import subprocess
import sys
import tarfile
from pathlib import Path

repo, scratch = map(Path, sys.argv[1:])
bin_dir = scratch / "bin"
bin_dir.mkdir()
for name, script in {
    "nlbw": "exit 1",
    "df": (
        'set -- "$K1_TMP"/lw-ts-keep.*\n'
        'tar -tzf "$1" >/dev/null || exit 1\n'
        'printf "Filesystem 1024-blocks Used Available Capacity Mounted on\\n"\n'
        'printf "tmpfs 100 20 %s 20%% /tmp\\n" "$K1_FREE"'
    ),
}.items():
    tool = bin_dir / name
    tool.write_text(f"#!/bin/sh\n{script}\n")
    tool.chmod(0o755)

root = scratch / "root"
(root / "etc/tailscale").mkdir(parents=True)
(root / "etc/tailscale/tailscaled.state").write_bytes(random.Random(0).randbytes(4096))
wifi_list = Path("etc/lw-wifi-backup/networks.json")
(root / wifi_list).parent.mkdir(mode=0o700)
(root / wifi_list).touch(mode=0o600)
bot = root / "etc/lw-notify"
(bot / "queue").mkdir(parents=True)
for name in ("devnames", "names", "lastbal", "started", "data-since", "no-2g", "queue/fake",
             "reset-note", "reboot", "keyboard"):
    (bot / name).touch()

errors = []
for doc in ("skills/lonewrt/SKILL.md", "docs/tailscale.md"):
    blocks = re.findall(r"```sh\n(.*?)```", (repo / doc).read_text(), re.S)
    block, = (block for block in blocks if "archive=$(mktemp /tmp/lw-ts-keep." in block)
    commands = shlex.split(block)
    if commands[3] != "&&":
        errors.append(f"{doc} can start a flash after the archive command fails")
    archive_command = commands[2]
    archive_command = archive_command.replace("-C / etc/tailscale", f"-C {root} etc/tailscale")
    archive_command = re.sub(r"(?<=test -[df] )/", f"{root}/", archive_command)
    for free in ("1", "100"):
        tmp = scratch / f"{Path(doc).stem}-{free}"
        tmp.mkdir()
        command = archive_command.replace("/tmp/lw-ts-keep.", f"{tmp}/lw-ts-keep.")
        env = dict(os.environ, PATH=f"{bin_dir}:{os.environ['PATH']}",
                   K1_FREE=free, K1_TMP=str(tmp))
        result = subprocess.run(["sh", "-c", command], capture_output=True, text=True, env=env)
        if free == "1":
            if result.returncode == 0 or "kept" in result.stdout.splitlines():
                errors.append(f"{doc} accepted an archive with no space left for its second copy")
            continue
        if result.returncode != 0 or "kept" not in result.stdout.splitlines():
            errors.append(f"{doc} did not accept an archive with space for its second copy")
            continue
        with tarfile.open(tmp / "lw-ts-keep.tar.gz") as archive:
            wifi_modes = [m.mode for m in archive.getmembers() if m.name == str(wifi_list)]
            if wifi_modes != [0o600]:
                errors.append(f"{doc} must keep the backup Wi-Fi list with mode 0600")
            kept = {name.removeprefix("etc/lw-notify/") for name in archive.getnames()
                    if name.startswith("etc/lw-notify/")}
        if kept != {"devnames", "names", "data-since", "no-2g", "started"}:
            errors.append(f"{doc} archived the wrong bot files: {sorted(kept)}")
if errors:
    sys.exit("\n".join(errors))
print("both archives keep durable files and require space for the second copy")
PY

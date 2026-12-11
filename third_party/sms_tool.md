# sms_tool provenance

`third_party/sms_tool/` is the unchanged contents of [obsy/sms_tool](https://github.com/obsy/sms_tool) at commit `6d84013450b17ed6567eab42c55d820b17e52e7e` (2026-11-13).
Its licence is Apache-2.0, kept as `sms_tool/LICENSE-2.0.txt`; lonewrt's root licence does not replace it.

1. Archive: https://github.com/obsy/sms_tool/archive/6d84013450b17ed6567eab42c55d820b17e52e7e.tar.gz
2. Archive SHA-256: `ec087d9471b5c735c1ee2a34fc98f646b649f9278aadbaae7208f4183074969a`.
3. Package recipe: `tools/sms-tool/Makefile`, adapted only for version and kept source from [OpenWrt packages](https://github.com/openwrt/packages/blob/9e2f5d8e57f12a79ca90cd40d38452047fcb4e40/utils/sms-tool/Makefile) (`openwrt-25.12`, original recipe SHA-256 `7c34c028924c412549932bf5689c565403e1a6b4271657e21afcf4b5cd502d9d`).

The package recipe retains the feed authors' copyright notices and GPL-2.0 licence, kept in `tools/sms-tool/COPYING`; lonewrt's root licence does not replace it.

Rebuild with `tools/build-sms-tool.sh` (SPEC R138b, D474).
The script verifies the archive and compares every kept file before compiling a verified snapshot.
It uses the release SDK hash from [OpenWrt's sha256sums](https://downloads.openwrt.org/releases/25.12.6/targets/ipq40xx/generic/sha256sums), builds offline under bubblewrap without the host home, and writes the package to `$LW_WORK/dl/extra/` (default `work/dl/extra/`) and its checksum to `$LW_SMS_SDK_WORK/` (default `${TMPDIR:-/var/tmp}/sdk/`).
SDK downloads, unpacked SDK and source snapshots remain there for inspection.
`CONFIG_SIGNED_PACKAGES=n` avoids a machine-specific signing key; `deps.lst` authenticates the published package by SHA-256, as for the other extra packages.

The build host needs the SDK prerequisites, including ncurses development headers.
On a host without system headers, set `LW_SMS_HOST_DEPS` to an unpacked dependency tree (default `$LW_SMS_SDK_WORK/host-deps`).
For example, the build recorded for this pin used Ubuntu's `libncurses-dev_6.6+20251231-1_amd64.deb`, downloaded from `https://archive.ubuntu.com/ubuntu/pool/main/n/ncurses/`, SHA-256 `cb56b906b248df7aa5d55952480aadd5f3dae173bfbc6c71fadd12429af447f4` (compared with the host's apt metadata) and extracted with `dpkg-deb -x` into that tree, without installing anything on the host.

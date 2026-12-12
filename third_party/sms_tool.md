# sms_tool provenance

`third_party/sms_tool/` is the contents of [obsy/sms_tool](https://github.com/obsy/sms_tool) at commit `6d84013450b17ed6567eab42c55d820b17e52e7e` (2026-11-13), with the three changes below to the list of received SMS (`sms_tool -s ME -j recv`) and nothing else (SPEC R138b, D482).
Its licence is Apache-2.0, kept as `sms_tool/LICENSE-2.0.txt`; lonewrt's root licence does not replace it.

1. Archive: https://github.com/obsy/sms_tool/archive/6d84013450b17ed6567eab42c55d820b17e52e7e.tar.gz
2. Archive SHA-256: `ec087d9471b5c735c1ee2a34fc98f646b649f9278aadbaae7208f4183074969a`.
3. Changes by lonewrt, in three files; each says `Changed by lonewrt` in its header (Apache License 2.0, section 4), and `tools/build-sms-tool.sh` stops unless every other file equals the archive. `send`, `ussd`, `at`, `delete`, `status`, the option parsing and the serial code are as upstream wrote them.
    - `sms_main.c`, verb `recv` only: a PDU line is cut at its CR and LF, and decoded only when it is whole hex that fits the 256-octet buffer (else the entry `"error":"error decoding pdu"`, as for any PDU that fails to decode, R138d); the list of messages is limited to its 1024 slots; the sender and the time stamp are written by `print_json_string` (`"`, `\`, control characters and bytes above `~` escaped, as `content` is) and a raw entry (`-r -j`) is closed with `}` and holds its line without CR and LF (R138e); each decoded JSON entry has `"epoch"` after `"timestamp"` (R138f).
    - `pdu_lib/pdu.c`: `pdu_decode` checks every offset (SMSC, sender length and octets, PID, DCS, time stamp, user data header, user data length) against the size of the PDU and returns a negative number when one fails; an alphanumeric sender of length 0 decodes to an empty sender instead of reading `phone[-1]`; `DecodePDUMessage_GSM_7bit` reads nothing from an empty buffer; `G7bitToAscii` stays inside its temporary buffer and reads no octet past its input (R138d). `pdu_decode` itself is now a thin call of the new `pdu_decode_zone`, which also returns the zone of the time stamp octet: sign in bit 3, quarter hours, an octet that is not BCD gives zone 0 (R138f, 3GPP TS 23.040, 9.2.3.11).
    - `pdu_lib/pdu.h`: the declaration of `pdu_decode_zone`.
    Tests: `tests/smstool/run.sh` (AddressSanitizer and UBSan on the host, SPEC R138d to R138f). The reason: the final review of 0.14.0 fed the unchanged source an SMS with an empty alphanumeric sender and a user data length larger than its PDU, and AddressSanitizer reported reads outside the buffers.
4. Package recipe: `tools/sms-tool/Makefile`, adapted only for version, package release (`r2` since the changes above) and kept source from [OpenWrt packages](https://github.com/openwrt/packages/blob/9e2f5d8e57f12a79ca90cd40d38452047fcb4e40/utils/sms-tool/Makefile) (`openwrt-25.12`, original recipe SHA-256 `7c34c028924c412549932bf5689c565403e1a6b4271657e21afcf4b5cd502d9d`).

The package recipe retains the feed authors' copyright notices and GPL-2.0 licence, kept in `tools/sms-tool/COPYING`; lonewrt's root licence does not replace it.

Rebuild with `tools/build-sms-tool.sh` (SPEC R138b, D474, D482).
The script verifies the archive and compares every kept file except the three changed ones with it before compiling a verified snapshot.
It uses the release SDK hash from [OpenWrt's sha256sums](https://downloads.openwrt.org/releases/25.12.6/targets/ipq40xx/generic/sha256sums), builds offline under bubblewrap without the host home, and writes the package to `$LW_WORK/dl/extra/` (default `work/dl/extra/`) and its checksum to `$LW_SMS_SDK_WORK/` (default `${TMPDIR:-/var/tmp}/sdk/`).
SDK downloads, unpacked SDK and source snapshots remain there for inspection.
`CONFIG_SIGNED_PACKAGES=n` avoids a machine-specific signing key; `deps.lst` authenticates the published package by SHA-256, as for the other extra packages.

The build host needs the SDK prerequisites, including ncurses development headers.
On a host without system headers, set `LW_SMS_HOST_DEPS` to an unpacked dependency tree (default `$LW_SMS_SDK_WORK/host-deps`).
For example, the build recorded for this pin used Ubuntu's `libncurses-dev_6.6+20251231-1_amd64.deb`, downloaded from `https://archive.ubuntu.com/ubuntu/pool/main/n/ncurses/`, SHA-256 `cb56b906b248df7aa5d55952480aadd5f3dae173bfbc6c71fadd12429af447f4` (compared with the host's apt metadata) and extracted with `dpkg-deb -x` into that tree, without installing anything on the host.

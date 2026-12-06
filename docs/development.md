# Development

## Build host

Linux x86_64 with `bash`, `python3`, `openssl`, `curl`, `tar`, `zstd`, `make`, `flock` (util-linux) and GNU awk.
Without `gawk`, `fetch-deps.sh` unpacks Ubuntu's, which needs `dpkg-deb` and glibc 2.38 or newer.
The tests need `bubblewrap`, `squashfs-tools`, `qrencode` and `zbar-tools` (without the last two the two host tests print `SKIP`); the VM bench also `qemu-system-x86_64` and `/dev/kvm`.
`build.sh` checks for its programs before it starts and names the missing one.
A build and the VM image also need the network: they fetch the `uqmi` package from the package feeds of the ImageBuilder to derive `qmi.sh` from it (SPEC R12d).

```sh
./build.sh --render-only mine tests/.out/overlay   # only the rendered rootfs overlay, no ImageBuilder
./fetch-deps.sh --help                       # download groups: ib extra gawk rootfs jpeg vm rescue
```

## Where things are

| Path | What | Git |
|---|---|---|
| `build.sh`, `src/render.py` | profile checks, overlay, ImageBuilder run | yes |
| `VERSION` | the release version, one line; the build puts it into `/etc/lw-build` (SPEC R3b), see Release below | yes |
| `qmi-handler.sh`, `qmi-edits/` | takes `/lib/netifd/proto/qmi.sh` from the `uqmi` package of the ImageBuilder and makes the edits of SPEC R12d: the `--network-scan` line dropped, the call negotiation block replaced by `qmi-edits/call.sh`, the functions of `qmi-edits/functions.sh` put in front of the teardown function (the IP family negotiation of R73 to R73o), the repair of profile 1 before the registration and three one-line changes. The build stops, naming the file and the anchor, unless the package file has the pinned sha256 (R12e, test knob `LW_QMI_SHA256`, which works only under the test suite that sets `LW_TESTS=1`: a build with it set any other way stops, R12g; `LW_WATCHCAT_SHA256` and `LW_WATCHCAT_INIT_SHA256` are the same for watchcat) and every anchor line is there exactly once; after `make image` it checks that the image's copy is the package's file with the edits (R12f). Sourced by `build.sh` and `tests/vm/build-image.sh`. The repository holds the anchors and lonewrt's own text only, no copy of the file (SPEC R12d, D82) | yes |
| `watchcat-handler.sh`, `src/files/usr/lib/lw/watchcat-family.sh` | takes `/usr/bin/watchcat.sh` and `/etc/init.d/watchcat` from the `watchcat` package of the ImageBuilder and adds five one-line edits (SPEC R14b, R14c): the worker loads the hook and runs `lw_wc_round` in place of its loop over the hosts, the init script reads the option `lw_family_check` and passes `LW_WATCHCAT_FAMILY=1` to the instance of an entry that has it. The family check itself is `watchcat-family.sh` (lonewrt's own file) over `probe.sh` and the IPv6 traffic measure `traffic.sh`, which `wwan-recover` shares. Same guards as for `qmi.sh`: both files pinned by sha256, every anchor exactly once, `sh -n`, and a check of the image's copies after `make image`. The repository holds no copy of the package's files; the tests derive them from the cached package. Sourced by `build.sh` and `tests/vm/build-image.sh` | yes |
| `pinned-packages.sh` | the checked copy of the third-party `.apk` files into an ImageBuilder, sourced by `build.sh` and `tests/vm/build-image.sh` | yes |
| `src/files/` | the files of the image (init scripts, `wwan-recover`, `lw-notify`, `uci-defaults/zz-lw-config`, cron, ...); the bot's texts are the dictionaries in `usr/share/lw/lang/` (`en.txt`, `pl.txt`), read by `usr/lib/lw/lang.sh`, and Settings is `usr/lib/lw/settings.sh` | yes |
| `src/files/www/luci-static/resources/lw/internet.js`, `view/status/internet.js`, `view/status/include/05_internet.js`, `src/files/usr/libexec/lw-internet-action` | the Overview widget Internet and Status > Internet (SPEC R109 to R111e): the widget and the page share one reader and the words of R110 in `lw/internet.js`; the program only reads the repair's records, the failure state, the signal log, the LTE quality record and `/etc/lw-build` (R109d); the ACL has one read call and no write part. The Balance and Speed test sections of the page are `lw/balance.js` (calls `lw-balance-action`: `state` read, `query` and `poll` write; SPEC R113 to R113d) and `lw/speedtest.js` with `src/files/usr/libexec/lw-speedtest-action` (`state` read, `start` write, a detached `run` that is in no ACL; R114 to R114b, R41c, R41d), each with its own ACL file (`lw-balance`, `lw-speedtest`); the menu entry depends on `lw-internet` only, each section asks the router once with the page's load (`session access`, scope `access-group`, the write part of its own group) whether the session may write, and an error or `false` means read only, so a session with read access only sees the sections without buttons. The speed test is the bot's own (one test at a time, one result in RAM in `/tmp/lw-notify`, started under one lock in `lib/lw/speedtest.sh`); a test started on the page is marked `speedtest.by`, posts nothing to the chat and shows in `/status` | yes |
| `src/files-tailscale/` | the files only an image with `TS_ENABLED='1'` gets (`lw-tailscale`, its init script, `/etc/config/tailscale`) | yes |
| `src/files/usr/share/lw/operators/` | operator presets, one data file per MCC-MNC (`29702`), see [operators.md](operators.md) | yes |
| `profiles/generic.conf` | the template profile and the list of all keys, see [profile.md](profile.md) | yes |
| `profiles/<name>.conf`, `profiles/<name>/` | your profiles and their SSH key files | no |
| `image/` | build output: `<name>-sysupgrade.bin`, `.manifest`, `<name>-passwords.txt` | no |
| `work/` | ImageBuilder, downloads, VM bench (`LW_WORK` moves it) | no |
| `fetch-deps.sh`, `deps.lst` | downloads with pinned sha256 | yes |
| `configurator/index.html` | the configurator: one file with inline style and script that writes a profile (SPEC R56 to R58a); it holds the release version it belongs to in the constant `LW_VERSION`, which moves with `VERSION` at a release (the test compares them). `.github/workflows/pages.yml` publishes it to GitHub Pages when a release is published (D123) | yes |
| `ci/github-run.sh` | the steps of a build run on GitHub: checks, dependencies, build, tests, files for the artifact, summary (SPEC R53 to R54). The workflow of the template repository only calls it, so a change here ships with the next release (D118) | yes |
| `skills/lonewrt/SKILL.md` | the agent skill: how a coding agent builds and flashes a person's image without showing a secret of the profile (SPEC R59 to R59i) | yes |
| `tests/` | tests; reports and scratch in `tests/.out/` | yes |
| `SPEC.md` | what the image does and why, with requirement ids (`R14`) and decision ids (`D3`) that the code comments cite | yes |
| `packages.md` | the packages in the image and the ones left out | yes |

## Tests

| Command | What it checks |
|---|---|
| `tests/run-all.sh [-j N] [area]` | the scripts of the image inside the official OpenWrt x86_64 rootfs (same busybox, `uci`, `jsonfilter`) under `bwrap`, with modem and network as stubs: recovery ladder, APN, SMS, notifications, first boot, the data session watcher (stand-ins for `uqmi`, `ip`, `sleep` and the signals to `udhcpc` in `tests/linkwatch/stubs/`), the QMI handler, and watchcat's family check (`tests/watchcat/`: the image's worker and init script, derived from the cached package, run beside the package's own with a stand-in `sleep` that moves the test clock, `ping` and `ifup`), and the translation of an IPv6-only session (`tests/clat/`: `lw-clat-check` against stand-ins for netifd's `ubus` with the stock 464xlat setup, the operator's DNS64 `nslookup`, `ip` rules and `sleep`; the hotplug dispatch in `90-lw-lan6` is counted in forks by `tests/hostnet/clat-hotplug-forks.sh` under `strace`, against the commit before the slice), and the presence recorder (`tests/presence/`: `lw-presence` against stand-ins for `ubus call iwinfo assoclist`, `brctl showmacs`, `nlbw` and `nice` in `tests/stubs/`, a settable clock, made-up devices; `cache.sh` proves that every `query` view through the cache equals one run over the whole history; `genyear.awk` writes a made-up year and `bench.sh` times every `query` view, the `multi` sets, a cold read, the recompute and a pass with the 6-hour write on it, in RAM, also on the router). Areas: `ladder modem notify firstboot smoke linkwatch quality qmi watchcat clat presence luci balance space`. The `balance` area (`tests/balance/`) runs `lw-balance-action` (the helper behind the balance page: `state`, `query`, `poll`) with and without the bot, against the shared reading and pending query of `balance.sh`, the send lock, the 10 min window and its final read, parallel callers, and the ACL file. The `space` area is the overlay guard (`lw-space`, SPEC R104): `df` is a stand-in in `tests/stubs/df` that answers a scripted free value per call (`lw_df_free` in `tests/lib.sh`), so each test decides what the guard sees, and a test script whose first line is `# smallfs: <KiB>` also gets a real tmpfs of that size at `/smallfs` (`tests/rootfs/run.sh`, `bwrap --size`) for the full-file-system cases: `lw_write_atomic`, the presence write and the bot's queue against a real ENOSPC, the guard against the real `df` (`tests/space/real-df.sh`) and the archive of the rotated log into gzip pieces (`tests/space/archive.sh`, and `tests/space/archive-enospc.sh` on a full file system). `tests/vm/99-overlay-guard.sh` runs the guard on the image (the overlay there is ext4). The `quality` area scripts LTE rounds, the exclusions of `auto` and the simulated ones of `observe` with a test clock and a stand-in modem that can lose or delay its answer; `tests/vm/98-quality.sh` runs `auto` in the VM with a power cut and restarts. `tests/luci/` covers the LuCI page Status > Presence: `lw-presence-action` (the one program the page runs: the JSON of `summary`, the cold-cache and failed-build states, CSV, the switch, the alerts, the serialised class change, the device name (`name`, R117), refused arguments), and the ACL, menu and view files read as text; the page in a browser is `tests/vm/97-presence-luci.sh`; the same for Status > Tailscale: `tests/luci/tailscale-action.sh` (`lw-tailscale-action`: the states, the sign-in link rules, the path guard of the sign-out with `ip` and `tailscale` stand-ins), `tests/luci/tailscale-static.sh` (ACL, menu, page rules), `tests/notify/tailscale-luci-signout.sh` (the message after a sign-out on the page, R115f), `tests/luci-browser/40-tailscale.sh` and `45-tailscale-layout.sh` (the page, the dialog, 360 px, light and dark) and `tests/vm/81-tailscale-luci.sh` (real LuCI sessions against the ACL, the real `ip route get`; not run in CI); the Log History tab (R116): `tests/luci/loghistory-logs.sh` (`lw-loghistory-action`: `info` from file metadata only, the log history download with the pieces in order and every line once also when logread rotates during the request or the guard archives (the request takes the guard's lock for its copy; a guard that holds it for too long gives `busy`), damaged and empty pieces, the memory check, the announced size, nothing left in RAM after an end, a refusal or a kill), `tests/luci/loghistory-bundle.sh` (the support bundle against made-up secrets, numbers, MAC addresses, names and presence lines planted in every source, the SMS archive), `tests/luci/loghistory-static.sh` (ACL: `info` in read, the three downloads only in write; menu, page rules), `tests/luci-browser/50-loghistory.sh` and `55-loghistory-layout.sh` (the tab, the size and format checks, 360 px, light and dark) and `tests/vm/84-loghistory-luci.sh` (real LuCI sessions against the ACL, a 3 MiB history; not run in CI); `tests/luci-browser/run.sh` (host side, `agent-browser` and the rootfs `luci.js`, SKIP without them) runs the real view with the real `dom.create` against device names with HTML in them (R89); the same for the Overview widget Internet and Status > Internet: `tests/luci/internet-action.sh` (`lw-internet-action state`: every row of the table of R110 from planted files, the scenario of R110a, a stale or unreadable status, the values of R111a to R111d and `~` where the clock was not set, no modem command and no write), `tests/luci/internet-static.sh` (ACL with one read call, menu, the three view files and their texts), `tests/luci-browser/50-internet-widget.sh`, `51-internet-page.sh` and `52-internet-layout.sh` (the widget never disappearing, the page's sections and rows, `Try again`, hostile values as text, 360 and 320 px, light and dark; they share `internet.bash`) and `tests/vm/83-internet-luci.sh` (real sessions, read access only); Balance and Speed test: `tests/luci/speedtest-action.sh` (`lw-speedtest-action`: every refusal of R114a in order, the detached start, one test at a time with the bot, one shared result, no chat message from a page test, midnight, failure and garbage results, the whole-test limit and a dead worker), `tests/luci/balance-speed-static.sh` (both ACL files against the calls of the two modules, the texts, no inline style, no markup from a string), `tests/luci-browser/53-balance.sh`, `54-speedtest.sh` and `55-balance-speed-layout.sh` (every state, refusal and failure text, a page opened mid-wait, a read-only session, hostile values as text, 360 and 320 px, light and dark) and `tests/vm/85-balance-speed-luci.sh` (real sessions against the ACL and the router's own refusals, with stand-ins for the speed test tool and `sms_tool`) |
| `tests/run-all.sh qmi` | setup and teardown of the image's derived `qmi.sh` under BusyBox with the rootfs's netifd helpers and a stateful modem stand-in. This area, also in the full run, needs the ImageBuilder's cached `work/ib/dl/uqmi-*.apk` from an image build. Tests derive the handler offline into a temporary directory and fail if the APK is missing. |
| `tests/run-all.sh hostnet` (also the last step of `tests/run-all.sh`) | the two checks that need the host: the upload of the QR photo (R51) from the image's own code and the rootfs's `uclient-fetch` to a python3 server on 127.0.0.1 that parses the multipart body, and the QR picture of `/wifi` made by the image's own `nt_qr_image` pipeline (host `qrencode` text, the awk filter, the real `cjpeg` from `./fetch-deps.sh jpeg`) and read back as the same text by `zbarimg`, for 19 names and passwords with every special character. They print `SKIP` when the host lacks a tool, a namespace or a port |
| `tests/manual/tls-upload.sh` (by hand, not in `tests/run-all.sh` or CI) | the stall behind R51a: the image's `nt_photo` and the rootfs's `uclient-fetch` send 150 KB over HTTPS to a slow server on 127.0.0.1, each case in its own user and network namespace with its own `net.ipv4.tcp_wmem`. It must stall with the router's old setting (the uploader's own timeout, a partial body at the server) and deliver the whole multipart payload with the value of `src/files/etc/sysctl.d/21-lw-tcp-wmem.conf`. It needs a host where an unprivileged namespace may write that sysctl: on Ubuntu 24.04 and later `sudo sysctl kernel.apparmor_restrict_unprivileged_userns=0` first, and `LW_WORK` as for the rootfs tests. It prints `SKIP` when a prerequisite is missing or the stall does not show on that kernel's loopback, and `FAIL` for any other deviation. The deterministic part, that the image carries the file with that value, is checked in `tests/firstboot/` |
| `tests/manual/luci-session.sh add\|remove\|status ROUTER` (by hand, on a live router over `ssh -o BatchMode=yes root@ROUTER`) | two temporary rpcd logins for the acceptance of a LuCI page: `lwrw` (read and write `*`) and `lwro` (read `*`) with one random password, hashed on the router by `uhttpd -m`, kept in a 0600 file under `${TMPDIR:-/var/tmp}` whose path `add` prints (never the password); `remove` deletes exactly those two logins and the file, `status` says whether they exist. Both `add` and `remove` restart rpcd, which ends every open LuCI session. Root's password and every other login stay untouched |
| `tests/build/run.sh [--quick]` | profile validation, `sh -n` with the rootfs busybox, rendered overlays, `.gitignore`, the `qmi.sh` derivation and the derivation of watchcat's two files against stand-in packages, the stop of a build with a pin knob set outside the tests (R12g), then the first-boot tests; without `--quick` also two real ImageBuilder builds (about 3 minutes, network needed for `uqmi`) that check the image's `qmi.sh` against the package's |
| `tests/ci/run.sh` | `ci/github-run.sh` on the host, in a scratch copy of the repository with stand-ins for `build.sh`, `fetch-deps.sh` and the two test runners (and a recorder for `sudo`): the gates (public repository, secret, name, profile, passwords), a test that fails or prints `SKIP`, the files and the summary of a good run, and that no secret value of the profile and no profile file is left (R53 to R54). It takes seconds and builds nothing; `tests/run-all.sh` does not run it |
| `tests/configurator/run.sh` | the configurator `configurator/index.html` (R56 to R58a) and `.github/workflows/pages.yml`. `10-static.sh` needs only `python3`: every key of `generic.conf` is on the page, in its order, with its default and the empty-allowed flag of `render.py`, no key the file lacks, a select only where it offers every value `build.sh` accepts, the version constant equals `VERSION`, nothing that loads or calls out and no browser storage, and the Pages workflow pins its actions; each rule is also run against a damaged scratch copy and must fail naming the culprit. `20-browser.sh` opens the file from disk in a headless browser with `agent-browser` (prints `SKIP` without it): the unchanged form is accepted by `build.sh --render-only`, the run fixture typed in comes out key by key, loading marks new and left-out keys, the rough checks and the password note, a reload and empty storage, and a request log that holds only the file. It builds nothing and uses `LW_WORK` only for the `sh -n` of the render check; `tests/run-all.sh` does not run it |
| `tests/skill/run.sh` | the agent skill `skills/lonewrt/SKILL.md` (R59 to R59g): `10-links.sh` checks the frontmatter (`name: lonewrt`, a description), that `README.md` and `AGENTS.md` link to it, that the commands and rules of a flash, of the GitHub secret and of the 0600 copy are in it, and refuses six damaged copies; `20-tunnel-compare.sh` runs the comparison block of the skill (step 7.1) against made-up values and a stand-in for `ssh`, and checks that it names the keys that differ and prints no value. Seconds, needs nothing but `bash`; `tests/run-all.sh` does not run it |
| `tests/vm/run-all.sh` | an x86 image in QEMU/KVM with a stand-in for the modem: first boot, no modem, power cut during first boot, reset, cron, log rotation, modem mode; see `tests/vm/README.md` |

All test data is made up: phone numbers, names, keys, tokens, SMS texts and device names in `tests/` belong to nobody.
The build tests use `tests/build/fixtures/fake-full.conf`, a profile of made-up values, and check that the generic image contains none of them.
Put values of your own private profile, one per line, into `tests/build/private-values.txt` (git ignores it) to check that they never reach the generic image either.

`tests/run-all.sh` runs 6 tests at once (`-j N` or `LW_JOBS`); the report keeps the listing order.
A change in one area needs that area during the work and the full run once before it is reported.

The run on GitHub itself is only partly testable here: its user-namespace setting, the `apt` install, the template's workflow and the artifact upload need a runner. To try the script end to end on this machine, run it with a profile in `LW_PROFILE` (the fixture of `tests/build/lib.bash` will do), `LW_REPO_PRIVATE=true` and `LW_WORK` set; the files go to `out/` (`LW_OUT_DIR`).

Not testable without the router: the real modem and operator network (bands, APN, 2G fallback), WiFi, the ipq40xx kernel.

## Presence bench on a router

`tests/presence/bench.sh` times the presence views on a made-up year, in RAM only.
It empties `/tmp/lw-presence-bench` before and after its run, and it touches neither `/etc`, the flash nor the router's stored settings.
In the test sandbox `tests/run-all.sh presence` runs it with a 45-day year.

On the router, copy `bench.sh` and `genyear.awk` to `/tmp`, the image's `lw-presence` to `/tmp/lwp/` and its awk files (`usr/share/lw/presence/*.awk`) to `/tmp/lwp/awk`, then:

```sh
LW_PRESENCE_BIN=/tmp/lwp/lw-presence LW_PRESENCE_LIB=/tmp/lwp/awk BENCH_DAYS=365 sh /tmp/bench.sh
```

It prints one `<name> <seconds>` line per timed step and the size of the history; the targets are in the header of `bench.sh`.
The router needs the image's `/usr/lib/lw/common.sh`, which it has in every image.
Remove the copies in `/tmp` afterwards.

## Adding a language

The bot's texts come from one dictionary per language, `src/files/usr/share/lw/lang/<code>.txt`.
`en.txt` is the reference, and `pl.txt` ships too.

1. Copy `en.txt` to `<code>.txt`. The code is lowercase letters, digits, `-` and `_`, starting with a letter, up to 16 characters.
   Translate the texts and keep the keys as they are. Each line is `<key><TAB><text>`; keep the placeholders `{1}`, `{2}`... and the HTML tags of the English line; `#` lines are comments; `lang.name` is the name of the language on its Settings button.
2. Run `tests/rootfs/run.sh tests/notify/lang-files.sh` (or the whole `notify` area). It checks that the file has every key of `en.txt` and no other, with the same placeholders, only the allowed HTML tags, each closed, a `lang.name`, and a file name of the code's shape.
3. Build with `BOT_LANG='<code>'` in the profile. A code with no file stops the build. Every language the image ships is a button in the bot's Settings, in the order of the file names.

SMS replies and the syslog stay English, with their text in the scripts.

## Screenshots of the Telegram bot

`tools/tg-preview/` makes phone-style screenshots of the bot's chat, to see how the messages look and for the README.
It plays a made-up chat through the bot's real code in the test rootfs, so the texts are the bot's own, and renders it as Telegram for Android (dark) with headless Chrome.
It is a laptop tool: it needs `python3`, `qrencode` (draws the Wi-Fi photo, R51), `bwrap` with the rootfs of `./fetch-deps.sh`, and `google-chrome` (or `chromium`, or `TGP_CHROME`); nothing changes on a router or in the image.

```sh
tools/tg-preview/run.sh                            # PNGs and index.html in tests/.out/tg-preview/
tools/tg-preview/run.sh --transcript chat.json     # a hand-written chat, for a message that has no code yet
```

The transcript format and the options are in `tools/tg-preview/README.md`; `tools/tg-preview/test.sh` checks the scenario and the renderer without a browser.

## The font of the bot's pictures

The texts in the presence pictures are DejaVu Sans, pre-rendered into `src/files/usr/share/lw/presence/glyphs.txt` (SPEC R86f, D316); the router has no font engine and the image no font package.
`tools/glyph-atlas/atlas.py` writes that file from the shipped dictionaries; run it by hand (`uv run --with pillow --with fonttools python tools/glyph-atlas/atlas.py`) when a dictionary brings a new letter into a month, weekday or legend text. `build.sh` never runs it. `tests/notify/pic-atlas.sh` fails until you do. Details: `tools/glyph-atlas/README.md`.

## Flash budget

The tailscale image shares 180 flash blocks between its root and the writable overlay; [`flash-budget.md`](flash-budget.md) has the split, what grows on the overlay and how far the root size limit (R63a) can move.

## Release

The release version is the one line of `VERSION` at the repository root (`0.6.0`; a pre-release is `0.7.0-rc.1`, SPEC R3b).
The build puts it into `/etc/lw-build`, together with the profile name, the build date and a hash of `src/`, and after a flash or a reset with the button the router logs that file once as `lw-firstboot`, so a router tells which release it runs.
To release: change `VERSION` and `LW_VERSION` in `configurator/index.html`, commit, tag that commit `v<version>`, then build. Publishing the release (not a pre-release) starts `.github/workflows/pages.yml`, which puts that tag's configurator on GitHub Pages; its actions are pinned to commits and move only by hand.
A build stops when `VERSION` is missing or malformed.

## Recovery

The MF289F has no button recovery.
If the system is damaged, the only way back is the serial console: open the case, attach a UART adapter, interrupt U-Boot, load the `initramfs` image over TFTP (`./fetch-deps.sh rescue` downloads it; the laptop is `192.168.0.2`), boot it and run `sysupgrade` from there.
This is why images are flashed only after `sysupgrade -T` passes, and why the kernel is the official one.

## New OpenWrt version

1. Change the version in `build.sh` and `tests/vm/build-image.sh` (`IB_TAR`), `fetch-deps.sh` (file names in `unpack_rootfs`) and `deps.lst` (URLs and sha256 from the `sha256sums` file of each download directory).
2. Fetch the third-party `.apk` files again for that version: the feed `dl.eko.one.pl/openwrt-<release>/packages/<arch>/base/` for `modemband`, `modemdata`, `usteer-ng` and `luci-app-usteer-ng`, the GitHub releases of 4IceG for the `luci-app-*`.
3. Compare the default configuration with what `zz-lw-config` changes (it sets only the differences).
4. Refresh the x86 rootfs for the tests. Then `tests/configurator/run.sh` compares the configurator's zone table with LuCI's `zoneinfo.uc` of that rootfs; copy the new table into `configurator/index.html` when they differ (the build fills an empty `TIMEZONE` from it, SPEC R3c).
5. Read `/usr/bin/watchcat.sh` and `/etc/init.d/watchcat` of the new `watchcat` package against the five edits of `watchcat-handler.sh` (the build stops, naming the file, on another sha256 or an anchor not exactly once): the loop over `$ping_hosts` of `watchcat_monitor_network` still emptied by the line after `mm_iface_name`, the silence test still after it, the instance of `restart_iface` still ending at the anchor. Change the edits and the pins; `tests/run-all.sh watchcat` runs the worker and the init script from the cached package.
6. Read `/lib/netifd/proto/qmi.sh` of the new `uqmi` package. The build stops, naming the file, when its sha256 is not the pinned one (`QMI_STOCK_SHA256` in `qmi-handler.sh`) or an anchor line of the edits is not there exactly once. Read the new file against the edits: the scan still only after the mode set, the negotiation block between its two anchors still what `qmi-edits/call.sh` replaces, the variables and functions that `qmi-edits/functions.sh` uses still the handler's. Change the edits and the pin, run `tests/run-all.sh qmi` (it derives from the cached package) and time `ifup wwan` on the router again (SPEC D82: about 15 s to the first ping, 40 s with the scan).

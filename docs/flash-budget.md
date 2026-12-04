# Flash budget

How the MF289F's flash is split, what fills the writable part over time, and how to tell how far the root size limit (SPEC R63a, D138) can move.
Read this before raising the limit or adding a package or a file that grows on flash.

## The split

The image lives in one UBI area of 208 blocks; one block (LEB) holds 126 976 bytes (124 KiB).
Measured on the owner's router, 2026-12-03 (`ubinfo -a`, `df -k /overlay`):

| UBI volume | Blocks | Size | What it is |
|---|---|---|---|
| `kernel` | 28 | 3.4 MiB | the kernel; fixed by the release |
| `rootfs` | as many as the root needs | 121 blocks for a root of 15 308 800 bytes | the image's read-only root (squashfs) |
| `rootfs_data` | all the rest | 59 blocks, 7.1 MiB raw | the overlay (UBIFS): settings, logs, state |

`rootfs` and `rootfs_data` share 180 blocks: `sysupgrade` makes `rootfs` as large as the new root, rounded up to whole blocks, and gives every remaining block to `rootfs_data`.
So **every 124 KiB the root grows takes one block from the overlay**.

The overlay's file system takes part of its volume for itself (journal, index, reserve): 59 raw blocks (7 316 KiB) show as 4 816 KiB in `df`.
The estimates below assume that this overhead stays the same number of blocks when the volume shrinks by a few blocks; treat them as accurate to about one block.

## Root size to free overlay

`blocks = ceil(root_bytes / 126976)`; free overlay after the first start ≈ `4816 − (blocks − 121) × 124 − 330` KiB, where 330 KiB is what a fresh first start writes (settings, Tailscale state, the bot's files).

| Root (bytes) | Blocks | Overlay in `df` | Free after the first start | Note |
|---|---|---|---|---|
| 15 308 800 | 121 | 4 816 KiB | about 4.4 MiB (measured: 4 200 KiB free with 328 KiB used, 2026-12-03) | 0.9.0 flashed 2026-12-02, tailscale 1.104.1 |
| 15 404 032 | 122 | about 4 690 KiB | about 4.3 MiB | the same profile with tailscale 1.104.6 (feed, 2026-12-03) |
| 15 623 168 | 124 | about 4 440 KiB | about 4.0 MiB | + `wpad-mesh-mbedtls`, `usteer-ng`, `luci-app-usteer-ng` (measured build, 2026-12-03) |
| 16 300 000 | 129 | about 3 820 KiB | about 3.4 MiB | the limit of R63a |

An image without Tailscale has a root about 8 MB smaller (D134) and an overlay of about 12 MiB; the budget below matters only for a tailscale image.

## What grows on the overlay

| Consumer | Where | Cap | Typical | Source |
|---|---|---|---|---|
| Persistent log | `/root/openwrt.log` and `.old` | 2 × `log_size`: 2 × 1024 KB at `info` and in a tailscale image at `debug` (R29, R29c, D147) | 496 KB after 1.5 days (2026-12-03) | logd rotates to one `.old` file |
| Presence history | `/etc/lw-presence/` | pruned towards 1 048 576 bytes, months older than 365 days deleted (R83b) | about 1.1 KB per day with 4 devices, about 0.4 MiB a year (R83b example) | |
| SMS archive | `/root/sms-archive/` | the 20 latest dumps (R26b) | estimate: a dump of 30 to 50 messages is about 15 KB, so up to about 0.3 MiB (not measured) | written only when the store holds more than 30 messages |
| Data counters | `/etc/nlbwmon/` | 10 generations, 10 000 entries each (`nlbwmon` settings) | 4 KB for one month (2026-12-03); estimate up to about 0.1 MiB a year in a home | committed every 24 h |
| Tailscale state | `/etc/tailscale/` | small | 44 KB | |
| Settings, bot files, shell history | `/etc`, `/root` | small | about 0.2 MiB | |

Packages installed by hand with `apk` also land on the overlay; they are the owner's choice and outside this budget (the runtime `wpad-mesh-mbedtls` and `usteer-ng` took about 1.0 MiB on 2026-12-03).

## The arithmetic

Long-run need of a tailscale image, at the caps above:

| Case | Log | Presence | SMS | Counters | Other | Total |
|---|---|---|---|---|---|---|
| Typical first year | 2.0 MiB | 0.4 MiB | 0.2 MiB | 0.1 MiB | 0.1 MiB | about 2.8 MiB |
| Every cap reached | 2.0 MiB | 1.0 MiB | 0.3 MiB | 0.1 MiB | 0.1 MiB | about 3.5 MiB |

Compare the total with the free space after the first start in the table above.
With the next image (about 4.0 MiB free) the typical year leaves about 1.2 MiB and every cap leaves about 0.5 MiB.
At the limit of R63a (about 3.4 MiB free) the typical year leaves about 0.6 MiB, and every cap reached fills the overlay.
So 16 300 000 bytes is the practical ceiling with today's caps; to go further, lower a cap first (for example the tailscale image's log to 2 × 512 KB, which gives back 1 MiB) and update this file.

A full overlay stops writes: settings cannot be saved, the log stops, the presence history and the counters are not kept.
The router does not wait for that: the overlay guard frees space by itself below 768 KiB free (see "When space runs low").

## Logs and stored history

Every log and history store the image keeps, where it lives, its cap and how long it holds data.
Measured rates come from the owner's router (2026-12-04, image 0.9.0, tailscale profile, `LOG_LEVEL='debug'`, a window of 58.2 h that included a night of Wi-Fi changes).
Steady-state rates are estimates for an unattended home router, not measured.

| Module | Where | Storage | Cap | Rate (`info` / `debug`) | Retention (`info` / `debug`) |
|---|---|---|---|---|---|
| Persistent syslog | `/root/openwrt.log` and `.old` | flash | 2 × `log_size`: 2 × 1 024 KiB at `info` and at `debug` in a tailscale image, 2 × 2 048 KiB at `debug` without Tailscale (R29, R29c, D147); the guard may remove `.old` or empty the log earlier (R104c, R104g) | `info`: 30 to 60 KiB/day quiet (estimate), 136 to 147 KiB/day with Wi-Fi changes (estimate). `debug`: 223 KiB/day (measured, with Wi-Fi changes), about 135 KiB/day quiet (estimate) | at 1 024 KiB, a sawtooth of 1 to 2 MiB: `info` quiet 17 to 68 days (estimate); `debug` quiet 8 to 15 days (estimate), 4.6 to 9.2 days at the measured rate. At 2 048 KiB the days double |
| RAM syslog ring | `logd` (`logread`) | RAM | `log_buffer_size` 1 024 KiB, gone at a restart | the same as the persistent log; the binary header per entry is about as long as the text prefix of the file (estimate) | `info` quiet 17 to 35 days up to the restart (estimate); `debug` 7 to 8 days quiet, 4.4 to 4.8 days at the measured rate (estimate) |
| Signal log | `/tmp/lw-signal.log` | RAM | 5 000 lines (R28a), gone at a restart | one line every 5 min, 288 a day, about 180 bytes each: about 51 KiB/day (estimate from the format of R28, the same at `info` and `debug`) | 17.4 days (5 000 lines at 288 a day), up to a restart |
| LTE quality rounds | `/var/run/lw-quality/rounds` | RAM | 1 440 rows (R98c), gone at a restart; only with `LTE_QUALITY` `observe` or `auto` | one row a minute | 24 hours |
| Presence history | `/etc/lw-presence/` | flash | pruned towards 1 048 576 bytes and 365 days, before each new write (R83b, R104m); the current month is never pruned for size; written every 6 h and on a clean stop (R83a) | about 1.1 KiB/day with 4 devices (R83b); the current month's file is rewritten 4 times a day | up to 365 days, less if the total exceeds 1 MiB or the guard needs room (R104f) |
| SMS archive | `/root/sms-archive/` | flash | the 20 latest dumps (R26b), the 5 newest while the overlay is short of space (R104e); written at 04:10 only when the modem holds more than 30 messages | about 15 KB a dump (estimate, not measured) | 20 cleanings (months to years, by SMS volume) |
| Data counters | `/etc/nlbwmon/` | flash | `nlbwmon`'s own 10 generations of 10 000 entries, gzip; committed every 24 h | 4 KB for a month (measured 2026-12-03); an estimate of up to 0.1 MiB a year | up to 10 months; the guard may drop old months at level 2 (R104g) |
| Recovery snapshot | `/root/wwan-recover-snapshot.txt` and `.old` | flash | the 2 latest failures, up to 8 entries each, about 32 to 50 KiB in all (estimate) | written only during LTE outages | the 2 latest outages |
| Bot state and names | `/etc/lw-notify/` | flash | `devnames` 64 entries (R50a), `seen` at most 50 keys, `names` pruned monthly and written at most once a day, `queue/` at most 50 files (R104n) | a few KiB a week (estimate) | the current month, or the state itself |
| Shell history | `/root/.ash_history` | flash | BusyBox's own limit, 256 lines, about 10 to 25 KiB (estimate; R32a) | SSH login sessions only | the last 256 commands |
| Tailscale state | `/etc/tailscale/` | flash | the node's state and 7 small flags (tailscale image only) | 44 KB (measured 2026-12-03), rare changes | across restarts |

## Flash wear

The MF289F's flash is a 128 MiB SLC SPI NAND chip: per OpenWrt's hardware page for the router a Winbond W25N01GV (128 KiB erase blocks, 2 KiB pages), rated 100 000 program/erase cycles in Winbond's data sheet; the range for 1 Gbit SLC NAND of other makes is 60 000 to 100 000 (neither read from the chip of this router, which could be a substitute).
The image lives in `mtd17` (`ubi0`, 232 physical blocks: 208 usable, plus 20 kept for bad blocks and 4 of UBI's own).

UBI wears all 208 usable blocks of `mtd17` together, not only the overlay's: once the spread of the erase counters (`max - min`) reaches `CONFIG_MTD_UBI_WL_THRESHOLD` (default 4 096), UBI swaps the hot overlay blocks with cold blocks of `kernel` and `rootfs`.
Measured on the owner's router, 2026-12-04: erase counters min 1, max 831, mean 189, median 48, no bad blocks, 32 blocks in the 800s.
That cluster is under 1 % of the rated cycles and far below the threshold of 4 096, so wear levelling has not started yet.

Two things multiply the writes of the log (both estimates, not measured): a log line written alone, more than 30 s after the last, is padded by UBIFS to a whole 2 KiB page, so steady `debug` logging writes about ten times its logical size; and UBIFS's garbage collection costs more when the overlay is almost full, so keeping about a fifth of it free keeps that low.

| Workload | Erases a day (estimate) | Life at 60 000 cycles over 208 blocks (estimate) | Life at 100 000 cycles over 208 blocks (estimate) |
|---|---|---|---|
| Quiet `info` | 2 to 5 | more than 6 800 years | more than 11 000 years |
| Typical `debug`, with the padding | 17 to 42 | 810 to 2 000 years | 1 350 to 3 350 years |
| Worst case: `debug` and an overlay more than 85 % full | 80 to 160 | 210 to 430 years | 355 to 710 years |

The real erase rate a day is to be measured: read the erase counters of all 232 blocks, read them again 24 h later, and note the growth of `/root/openwrt.log` and `df -k /overlay` in between (the tool of the reading of 2026-12-04 is not recorded; write it here next time).
The estimate says 15 to 50 more erases in 24 h at `debug` and 2 to 10 at `info`; more than 200 in 24 h means a loop that writes and syncs, or heavy garbage collection, and any bad block that appears needs a look.
Until that is measured, wear is not a limit this project has seen: the practical constraint on a tailscale image is free overlay space, not endurance.

## When space runs low

The overlay guard (`/usr/sbin/lw-space`, SPEC R104 to R104n) runs at the end of every `lw-siglog` run, so every 5 minutes, and sends no message.
Above 768 KiB free it only asks `df` (no write to flash).
Below that it removes things in a fixed order and measures again after each step:

| Level | Starts below | Stops at | Steps in order |
|---|---|---|---|
| 1 | 768 KiB | 1 024 KiB | stale temp files (`*.tmp.<pid>` of writers that are gone, or older than 10 min); the rotated log `.old`; the SMS archive down to its 5 newest dumps; the oldest presence months, one at a time, never the current one |
| 2 | 384 KiB after level 1 | 768 KiB | the active log emptied in place (no restart, no change of settings); old months of the `nlbwmon` counters; `/root/wwan-recover-snapshot.txt.old` |

It never touches `/etc/config`, the SSH host keys, `/etc/tailscale`, the bot's names, seen and outage files, or the current month of the presence history and of the counters.
It writes one syslog line (tag `lw-space`) when it removed something, and one line per boot when the space stays low after cleaning; `/status` shows the free flash in its `Tech:` line, and a short line when less than 384 KiB are left after cleaning.
When the space stays under 768 KiB after every step, the guard rests for 6 hours of uptime; what holds the space then is yours to remove (packages installed by hand with `apk` are the usual cause: `apk del <name>`).
`logread -e lw-space` shows what it did since the restart.

## Checking a router

```sh
ssh root@<router> 'df -k /overlay; ubinfo -a | grep -E "Name:|Size:"; du -sk /overlay/upper/* | sort -n'
```

For an image before the flash: the root size is `tar -tvf image/<name>-sysupgrade.bin --wildcards '*/root'`, and `build.sh` stops above the limit of R63a.

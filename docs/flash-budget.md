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

## Checking a router

```sh
ssh root@<router> 'df -k /overlay; ubinfo -a | grep -E "Name:|Size:"; du -sk /overlay/upper/* | sort -n'
```

For an image before the flash: the root size is `tar -tvf image/<name>-sysupgrade.bin --wildcards '*/root'`, and `build.sh` stops above the limit of R63a.

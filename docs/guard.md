# Change guard: a way back for changes over SSH

`lw-guard` is on every image. Before you change the running router over SSH, you start it; if the change cuts you off and nobody confirms it, the router puts its settings back and restarts by itself, with nobody at the router.
Use it for changes to the network, the firewall, Wi-Fi, WireGuard, the image's Tailscale settings, the modem's mode or a service.
It needs no internet, server or LuCI.

## Commands

```sh
lw-guard start [minutes] [path...]   # save /etc, then count down; 10 minutes unless you give 1 to 60
lw-guard ok                          # keep the change
lw-guard undo                        # put everything back now
lw-guard status
```

Each command prints one line that starts with `lw-guard: ` and exits 0 when it did what you asked and 1 when it refused; a wrong argument prints the usage line and exits 2.

1. `lw-guard start 10`, and wait for `armed for 10 min`.
2. Make the change.
3. Check from a new connection that the router still answers, and send `lw-guard ok` over it.

Without `ok` within the minutes you gave, the router puts the saved files back and restarts. The chat gets one message, and Status > Internet says `Settings put back by lw-guard`.
A path after the minutes is saved too, when it is a file or directory inside `/usr`, `/lib`, `/bin`, `/sbin` or `/www`, for example `lw-guard start 10 /usr/sbin/lw-notify`. `/etc` is always saved. A path with a link anywhere above it (`/usr/lib/x/file` where `/usr/lib/x` is a link) is refused, so putting back never writes through a link out of the saved paths; the path itself may be a link.

## `ok` comes from a new connection

`ok` is refused over the connection that ran `start`, and over every session that shares that connection: the refusal shows that the router can still be reached, and an open session outlives a change that cuts new ones off.
If you use `ControlMaster` in your SSH settings, a second `ssh` to the router is the same connection. Open the confirmation with

```sh
ssh -o ControlPath=none root@<router> lw-guard ok
```

A shell without a connection, such as the serial console, can confirm.
The check catches a mistake, such as confirming from the session that made the change; it does not stop someone who unsets `SSH_CONNECTION` on purpose.

## What it puts back

- Every file, link and directory under `/etc`, and the paths you named: added files go, changed and removed files come back, with their owners and modes. A file that did not change is not written again.
- What lives outside files comes back with the restart: services, firewall rules and routes you changed by hand, and the modem's mode, bands and SMS store.
- One more restart while it counts down is part of the design. The first restart (a power cut, a restart from the chat, the link repair's restart) starts the countdown again from that start; a second one puts the settings back at once. A change that keeps the router restarting undoes itself.

## What it leaves alone

- What the image changes on its own while it runs stays: the presence history, the bot's settings and queue, the data counters, the saved backup Wi-Fi networks, the link repair's records and Tailscale's own state (`/etc/tailscale/`). The image's Tailscale settings in `/etc/config/tailscale` come back.
- It does not undo a flash. A flash ends the guard; check `lw-guard status` before one, and finish or drop a guard first.
- It does not cover installing, removing or upgrading packages (`apk`): their files in `/etc` go back and their programs stay, which leaves a package half undone. Keep `apk` out of a guarded change.
- Tailscale settings that you change with the `tailscale` command live in Tailscale's own state and stay.
- Modem settings other than the mode, the bands and the SMS store stay, for example an APN you store in the modem with an AT command.

## If it did not work

`lw-guard status` says `putting back failed: <error>. lw-guard undo tries again.` when a file could not be written or removed, or when the saved copy did not match its record; nothing is removed or written when the copy is damaged. The router restarted anyway, and the chat says so.
Until you send `lw-guard undo` (tries again) or `lw-guard ok` (drops the saved copy and keeps the settings as they are), a new `start` is refused.
When the router's flash takes no writes, the guard cannot record its state, touches nothing and does not restart, so it never makes a loop of restarts.

## Where it keeps things

The saved copy and the record are in `/root/lw-guard/`: a compressed archive of about 170 KiB for an image with Tailscale (298 files and links, measured on release 0.12.3), and the record with its entry count and SHA-256. `start` refuses when the flash would have less than 1 024 KiB free after the copy. They are deleted by `ok`, by a putting back, and by a flash; the file of the chat's message stays until it is sent.
One countdown process runs while a guard is armed, and the init script checks once at each start of the router; nothing else of the guard runs.

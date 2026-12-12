# Profile keys

A profile is `profiles/<name>.conf`: lines `KEY='value'` (single quotes, no `'` inside), `#` comments.
The [configurator](https://damianpala.github.io/lonewrt/) writes one for you; by hand, start from a copy of `profiles/generic.conf`.
`build.sh` parses the file and never sources it.
Every key of `profiles/generic.conf` must be present once, except the six Wi-Fi steering keys, which default as shown below.
A missing required key, an unknown key, a key given twice, an empty value where none is allowed or a malformed value stops the build with the key's name, never its value.

| Key | Meaning | When empty |
|---|---|---|
| `HOSTNAME` | the router's name: letters, digits and `-`, up to 63 characters, starting with a letter or digit | not allowed |
| `LAN_IP` | the router's LAN address; the network is a /24 | not allowed |
| `ZONENAME` | time zone name, e.g. `Europe/Warsaw` (the configurator offers LuCI's list) | not allowed |
| `TIMEZONE` | the time zone as the POSIX string the router's clock uses, e.g. `CET-1CEST,M3.5.0,M10.5.0/3` | the build takes the string of `ZONENAME` from the configurator's list, and stops when the zone is not on it |
| `WIFI_SSID` | the Wi-Fi name, one network on both bands; 1 to 32 characters | not allowed |
| `WIFI_KEY` | the Wi-Fi password, 8 to 63 printable ASCII characters | drawn, see [Passwords and the card](#passwords-and-the-card) |
| `WIFI_COUNTRY` | two-letter regulatory country in capitals, e.g. `PL`; set it to the country the router runs in | not allowed |
| `WIFI_CHANNEL_2G`, `WIFI_CHANNEL_5G` | `auto` or a channel number; `generic.conf` has `auto` for 2.4 GHz and `100` for 5 GHz, a DFS channel with the highest power in Europe: the 5 GHz network starts 1 to 2 minutes after each start (radar check) and moves when radar appears | not allowed |
| `WIFI_HTMODE_2G`, `WIFI_HTMODE_5G` | the channel width: `HT20`, `HT40`, `VHT40`, `VHT80`... `generic.conf` has `HT20` and `VHT40`, which favour range over speed; `VHT80` is faster and reaches less far | not allowed |
| `WIFI_STEERING` | `1` runs steering, `0` stops it. The other five keys are still checked when off and have no effect. | not allowed (omitted: `1`) |
| `WIFI_BAND_STEERING` | `1` lets the router suggest moves to a higher band, `0` turns this off. | not allowed (omitted: `1`) |
| `WIFI_BAND_STEERING_MIN_DBM` | minimum signal for suggesting a move to 5 GHz, whole number from `-85` to `-40` dBm | not allowed (omitted: `-60`) |
| `WIFI_ROAM_START_DBM` | signal below which the router asks a device to look for a better connection, whole number from `-85` to `-40` dBm | not allowed (omitted: `-75`) |
| `WIFI_ROAM_DIFF_DB` | required signal improvement for a move, whole number from `3` to `20` dB | not allowed (omitted: `8`) |
| `WIFI_STEER_AGGRESSIVENESS` | how firmly the router asks a device to move, whole number from `0` to `4` | not allowed (omitted: `3`) |
| `ROOT_PASSWORD` | the root password in clear text, 8 to 63 printable ASCII characters; the build hashes it and the image holds only the hash. Set this or `ROOT_PASSWORD_HASH`, not both | drawn when both are empty |
| `ROOT_PASSWORD_HASH` | the root password as a crypt(3) hash (it starts with `$`), e.g. from `openssl passwd -6` | drawn when both are empty |
| `SSH_KEYS` | public SSH keys of the people who may log in as root, separated by `;`, see [SSH keys](#ssh-keys) | only the keys of the profile's folder, if any |
| `WWAN_APN`, `WWAN_AUTH`, `WWAN_USERNAME`, `WWAN_PASSWORD` | LTE access; auth is `none`, `pap`, `chap` or `both` | the network assigns an APN; when that fails, the router takes one from its own short list of operators |
| `WWAN_PIN` | the PIN of the SIM card, 4 to 8 digits, see [SIM PIN](#sim-pin) | for a card without a PIN |
| `LTE_BANDS` | comma list of LTE bands to lock, e.g. `1,3,20` | bands untouched |
| `LTE_QUALITY` | `off`, `observe` or `auto`. `auto` takes the band of a slow cell out of `LTE_BANDS` for a while so the modem moves to another cell, and puts it back by itself; `observe` only logs what `auto` would do. `auto` requires `LTE_QUALITY_SKIP` and at least two distinct LTE bands. | `off` |
| `LTE_QUALITY_SKIP` | comma list of the bands from `LTE_BANDS` that LTE quality may take out | empty |
| `WG_ENABLED` | `1` turns the WireGuard client on, `0` leaves it off | not allowed |
| `WG_PRIVATE_KEY`, `WG_ADDRESS`, `WG_PEER_PUBLIC_KEY`, `WG_ENDPOINT_HOST` | the tunnel: the router's private key, its address (space-separated CIDR list), the server's public key and the server's name or address | allowed only when `WG_ENABLED` is `0` |
| `WG_ENDPOINT_PORT`, `WG_ALLOWED_IPS`, `WG_KEEPALIVE` | the server's port, the networks reached through the tunnel (space-separated CIDR list) and the keepalive interval in seconds | left unset |
| `TS_ENABLED` | `1` puts Tailscale into the image (packages `tailscale` and `kmod-tun`, about 8 MB more in the root file system; the build stops above 16 300 000 bytes), `0` leaves it out | not allowed |
| `TS_ADVERTISE_LAN` | `1` offers the router's LAN (`LAN_IP` with a /24 mask, written as a network address such as `192.168.5.0/24`) to your Tailscale account; `0` does not. The build warns when the LAN is `192.168.0.0/24` or `192.168.1.0/24`, the network of many homes. Needs `TS_ENABLED` `1`: with `0` here, `TS_ADVERTISE_LAN` `1` stops the build | not allowed |
| `TS_AUTHKEY` | optional: an auth key from Tailscale's admin page (`tskey-auth-` and then letters, digits and `-`) that signs the router in without a click. An API token (`tskey-api-...`) or an OAuth client secret (`tskey-client-...`) stops the build. Needs `TS_ENABLED` `1`: with `0` here, a set `TS_AUTHKEY` stops the build | no key: the router is signed in with a link |
| `TG_BOT_TOKEN`, `TG_CHAT_ID` | the Telegram bot's token (from @BotFather, which needs no `/setcommands` or photo: the bot sets its own command list and profile photo) and the ID of your chat or group with it (a group's ID is negative, e.g. `-1001234567890`; make the bot an administrator with "Change group info" if you want it to set the group's photo too; it never replaces a photo you set); both set turns on forwarding of SMS, alerts and the bot commands | no notifications, also when only one of the two is set |
| `LOW_BALANCE` | balance threshold in the currency of the SIM's operator preset: up to 4 digits and, after a dot, up to 2 more, e.g. `7.50`. Turns on the weekly balance check (Monday 10:00) and the low-balance alert; needs the bot and a preset for the SIM's operator, see [operators.md](operators.md) | no check, no alert |
| `BOT_LANG` | the bot's first language: the code of a dictionary of the image, `en` or `pl` (the files in `src/files/usr/share/lw/lang/`; a new language is one new file there). The first start stores it, and the chat changes it in the bot's Settings afterwards; a flash that keeps settings keeps the chat's choice. Any other value stops the build | not allowed |
| `BOT_THEME` | the look of the bot's presence pictures (month, Year, Hours, one day): `light` or `dark`, exactly. Telegram does not tell the bot which theme the chat uses, so you choose; `dark` suits a chat in a dark theme. The first start stores it, and the chat changes it in the bot's Settings (under the presence entries, so while presence is on); a flash that keeps settings keeps the chat's choice. A profile from before this key stops the build with `key BOT_THEME is missing`: add the line `BOT_THEME='light'` | not allowed |
| `PRESENCE` | `on` or `off`, exactly: whether the router records when the devices of the flat are home (SPEC R84). The first start stores it as the router's own switch, which LuCI changes afterwards; a flash that keeps settings keeps the router's switch. Every backup of the settings (`sysupgrade -b`, LuCI's backup) holds the presence history (SPEC R92); `sysupgrade -n` and a button reset start without it | not allowed |
| `HC_PING_URL` | `https` ping address of a healthchecks.io check, called every 5 minutes; set up the check and its alarm as in [The offline alarm](#the-offline-alarm) | no heartbeat |
| `OP_MCCMNC`, `OP_NAME`, `OP_CURRENCY`, `OP_BALANCE_QUERY_NUMBER`, `OP_BALANCE_QUERY_TEXT`, `OP_BALANCE_REPLY_FROM`, `OP_BALANCE_REPLY_PATTERN`, `OP_SHORT_CODES` | a balance check for an operator the image has no preset for: the first 5 digits of the SIM's IMSI, and the operator's balance query and reply. Set all of them or none; only `OP_SHORT_CODES` may stay empty. The values and the build's check are in [operators.md](operators.md) | only the image's preset (`29702`, Telekom Montenegro) |
| `SMS_ADMINS` | phone numbers that may control the router by SMS (`status`, `reboot`, `help`, plus remote commands when enabled), comma list in international form, e.g. `+15550100123,15550100456`, see [SMS control](#sms-control) | no SMS control |
| `SMS_REBOOT_MAX_AGE_MIN` | an SMS `reboot`, `sms`, `ussd` or `data on` older than this many minutes is refused, see [SMS control](#sms-control); `1` to `9999`, `generic.conf` has `10` | not allowed |
| `SMS_REBOOT_MAX_PER_DAY` | at most this many restarts by SMS in 24 h; `1` to `9999`, `generic.conf` has `5` | not allowed |
| `ROUTER_NAME` | the router's name at the start of its SMS replies (`<name>: internet OK ...`), so a reply that reaches another router running this image is not answered back; 1 to 20 ASCII letters, digits, spaces and `-`, starting with a letter or digit, e.g. `Home 2-b` | not allowed |
| `SMS_REMOTE_SIM` | `0` (default): off; `1`: let admin numbers forward and send SMS, use USSD menus and turn mobile data off/on, see [SMS control](#sms-control) | not allowed; an older profile without the key builds with `0` and a warning |
| `LINK_RESTART_AFTER_S` | seconds without an answer to the pings after which the router restarts its mobile connection, see [Link restart](#link-restart); `120` to `900`, `generic.conf` has `120` | not allowed |
| `LOG_LEVEL` | `info` or `debug`; `debug` is for a test period, see [Log level](#log-level) | not allowed |

The Wi-Fi steering keys take effect on every flash, including one that keeps settings.
Turning off usteer leaves both Wi-Fi bands and 802.11k/v/r available.

`WIFI_KEY`, `ROOT_PASSWORD`, `ROOT_PASSWORD_HASH`, `WWAN_PASSWORD`, `WWAN_PIN`, `WG_PRIVATE_KEY`, `TS_AUTHKEY`, `TG_BOT_TOKEN`, `HC_PING_URL` and `SMS_ADMINS` are secrets or private data.
They end up in the image as root-readable files (`ROOT_PASSWORD` as its hash), so an image built from a profile with them is private too, and git ignores every profile except `generic.conf`.
`build.sh` warns when a profile with one of the secrets (all but `SMS_ADMINS`), or a private SSH host key in `profiles/<name>/`, is readable by group or others: run `chmod 600` on those files.

## Passwords and the card

`build.sh` draws a random password for an empty `WIFI_KEY`, and a root password when `ROOT_PASSWORD` and `ROOT_PASSWORD_HASH` are both empty.
A build that draws one writes the password card `image/<name>-passwords.txt` (mode 0600): the Wi-Fi name, both passwords and hints for the person who gets the router.
Later builds of the profile take the drawn passwords from the card, so keep it: without the card the next build draws new ones.
Once a card exists, every build rewrites it from what the image holds, so a password the profile now sets replaces the card's.
When the profile gives only `ROOT_PASSWORD_HASH`, the card has no `root=` line and says that root uses the hash from the profile.
Every build hashes the root password with a new salt, so the hash in the image changes between builds while the password stays.
A build on GitHub writes no card: it refuses a profile with an empty `WIFI_KEY` or with both root keys empty, so that every run gives the same passwords; the configurator can draw them for you.

## The offline alarm

When the router is offline, the bot cannot say so; healthchecks.io does, from the outside, when the router's calls to `HC_PING_URL` stop (SPEC R42, R42a).

1. Make a **project of its own** for the router in healthchecks.io.
   A new check gets every integration of its project, so a check of another machine in the same project would post into the router's chat as if the router were down.
2. In that project, add a check with period 5 minutes and grace 25 minutes; its ping URL is `HC_PING_URL`.
3. Add a Webhook integration for the "down" event only: `POST` to `https://api.telegram.org/bot<TG_BOT_TOKEN>/sendMessage`, header `Content-Type: application/json`, body `{"chat_id": "<TG_CHAT_ID>", "text": "🔴 $NAME offline for 30 min"}`.
   healthchecks.io puts the check's name in place of `$NAME`, so the message names the check that went down.
4. Send the integration's test message, and check on the integration's page that it is assigned to this one check.

## SSH keys

Each key of `SSH_KEYS` is `<type> <base64 data> [comment]` with the type `ssh-ed25519`, `ssh-rsa` or `ecdsa-sha2-nistp256`, e.g. `ssh-ed25519 AAAAC3...u1x laptop;ssh-ed25519 AAAAC3...Qk2 phone`.
Public keys are not secrets.
Spaces around `;` are dropped; an empty entry (`;;`, a trailing `;`) or an entry that is not a key of its type stops the build, naming the key and the entry's number.

The folder `profiles/<name>/` may hold three more files, each optional:

- `authorized_keys`: its lines are copied as they are after the keys of `SSH_KEYS`, so options such as `from="..."` belong here. A key that `SSH_KEYS` already has (same type and data, whatever the comment) is written once.
- `dropbear_ed25519_host_key` and `dropbear_rsa_host_key`: the router's own SSH host keys. With them the router keeps its host key over a flash or a reset with the button, so SSH does not warn that the key changed.

## SIM PIN

A SIM without a PIN is the simplest: take the PIN off in a phone and leave `WWAN_PIN` empty.
With `WWAN_PIN` set the router unlocks the card at every start of the connection, also after a reset with the button; a PIN entered in LuCI instead is lost at a reset or a flash.
The router tries the PIN only while the card has all 3 tries left, and stops after a wrong one.
So a wrong `WWAN_PIN` costs up to 2 tries and the router alone cannot block the card, but a card with fewer than 3 tries left stays locked, also with the right PIN: enter the right PIN once in a phone, which gives the card its 3 tries back.
This key has not been tried on a card with a PIN yet.

## SMS control

Each number of `SMS_ADMINS` is an optional `+` and 6 to 15 digits, no spaces.
Write the numbers in international form; a sender in national form (`0...`) still matches by its last 8 or more digits.
Commands work in any letter case (`status`, `STATUS`).
Send them to the router's SIM from an admin phone.
`status` asks for the connection, signal and last known balance; `reboot` restarts the router (at most `SMS_REBOOT_MAX_PER_DAY` times in 24 hours, 5 by default); `help` lists the commands.
An image with Tailscale also accepts `tailscale` for its sign-in link and status.

Set `SMS_REMOTE_SIM='1'` to enable these extra commands; it is off by default.
The build warns and leaves it off when an older profile has no such key, and warns when it is on without an `SMS_ADMINS` number.
With it on, the first word of `ROUTER_NAME` cannot be `forward`, `sms`, `ussd` or `data`.

| SMS to send | What happens |
|---|---|
| `forward on` or `forward on <minutes>` | Forward new SMS to your admin phone for 30 minutes, or 1 to 240 minutes of your choice. |
| `forward off` | End that forwarding. A reply window opened by `sms` or `ussd` still runs to its end. |
| `forward` | Show whether forwarding is on, the minutes left, the last 3 digits of its phone number and the SMS left today. |
| `forward last` or `forward last <n>` | Send the newest 3 SMS already on the SIM, or 1 to 5 of your choice, oldest first; leave forwarding unchanged. |
| `sms <number> <text>` | Send the text to a short number or a number with `+` and its country code, then forward replies to your phone. |
| `ussd <code> [<choice> ...]` | Start the operator's menu, optionally walking several choices in one SMS, for example `ussd *111# 3 2 1`. |
| `ussd <choice>` | Choose one option in your open menu, for example `ussd 2`. |
| `ussd back` | Go back one screen without sending the last choice again. |
| `data off` | Stop mobile data until an admin sends `data on`, even through router restarts. SMS commands still work. |
| `data on` | Turn mobile data back on; internet should work in about 2 minutes if the SIM has a working package. |

**Costs and access.** The router checks only the sender's number, with no PIN.
Someone who forges an admin number can spend the SIM's credit, add to a postpaid bill, or turn mobile data off until an admin sends `data on`.
Outgoing SMS cost what your operator charges, including SMS to your admin phone; premium numbers, international SMS and bought packages can cost more.
Try the commands once while you are at the router before relying on them from afar.
These commands work by SMS only, without internet; the Telegram bot cannot run them.

**Forwarding and limits.** Forwarded SMS go only to the admin phone that asked, never to a number typed in a command.
`sms` and `ussd` send the operator's replies to that admin from their start until 10 minutes after they finish, then any earlier forwarding resumes if its time has not passed.
Another admin's command can move forwarding to their phone; the previous phone gets a notice.
The router sends at most 30 remote-control SMS in a rolling 24 hours, including outgoing messages, replies and each part of a long reply.
At most 20 are ordinary forwarded SMS; `forward last` and replies forwarded in the 10-minute window count only toward the 30, leaving room for a purchase after ordinary forwarding stops.
At 20 ordinary forwarded SMS, ordinary forwarding ends; at 30, all forwarding ends.
Each limit gives one extra notice outside the count.
At 30, remote commands stop until room returns, except `data off` and `data on`, which still run but give no reply.
`sms` and `ussd` run only while enough SMS are left for their replies; otherwise the reply says how many are left and nothing is sent.
The count and forwarding survive a restart; an open USSD menu does not.

**Age and message size.** `reboot`, `sms`, `ussd` and `data on` are refused when older than `SMS_REBOOT_MAX_AGE_MIN` minutes (10 by default), with or without a synced clock, or when already waiting as the SMS service starts.
With a synced clock, a missing time or a time more than that many minutes in the future is refused too.
`forward` and `data off` have no age check.
The SMS centre's time stamp is read twice, as UTC from the zone it carries and as the router's local time, and a command passes when either reading is fresh, so a centre in another time zone or without daylight saving time does not make a fresh command fail.
An `sms` or `ussd` command must fit in one SMS.
The text sent with `sms` uses letters without accents, digits and common signs, without backticks; the number has 3 to 15 digits, and 6 or more digits need `+` and the country code.
A long reply or forwarded text can use up to 3 SMS and be cut short.

**USSD menus.** A code starts with `*` or `#`, ends with `#` and contains only digits, `*` and `#`.
Each walk briefly switches the modem to 2G and stops mobile internet for about a minute, longer for a longer path; allow a few minutes for the answer.
Where the operator has switched 2G off, `ussd` does not work; `sms` and `forward` still do.
Commands sent during a walk get a busy reply; send them again a few minutes later.
The router starts again from the code for each choice and checks the earlier screens; if a screen changed, it stops and shows that screen so you can choose again.
A path has at most 8 steps, including the code, and closes 10 minutes after its last walk, at a restart or at `[end]`.
A next choice replays earlier choices, including a purchase if the operator kept its menu open; use `ussd back` to avoid repeating the last choice.
If a walk is cut short, check the balance before sending it again, because a purchase may already have gone through.
When a path with a choice ends at `[end]`, the reply adds the line `Next time in one SMS: ussd <code> <choice> ...` (left out when that command would be longer than 80 characters).
Keep that line to repeat the path next season, after checking the operator's current offer.

**Starting a new season.** Keep new credit from being spent on mobile data before you buy a package:

1. Send `data off` before topping up. With no credit, its reply may not arrive.
2. Top up the SIM, then send `status` and check that it says data is off.
3. Buy a package with the operator's `ussd` code or `sms` keyword. The SIM's replies come to your phone.
4. Check the balance with `sms <number> <text>` using your operator's balance query. If it matches the operator preset, it also updates the balance shown by `status`.
5. Send `data on` and allow about 2 minutes for internet to return.

While data is off, the router can use a saved backup Wi-Fi network; mobile data stays off.
Without one, the Telegram bot, WireGuard and Tailscale cannot reach the router until `data on`; SMS commands still work.
A flash (even with kept settings) or a button reset starts with mobile data on.
The router never turns data off by itself when a package runs out.

## Link restart

The router pings every 60 s.
After `LINK_RESTART_AFTER_S` seconds without an answer it restarts the `wwan` interface, which costs about 15 s without internet.
Shorter heals a dropped data session sooner but restarts on glitches that would pass alone.
The upper limit keeps this restart ahead of the restart of the whole router.
The pings go to 8.8.8.8 and 1.1.1.1 (and to the same services over IPv6 when the connection has IPv6) through the mobile connection only; the hosts and the address family shown for the watchcat entry `wwan_soft` in LuCI are not used.

## Log level

`LOG_LEVEL` takes `info` or `debug`, exactly; any other value, `DEBUG` included, stops the build.
With `debug`, `lw-siglog` writes a short signal line to the persistent log on the first run after boot, once every 60 minutes and whenever mode, bands, PCI, signal, packet loss, RTT or WireGuard handshake age changes meaningfully (`/tmp/lw-signal.log` in RAM still keeps every 5-minute sample).
`lw-linkwatch` (the watcher that restores a data session the network dropped) logs each step of an incident, a snapshot of the modem, deduplicated `uqmi` errors and a short heartbeat every 60 minutes while healthy (after 5 minutes when `uqmi` had failed or slow calls).
All of it is extra flash writes, so go back to `info` after the test period.

### Wi-Fi and DHCP log verbosity

To keep the persistent log short, first boot sets `wireless.radio0.log_level='3'`, `wireless.radio1.log_level='3'` (routine `hostapd` association steps stay out of syslog while `AP-STA-CONNECTED`/`DISCONNECTED` and errors stay) and `dhcp.@dnsmasq[0].quietdhcp='1'` (routine DHCP renewals stay out of syslog while DHCP errors and DNS logs stay).

When debugging a Wi-Fi client that fails to associate, raise `hostapd` verbosity temporarily (`2` for info, `1` for debug):

```sh
uci set wireless.radio0.log_level='2'
uci set wireless.radio1.log_level='2'
uci commit wireless
wifi
```

When debugging a device that does not get a DHCP address, re-enable routine DHCP logging temporarily:

```sh
uci set dhcp.@dnsmasq[0].quietdhcp='0'
uci commit dhcp
service dnsmasq restart
```

Set them back (`'3'` / `'1'`) after debugging, or the next flash restores them automatically.

### Reading the log

The persistent log is `/root/openwrt.log`, which holds the last 256 KB at either level.
When it passes that size the router packs it into a small gzip file in `/root/log/` (`log-000001.gz`, `log-000002.gz`, and so on, the number grows with every file), so the history reaches back weeks: the files hold up to 1 MiB in total in an image with Tailscale and 3 MiB without it, and the oldest go first (more in `docs/flash-budget.md`).
To read all of it, oldest first, with the live log at the end:

```sh
ssh root@<router> 'zcat /root/log/*.gz; cat /root/openwrt.log' | less
```

The numbers, not the dates of the files, give the order, so it holds even when the router started before it knew the time.
When the router's flash is almost full it deletes the oldest of these files first, one at a time.
A flash that keeps settings keeps these files too.

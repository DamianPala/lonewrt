# Changelog

## [0.14.1] - 2026-12-12

### Added

- When the modem stops answering for an hour, the router restarts itself, at most once a day. This also works while mobile data is off by SMS and after the link repair has given up on a used-up package, the two states in which nothing else would bring SMS control back
- When the list of stored SMS cannot be read for 30 minutes while the modem answers, the router saves the stored messages raw to `/root/sms-archive/` and clears them, at most once in 6 hours, so one bad message cannot end SMS control and forwarding. With Telegram, the chat says so; a command sent in the last half hour did not run and has to be sent again. A list that cannot be read is now reported whatever the cause

### Fixed

- The modem's SMS store is cleaned within minutes of holding 40 messages, not only at 04:10, so a burst of long SMS cannot fill it and stop new SMS, commands included, from arriving
- `reboot`, `sms`, `ussd` and `data on` by SMS are no longer refused as too old when the operator's SMS centre and the router disagree about daylight saving time: the age now also counts from the time zone the SMS carries
- `data off` no longer answers "data off" while the mobile link stays up: it takes the link down again for up to 20 seconds and otherwise says the link is still up, and `status` says the same
- One malformed SMS, or a sender name with a quote in it, can no longer make the router unable to read its stored SMS (`sms_tool` fix)

## [0.14.0] - 2026-12-11

### Added

- Remote SIM control by SMS, for a router far from anyone: set `SMS_REMOTE_SIM='1'` beside `SMS_ADMINS` and an admin phone can run the commands below. It is off by default, and a profile without the key builds with it off and a warning. The router checks only the sender's number, with no PIN, so someone who forges an admin number can spend the SIM's credit; the configurator explains this and the costs, and the agent skill asks before it sets the key. With it on, `ROUTER_NAME` must not start with `forward`, `sms`, `ussd` or `data`. Each command has a reply until the daily limit is used up: the router sends at most 30 SMS a day for these commands, 20 of those for forwarding. How to use it and a new-season walkthrough: `docs/profile.md`
- `forward on <min>` sends every new SMS on the router's SIM to your phone for that many minutes (`forward off` ends it), and `forward last <n>` sends the latest ones, so codes and operator messages reach you
- `sms <number> <text>` sends an SMS from the router's SIM, for example a keyword to the operator; Polish and other accented letters, the euro sign and Cyrillic arrive as written
- `ussd <code>` and `ussd <choice>` walk the operator's USSD menu by SMS, to check the balance or buy a package; a whole path fits in one SMS (`ussd *111# 3 6 4 2 1`). The router switches the modem to 2G for the walk, so the internet is gone for about a minute, longer for a longer path, and the link repair waits during the walk and 2 minutes after it instead of restarting anything. After a path walked over several SMS, the reply adds the one-SMS form for next time when that costs no extra SMS
- `data off` keeps mobile data off, also through restarts, until `data on`, so fresh credit is not spent on data before you buy a package; SMS, USSD and backup Wi-Fi keep working meanwhile; with no backup network saved, only SMS reaches the router until `data on`, and the internet is back about 2 minutes after it. The `status` reply says data is off by SMS, the chat says `4G off by SMS` while backup Wi-Fi carries the internet, the Overview **Internet** box and **Status › Internet** say `Mobile data is off`, and LuCI refuses the speed test until data is on or a backup network is in use
- `help` lists every command in one SMS

### Changed

- The image installs `sms_tool` built by the project from upstream `6d84013`, which reads USSD answers of several lines and sends the characters forwarded SMS need

## [0.13.0] - 2026-12-11

### Added

- `lw-guard` gives a change made over SSH a way back: run `lw-guard start` before the change, and unless `lw-guard ok` comes from a new SSH connection within 10 minutes (or the 1 to 60 you give), the router puts its settings back and restarts, so a change that cuts you off undoes itself. A change that makes the router restart twice before `ok` is put back too. How to use it: `docs/guard.md`
- When the guard has put the settings back, the chat says so and why, and **Status › Internet** and `/status` name `settings put back by lw-guard` as the cause of the restart

### Changed

- Images with Tailscale take Tailscale 1.106.4, the version in the package feed now, without a build warning

## [0.12.3] - 2026-12-10

### Added

- The Overview **Internet** box and **Status › Internet** say `4G connection lost, reconnecting` within about 30 seconds of the router losing the 4G data connection, instead of `Internet works` until the next check, up to 5 minutes later. While that shows, **Test** and **Back to 4G** on the Backup Wi-Fi page are off, and a backup network chosen in LuCI says since when 4G is down
- When the router's Wi-Fi link to the backup network in use drops, the Overview **Internet** box and **Status › Internet** say `Backup Wi-Fi connection lost` at once, and **Network › Backup Wi-Fi** shows `Connection lost` beside that network instead of `In use`
- Each try of a backup network in the system log gives that network's signal in dBm, so a failed join can be read against the signal

### Fixed

- With the SIM card pulled out, the router now recognises a SIM problem: it restarts at most twice instead of running the whole repair with its reboots, and LuCI says `The SIM card is not ready. Check the card.`
- **Status › Internet** shows Network, Signal and Ping as `unknown` when the last signal reading is older than 11 minutes, instead of old values as if they were current

## [0.12.2] - 2026-12-09

### Added

- An **Edit** button beside each saved backup network with a password changes that password without removing the network: it keeps its place in the list and shows `Not tried yet` until the next try. It is off while that network is in use or being tried

### Fixed

- A backup network you removed and added again no longer shows the result of its old try (for example `Could not connect` after a wrong password) before it is tried again
- The **Hide** and **Show** labels above each section of **Status › Overview** show a hand pointer instead of a text cursor
- On a phone screen, the **Back to 4G** row of the Backup Wi-Fi page no longer sticks out past the right edge

## [0.12.1] - 2026-12-08

### Added

- **Use backup Wi-Fi now** also works while 4G works, for when 4G is up but weak: after a question it moves the router to the first saved network that works and keeps it until you click **Back to 4G**, the router restarts, you remove that network or it stops working, after which 4G takes over by itself. **Back to 4G** is off while 4G is down. The bot sends its own message, and `/status`, the SMS status reply, the Overview **Internet** box and **Status › Internet** say the network was chosen in LuCI and whether 4G works too
- A **Test** button beside each saved backup network joins it once and says whether it works (`Test passed`, a wrong password, no internet), then leaves it. The router's 2.4 GHz Wi-Fi goes off for up to 30 s meanwhile. It is there while 4G works and no backup network is in use
- The scan on **Network › Backup Wi-Fi** shows LuCI's own signal icon and the signal in dBm, as **Network › Wireless** does, instead of the words Good, Fair and Weak

### Changed

- While backup Wi-Fi carries the internet, the speed test runs over it instead of refusing, uses about 330 MB of that network's data, and its result names the network
- While backup Wi-Fi carries the internet, the router stops giving the LAN IPv6 over 4G, so devices that prefer IPv6 do not stay on the 4G you moved away from. It comes back after the return to 4G
- The bot, the SMS replies and LuCI call the modem's fallback mode **2G backup** (or **3G backup** on a 3G radio) and a backup network **backup Wi-Fi**, so the two are not mixed up. The SMS status reads `(4G, 2G backup mode)`

## [0.12.0] - 2026-12-08

### Added

- Backup Wi-Fi: on the new page **Network › Backup Wi-Fi** you save up to 5 Wi-Fi networks the router may use while 4G does not work, picked from a scan of the 2.4 GHz band or typed by name, with their password and in your order. After about 10 minutes of a 4G failure the router joins the first saved network that gives internet, as a client on its 2.4 GHz radio, and the LAN devices, the bot, Tailscale and WireGuard use it over IPv4. The repair of 4G goes on as before, restarts included, and the router leaves the backup network by itself once 4G works again (it stays while the fallback mode gives only 2G or 3G). The LAN gets no IPv6 through a backup network. Hidden networks and business (WPA-Enterprise) networks cannot be used. The owner of a backup network can see what your devices send unencrypted, so save only networks you trust. With an empty list nothing changes
- A **Use backup Wi-Fi now** button on the Backup Wi-Fi page and on **Status › Internet** joins a saved network at once while 4G is down, without waiting for the repair, and shows within 3 minutes which network is in use or why each one failed
- The bot sends one message when a backup network starts carrying the internet (its name and since when 4G is down), and the "internet back" message says how long it carried it. `/status`, the SMS status reply, the Overview **Internet** box and **Status › Internet** say when the internet runs through backup Wi-Fi

### Changed

- While a backup network is in use, the router's 2.4 GHz Wi-Fi moves to that network's channel at 20 MHz width and its devices may reconnect once. The 2.4 GHz Wi-Fi goes off for up to 30 s while the router tries a network, and after it loses one until it gives that network up. The 5 GHz Wi-Fi does not change. After every start the 2.4 GHz Wi-Fi is back on its own channel
- The passwords of backup networks stay on the router in a file only root can read, and a flash that keeps settings keeps the list. No page, log, chat message, SMS reply or support bundle shows a saved password
- While backup Wi-Fi carries the internet, the speed test refuses to run, because it measures 4G, and the 2G message is not sent
- Wi-Fi steering now asks a device to look for a better connection only when its signal is weaker than -75 dBm (before: -65 dBm), unless your profile sets `WIFI_ROAM_START_DBM`. With one router, the old value sent laptops between its two bands every few minutes, each move a short drop

### Fixed

- When the fallback mode gets LTE and the internet works, the repair no longer restarts the router at its next step, which only took down a working link. It tries LTE-only mode again every 6 hours, also before the restart limit. The bot, `/status`, LuCI, the SMS status reply and the speed test name the radio (LTE, 3G or 2G) instead of calling every fallback slow 2G
- The SMS status reply in the fallback mode starts with whether the internet works, and says "no backup" instead of "2G backup off"

## [0.11.0] - 2026-12-06

### Added

- LuCI for owners who do not use the Telegram bot. The Overview page has an **Internet** box at the top that says in plain words whether the internet works, why not and whether there is anything to do, with a link to the details
- New page **Status › Internet**: the connection (network, bands, signal, ping, the self-repair and the slow-cell check), the history (the last outage with its length and the restarts it took, and why the router last started), a **Check balance** button for SIMs whose operator has a preset, a **Run speed test** button, and the firmware version to quote when you ask for help. It updates by itself
- New page **Status › Tailscale** in images with Tailscale: whether the router is in your account, a sign-in link made on the page when it is not, an **Open router** button, and **Sign out of Tailscale…**, which works only from the LAN or the WireGuard tunnel so you cannot cut the connection you are using
- New tab **Status › System Log › Log History**: download the whole saved log history, a support bundle for whoever helps you (firmware, connection history and logs, without phone numbers, SMS texts or device names), and the SMS archive
- Device names can be changed on the **Status › Presence** page, the same names the bot shows
- The router remembers the last outage and the reason for its last start across a restart and a firmware update, so the bot's messages, `/status` and the new pages agree after a flash

### Changed

- The bot and LuCI share one balance query and one speed test, so only one runs at a time and both see the same result; a speed test started in LuCI posts nothing in the chat
- A LuCI account with read access only sees the new pages without their buttons, and the router itself refuses an action or a download from such an account
- The buttons on the Presence page look like LuCI's own buttons, and on a phone all buttons of the lonewrt pages are larger and full width

## [0.10.0] - 2026-12-04

### Added

- Wi-Fi steering: the router can suggest that a phone or laptop switch bands or move to another access point. Set `WIFI_STEERING`, `WIFI_BAND_STEERING`, `WIFI_BAND_STEERING_MIN_DBM`, `WIFI_ROAM_START_DBM`, `WIFI_ROAM_DIFF_DB` and `WIFI_STEER_AGGRESSIVENESS` in the profile or use the package defaults. LuCI shows the usteer settings under Network > Usteer. Both bands have 802.11k and 802.11v. The image uses the mesh-capable `wpad-mesh-mbedtls` and LuCI can set up a mesh point.
- The router keeps its own flash from filling up. When free space falls below 768 KiB it removes, in this order and only as much as needed, stale temporary files, the oldest pieces of the old log (see below), old SMS dumps (down to the 5 newest) and the oldest months of the presence history; below 384 KiB it also empties the log, drops old data counters and the old recovery snapshot. It sends no message and needs nothing from you: the syslog has one `lw-space` line when it deleted something, and `/status` shows the free flash, with a short note when it is almost gone. It cannot free the space that packages installed by hand with `apk` take, so remove the ones you do not need
- The persistent log is kept in small compressed pieces. The live log `/root/openwrt.log` now rotates at 256 KB (it was 1 MB, or 2 MB at the debug level), and the router packs each rotated file into a gzip file in `/root/log/`, so the history reaches back weeks (1 MiB of pieces in a Tailscale image, 3 MiB without it) instead of two files, and a shortage of space costs the oldest piece, not half of the history. Read it all with `zcat /root/log/*.gz; cat /root/openwrt.log`. A flash that keeps settings gets the new size too, keeps the pieces, and the log it keeps becomes the next piece

### Changed

- **Licence:** lonewrt is now under the PolyForm Noncommercial License 1.0.0: free for personal, noncommercial use (your own router at home counts, also when you work from home) and for noncommercial organisations; commercial use needs a licence (office@damianpala.com). Version 0.9.0 and earlier stay under MIT
- Wi-Fi defaults favour range over speed: 5 GHz uses channel 100 at 40 MHz (`WIFI_CHANNEL_5G='100'`, `WIFI_HTMODE_5G='VHT40'`). After every start of the router the 5 GHz network appears 1 to 2 minutes after the 2.4 GHz one, while the router checks the channel for radar, and it moves to another channel when it detects radar. A profile made earlier keeps its own values
- 2.4 GHz now gives way to neighbouring Wi-Fi networks instead of ignoring them (`noscan` is gone), as the Wi-Fi standard requires for 40 MHz channels
- The history of presence is pruned before a new write, not after it, so a nearly full flash makes room first. The queue of Telegram messages that wait for a connection keeps at most 50, dropping the oldest. A write that fails because the flash is full no longer leaves a temporary file behind
- When Telegram cannot be reached and the queue of 50 messages is full, forwarded SMS are dropped before the router's own messages (outage, Tailscale, restart), and one message tells how many were dropped. A full flash no longer makes the router retry the device names, the "internet back" and 2G messages or the Tailscale records at every pass. A failed `uci commit` of the 2G switch, the automatic APN or the boot setting leaves no half-made change, and the 2G switch then leaves the modem alone. The alert events of the presence history are written whole or not at all. The first start sets the limits of the data counters (`nlbwmon`: compressed, 10 months of 10 000 entries) itself
- The size limit of a Tailscale image's root is 16 300 000 bytes instead of 15 500 000, which leaves room for new packages while the router keeps at least 3 MiB of free space
- Shorter logs without losing diagnostic detail: at `debug`, `lw-siglog` writes a compact syslog entry on boot, once an hour and on meaningful signal/link changes (the RAM file `/tmp/lw-signal.log` keeps every 5-minute sample verbatim), and `lw-linkwatch` logs a short heartbeat every 60 minutes while healthy (5 minutes when `uqmi` calls failed or were slow) and deduplicates repeated consecutive `uqmi` errors. First boot also silences routine `hostapd` association steps (`log_level='3'`) and DHCP lease renewals (`quietdhcp='1'`), keeping connection notices, errors and DNS logs; `docs/profile.md` shows how to turn them back on temporarily for client debugging. The `lw-nlbwmon` NTP restart notice now logs at `daemon.notice` like the other scripts

## [0.9.0] - 2026-11-30

### Added

- LTE quality: the network picks the cell by signal strength, and a cell with a good signal can stay slow for hours. With `LTE_QUALITY='auto'` the router pings two public addresses every minute, and when the answers stay slow while the flat is not using the link heavily, it takes that cell's band out of the modem's band list for a while, so the modem moves to a cell on another band (the link breaks for some seconds). If the new cell is not faster, the bands go back at once. Otherwise the band stays out for 45 minutes, then 2 hours, then 6 hours each time the same cell is slow again, and comes back when the link is nearly idle (after 15 minutes at the latest). Only the bands listed in `LTE_QUALITY_SKIP` are ever taken out, and a loss of internet is left to the link repair. `LTE_QUALITY='observe'` only writes to the log what `auto` would do. Off by default; `uci set lonewrt.modem.quality=...` and `/etc/init.d/lw-quality restart` change it on a running router

### Changed

- **BREAKING:** a profile made for 0.8.0 lacks two keys, and the build stops with the name of the first one. Migration: add `LTE_QUALITY='off'` and `LTE_QUALITY_SKIP=''` (copy them from `profiles/generic.conf`), or load the profile into the configurator and download it again
- Setting the profile's `LTE_BANDS` at start: the router now judges a band write only by reading the bands back, and when it cannot read them it leaves the bands alone in that attempt instead of writing them blind

## [0.8.0] - 2026-11-28

### Added

- Presence: with it on, the router notes every 5 minutes which devices are in the flat and whether they are in use, and keeps a year of it, so you can see on which days and at which hours someone was there. It tells guest devices (phones, laptops and the like) from home devices (the TV and the like) by itself. Off by default: the profile key `PRESENCE` sets it for the first start, and the switch on the LuCI page changes it afterwards
- `🏠 Presence` in the Telegram bot: a month calendar of the days someone was there, with the stays and their nights listed under it, the last 12 months in one picture (**Year**), the hours of the last 30 days (**Hours**) and one day with a row per device (`/presence 7.11`), each picture with a title and a legend, plus the stays and hours as CSV files
- LuCI page **Status › Presence**: who is there now, the nights of the month and of the last 12 months, the stays, the calendars and the hours, with the stays and hours as CSV downloads. It follows LuCI's dark mode, applies every change at once and shows `✓ Saved` next to it. Turning presence off there asks first, because it deletes the recorded history from the router
- Two presence alerts in Telegram, both off by default: **Someone arrived** and **Flat empty again**. Turn them on in the bot's Settings, on the LuCI page, or with `/presence alerts on`
- Each device can be set to Auto, Home or Guest, in the bot (`⚙️ Settings`, then **Home devices**) or on the LuCI page, for the cases where the router's own guess is wrong
- The bot speaks English and Polish. `⚙️ Settings` picks the language and the light or dark look of the presence pictures, and switches the 2G backup alert and the two presence alerts. The profile keys `BOT_LANG` and `BOT_THEME` set the first start; a flash that keeps settings keeps what you chose in the chat. SMS replies and the LuCI page stay in English. Another language is one dictionary file, see `docs/development.md`
- The bot sets its own command list, its photo and the photo of its group, so BotFather needs no `/setcommands` and no picture. For the group photo the bot must be an administrator with "Change group info"; a photo you set yourself is never replaced
- Agent skill: the flash that keeps Tailscale signed in also keeps the presence history and the stored settings, and before a flash that would erase the history the skill says so in the one question it asks
- Docs: `docs/profile.md` ("The offline alarm") shows how to set up the healthchecks.io check behind `HC_PING_URL`, in a project of its own so that a check of another machine cannot post "router offline" into the router's chat

### Changed

- **BREAKING:** a profile made for 0.7.0 lacks three keys, and the build stops with the name of the first one. Migration: add `PRESENCE='off'`, `BOT_LANG='en'` and `BOT_THEME='light'` (copy them from `profiles/generic.conf`), or load the profile into the configurator and download it again
- The bot's keyboard has the buttons `🏠 Presence` (while presence is on) and `⚙️ Settings`. Settings takes the place of the `🔔 Alerts` button; `/alerts` still lists the automatic messages. The keyboard is sent again once when its buttons or the language change
- Every backup of the settings (`sysupgrade -b`, LuCI's backup) now holds the presence history, so it tells when guests' devices were in the flat. A flash without keeping settings, or a button reset, starts without the history
- Uploads from the router over the mobile connection no longer stall above about 33 KB: the image raises the initial TCP send buffer (`net.ipv4.tcp_wmem`), which the presence pictures and CSV files need
- The new parts take about 100 KB of the router's free space; with Tailscale and presence on about 4.1 MiB stay free, measured on a router

### Fixed

- `/devices` no longer lists a cable device as connected after its cable was pulled: a device on the cable counts as connected only while the router has seen it on a LAN port in the last 5 minutes

## [0.7.0] - 2026-11-25

### Added

- Auto IP mode: a clean flash or a button reset asks the operator for IPv4 and IPv6 together and falls back to one of them when the operator refuses the other, so the link comes up on whatever the SIM is given. To force one version, set **PDP Type** of **WWAN** in LuCI to IPv4 or IPv6. An upgrade with Keep settings keeps the saved PDP type, so a router from 0.6.x stays on IPv4 until you choose Auto
- IPv4 over an IPv6-only operator: the router and the devices on the LAN reach IPv4 sites and services through the operator's translation (464xlat with DNS64 and NAT64), and the router repairs it by itself when the operator moves its translator or renumbers the link. Not yet tried on a live IPv6-only operator
- IPv6 on the LAN while the mobile connection has working IPv6; the router stops offering it when the connection loses IPv6, also when the modem drops the IPv6 call silently. On an IPv4-only connection the LAN stays IPv4 only
- The link checks, the watchdog, the bot's status, the SMS status reply, the speed test and Tailscale's internet check test each IP version the connection has: a connection that answers on either one counts as online, and live IPv6 traffic keeps it from being restarted when the test pings go unanswered. When one version stops answering while the other works, the router logs it once and keeps the connection. The watchdog no longer restarts a connection that is still being set up
- When a connection with both versions loses IPv4 while IPv6 keeps working and the in-place repair fails, the router reconnects by itself after 10 minutes, then 30 and 60 minutes later, at most 3 times; each reconnect briefly interrupts IPv6. After that it waits for you or for an hour of working IPv4
- `tmux`, `mtr-nojson` and `vim` in every image, for working on the router over SSH: `tmux` keeps a session alive when the link drops, `mtr` shows the packet loss of each hop on the LTE path, and `vim` is a fuller editor than the router's `vi`. They take about 0.7 MB of the router's free space
- The root shell keeps its command history across reboots and flashes, also the flash of the agent skill that keeps Tailscale signed in, and has a coloured prompt, the usual aliases and a terminal fallback, so `vim` and `less` work from newer terminals such as Ghostty
- An interrupted change of the connection type is repaired at the next start, and while the SIM refuses every connection the router stops rewriting the modem's stored profile: after 3 refused starts in a row it asks without writing, with a full try once an hour, which spares the modem's flash
- The signal log records the packet loss and delay of IPv6 too on a connection with both versions

### Changed

- The packages `ppp`, `ppp-mod-pppoe`, `kmod-ppp`, `kmod-pppoe` and `kmod-pppox` are no longer in the image: the LTE link is QMI and does not use PPP. A router with a PPP or PPPoE connection set up by hand would need them installed again
- An upgrade with Keep settings moves the stock LAN settings of 0.6.0 to share IPv6 when the connection has it, adds the IPv6 parts of the mobile interface to the firewall's wan zone and limits the stock IPsec firewall rules to IPv4. Custom LAN settings and edited or deleted rules stay as you left them
- The size limit of a Tailscale image's root is 15 500 000 bytes instead of 15 000 000, so the tools above fit. The free space with Tailscale on is about 4.3 MiB, measured on a router

### Fixed

- On an IPv4-only connection the router's log no longer fills with IPv6 warnings: the router sent no IPv6 default route, so its address service logged a warning about 230 times a day, over a quarter of the persistent log. The LAN now offers no IPv6 until the connection has it
- The data counters of `/devices` no longer start with a warning about a capped buffer and no longer lose a stretch of traffic when many connections open at once: the image raises the kernel's receive buffer limit (`net.core.rmem_max`) to the 524288 bytes the counters ask for
- The bot's "connection is back" message also comes when only the IPv6 part, or only the translated IPv4 part, of the mobile interface comes up
- The in-place repair of a dropped IPv4 call now uses the interface's profile and autoconnect settings and leaves a static IPv4 address alone
- After an upgrade with Keep settings that brings back an old watchdog file, the watchdog still gets its check per IP version
- The state files that decide about restarts live in a root-only directory, so no other local user can influence a restart

## [0.6.0] - 2026-11-23

### Added

- Optional Tailscale remote access (profile key `TS_ENABLED`, default off): the bot sends a sign-in link, and then you reach the router's settings page and SSH by its name from your own devices, with no server of your own. The router cannot open connections to your other devices, only they can reach it, and the [Tailscale guide](docs/tailscale.md) has the steps, including the access policy that keeps a stolen router out of your other devices. Tried with a real Tailscale account in a virtual machine and on a real MF289F
- The agent skill keeps a router that is in Tailscale signed in when it flashes a new Tailscale image, with everything else set from the profile as before; `docs/tailscale.md` shows the same by hand
- Optional auth key `TS_AUTHKEY` adds the router to your account without the link; the router uses it once
- Tailscale can also share the router's LAN with your devices (`TS_ADVERTISE_LAN`), after you approve the route in the admin console; the devices on the LAN see the router's address. If the router's LAN is `192.168.0.x` or `192.168.1.x`, the build and the configurator warn you, because the route then clashes with the network of most homes you connect from
- The bot tells you once each when the router waits for a sign-in, when it was added, when the LAN route was approved, 14 days before the sign-in ends and when the router dropped out of your account, with a new link where you need one; `/tailscale` and its button give a fresh link or the router's Tailscale state, `/status` has a Tailscale line, and owners without Telegram text `tailscale` to the SIM
- Configurator: a Tailscale section, with warnings about the router's free space and a LAN that many homes share, and a button that moves the router to a rarer LAN address
- With Tailscale on, the image is about 18 MB and the free space on the router is about 4 to 6 MiB instead of 12.5 MiB, so install few extra packages later

### Changed

- **BREAKING:** a profile made for 0.5.x lacks three keys, and the build stops with the name of the first one. Migration: add `TS_ENABLED='0'`, `TS_ADVERTISE_LAN='0'` and `TS_AUTHKEY=''` (copy them from `profiles/generic.conf`), or load the profile into the configurator and download it again

## [0.5.1] - 2026-11-22

### Fixed

- `./fetch-deps.sh` and every build on GitHub stopped with "sha256 mismatch" for `libjpeg-turbo-3.1.1-r1.apk` since 2026-11-19, when OpenWrt rebuilt two packages the tests use without a new version number. `deps.lst` has the sums of the rebuilt files, whose hashes match OpenWrt's signed package index. The image itself was not affected: `build.sh` never used these files

## [0.5.0] - 2026-11-22

### Added

- Profile keys `OP_MCCMNC`, `OP_NAME`, `OP_CURRENCY`, `OP_BALANCE_QUERY_NUMBER`, `OP_BALANCE_QUERY_TEXT`, `OP_BALANCE_REPLY_FROM`, `OP_BALANCE_REPLY_PATTERN` and `OP_SHORT_CODES`: a balance check for an operator the image has no preset for, on every way to build, also on GitHub. The build checks the values with the code the router reads presets with and stops with the key's name. Not tried with a real operator other than Telekom Montenegro yet. Add the eight lines with empty values to an existing profile (see `profiles/generic.conf`), or load the profile into the configurator
- Configurator: a section "Balance check for another operator" with a box where you paste a balance SMS and see the amount and date the router would read from it
- Profile key `WWAN_PIN` for a SIM card with a PIN, also in the configurator: the router unlocks the card at every start, so a button reset no longer leaves it offline until someone enters the PIN in LuCI. Not tried on a card with a PIN yet. Add the line `WWAN_PIN=''` to an existing profile, or load the profile into the configurator
- Configurator: a button at an empty `WIFI_KEY` and `ROOT_PASSWORD` draws a password in the browser, in the form the build draws them, so a build on GitHub no longer means making up two passwords

### Changed

- **BREAKING:** a profile made for 0.4.0 lacks nine keys, and the build stops with the name of the first one. Migration: add `WWAN_PIN=''` and the eight `OP_*` lines with empty values (copy them from `profiles/generic.conf`), or load the profile into the configurator and download it again
- Docs: `README.md` is shorter and reordered: "What it solves" comes first, a table says where to start, and "Limits" and "Docs" are sections of their own
- Docs: what the build downloads and what the router talks to moved from `README.md` to `docs/network.md`
- Docs: the tools a Linux build host needs are listed only in `docs/development.md` ("Build host"), and the messages about a missing tool from `build.sh` and from a run on GitHub point there
- Password card and `README.md` ("After flashing"): a new hint says what to do when SSH warns that the router's host key changed after a flash or a button reset
- Agent skill: it says where the code comes from (for a local build, a checkout of the release the profile was made for), forbids opening the profile, the card, an image or a backup with the agent's own file tools as well, and asks before a flash whether the router will answer on another address and still accept a key login
- Agent skill: a shorter description, one example instead of two, and the way to build is chosen before the profile is copied
- Docs: `docs/operators.md` starts with what a preset gives you, says how a preset for another operator gets into an image (the `OP_*` keys of the profile) and how to try one on a running router before building
- `profiles/generic.conf`: the comments are one-line reminders now, and `docs/profile.md` is the one place that says what each key takes
- Docs: `packages.md` says what the third-party packages are and how they are pinned, how much room the image leaves on the router and how to change the package list; the history of how the list was made is gone
- Docs: `docs/porting.md` covers the SIM's PIN (`WWAN_PIN`), more places that depend on QMI (`WWAN_AUTH`, the `wwan_4` interface, `set_up_bandz.sh`) and two more measurements, and its long steps are lists
- Docs: `docs/profile.md` states the format of more keys (`LOW_BALANCE`, `HOSTNAME`, `WIFI_SSID`, `TG_CHAT_ID` of a group and others), says what the SSH host key files of a profile's folder are for, and its long table cells are sections below the table

### Fixed

- Agent skill: on GitHub it could take an earlier run of the repository for the one it had just started; it now waits for the new run, always names the version and reads the message of a failed run from its log
- Agent skill: a router this machine had never connected to was reported as "no key login"; the two failures are now told apart
- Agent skill: its examples named release 0.1.0, which cannot be built on GitHub, and the configurator's version line, the `test` field of a run and the generic image were described wrongly
- Docs: `docs/operators.md` named a chat line that `/balance` does not show, left out that a reply counts as the balance only within 10 minutes of a query the router sent, and gave a test step that could not be followed
- Docs: the commands of `docs/porting.md` that read a router's settings let the SIM's PIN and some Wi-Fi passwords through (`pincode`, `sae_password`, `key1` to `key4`); the filter now drops every option whose name looks like a password, a key or a PIN
- Docs: `docs/porting.md` named files that hold no such thing (watchcat and cron in `zz-lw-config`, `lw-linkwatch` in `generic.conf`) and left out tests and documents that carry the ZTE model or this repository's name
- Docs: `packages.md` gave eko.one.pl as the source of the LuCI apps that come from 4IceG's GitHub releases, a reason for `coreutils-stty` that no script of the image matches, and an image size "not yet measured"; it also left out that the signal log needs `modemdata`
- `profiles/generic.conf`: a comment said that a restart of the mobile connection costs about 40 s without internet; it is about 15 s
- Password card and `README.md` ("After flashing"): the hint about the network mode said "LTE only"; it now says that the router sets LTE at every start and switches to 2G (EDGE) only while LTE stays dead after a restart
- `./fetch-deps.sh --help` and `tests/vm/run-all.sh --help` ended with a line of the script's code
- Tests: the full build test skipped the modem and Wi-Fi packages of the default set when it compared an image with `packages.md`; it now checks them, refuses a table row it cannot read, and compares the package list of the VM bench, whose description claimed three packages it does not install

## [0.4.0] - 2026-11-20

### Added

- Profile: `TIMEZONE` may be left empty; the build then takes the time zone string for `ZONENAME` from the configurator's list, and stops when the zone is not on it
- Docs: `docs/porting.md`, a guide for moving lonewrt to another OpenWrt router with an LTE modem, written for a coding agent that does the port with you in a fork

### Changed

- Configurator: a profile loaded with an empty `TIMEZONE` keeps it empty, and the field appears with a note only when the build could not fill it (a zone not on the list)

## [0.3.0] - 2026-11-17

### Changed

- Configurator: the time zone is picked from a list, and the page fills in the time zone string the router's clock uses, so the two can no longer disagree
- Configurator: settings that matter only with another one appear when they apply: the WireGuard settings once WireGuard is on, the APN login once an APN is set, the low-balance alert once the Telegram bot is set, the SMS limits once an admin number is set; the root password and its hash hide each other
- Configurator: SSH keys go one per line, as in a `.pub` file; the profile text still joins them with `;`
- Docs: the LuCI flashing steps in `README.md` have been tried on an MF289F

## [0.2.1] - 2026-11-16

### Fixed

- A build on GitHub failed or hung at its tests, because GitHub's Ubuntu 24.04 machine has an older bubblewrap and Python and runs its steps with SIGPIPE ignored; the tests now pass there, so the run gives the image to download
- An `SSH_KEYS` entry whose key data ends in an extra `=` is now refused on every Python version, not only on newer ones

## [0.2.0] - 2026-11-16

### Added

- Build your image on GitHub, with no Linux machine: make a private repository from the template [lonewrt-build](https://github.com/DamianPala/lonewrt-build), put the profile into its secret `LW_PROFILE` and start the workflow; the run checks the profile, builds and tests the image and keeps it as a download for 7 days. Such a run needs both passwords set in the profile, so every run gives the same ones
- Configurator: one web page, hosted at https://damianpala.github.io/lonewrt/ or opened from disk, that writes a profile in the browser and sends nothing anywhere
- Agent skill for coding agents (`skills/lonewrt/SKILL.md`): it builds the person's image on their machine or on GitHub and flashes it after a backup, without showing a password or token
- Profile key `SSH_KEYS` for public SSH keys that may log in as root, also settable in the configurator

## [0.1.0] - 2026-11-15

First public release, experimental: it runs on one router in daily use.

### Added

- Build a flashable OpenWrt 25.12.6 image for the ZTE MF289F from one profile file; empty passwords are drawn at random and kept on a password card, so later builds keep them
- The settings live in the image, so a router reset with the button comes back configured, not as bare OpenWrt
- Self-repair of the LTE link: a lost data session is started again within seconds, otherwise the connection and then the whole router are restarted with growing waits, up to 6 restarts per outage (2 when the data package is used up or the SIM asks for its PIN), and the router switches to 2G while LTE stays dead
- Telegram bot with a button keyboard: link status, Wi-Fi, devices, newest SMS, speed test, balance, alerts, restart and help, also as typed commands
- The Wi-Fi button answers with a QR code photo and a caption that can be forwarded to a guest as it is
- Data used this month per device, with names you give devices from the chat
- Every SMS on the SIM is posted to the chat, including those that arrive during an outage
- Balance check for your operator with a small preset file (Telekom Montenegro included) and a weekly low-balance warning
- Messages when the internet is back (start, length, restarts it took) and when the router switches to 2G
- Optional healthchecks.io heartbeat, so you hear about a router that is offline from the outside
- Listed phone numbers can text `status` or `reboot` to the SIM, at most 5 restarts a day
- Optional WireGuard tunnel for remote access, LuCI apps for the modem, the LTE bands and SMS, persistent logs, and the release version in `/etc/lw-build`

[0.14.1]: https://github.com/DamianPala/lonewrt/compare/v0.14.0...v0.14.1
[0.14.0]: https://github.com/DamianPala/lonewrt/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/DamianPala/lonewrt/compare/v0.12.3...v0.13.0
[0.12.3]: https://github.com/DamianPala/lonewrt/compare/v0.12.2...v0.12.3
[0.12.2]: https://github.com/DamianPala/lonewrt/compare/v0.12.1...v0.12.2
[0.12.1]: https://github.com/DamianPala/lonewrt/compare/v0.12.0...v0.12.1
[0.12.0]: https://github.com/DamianPala/lonewrt/compare/v0.11.0...v0.12.0
[0.11.0]: https://github.com/DamianPala/lonewrt/compare/v0.10.0...v0.11.0
[0.10.0]: https://github.com/DamianPala/lonewrt/compare/v0.9.0...v0.10.0
[0.9.0]: https://github.com/DamianPala/lonewrt/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/DamianPala/lonewrt/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/DamianPala/lonewrt/compare/v0.6.0...v0.7.0
[0.6.0]: https://github.com/DamianPala/lonewrt/compare/v0.5.1...v0.6.0
[0.5.1]: https://github.com/DamianPala/lonewrt/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/DamianPala/lonewrt/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/DamianPala/lonewrt/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/DamianPala/lonewrt/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/DamianPala/lonewrt/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/DamianPala/lonewrt/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/DamianPala/lonewrt/releases/tag/v0.1.0

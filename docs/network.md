# What goes over the network

The build downloads the ImageBuilder and the official packages from `downloads.openwrt.org`, the modem tools `modemband` and `modemdata` and the Wi-Fi steering daemon `usteer-ng` with its LuCI app from `dl.eko.one.pl`, the Polish OpenWrt site that packages them, and three LuCI apps for the modem, the bands and SMS from 4IceG's GitHub releases.
When the host has no GNU awk, `fetch-deps.sh` also downloads gawk from `archive.ubuntu.com`.

The ImageBuilder, the third-party packages and the test files are pinned by sha256 in `deps.lst`.
The official packages are downloaded by the ImageBuilder and checked with OpenWrt's signing keys, which come inside the pinned ImageBuilder.
The build sends nothing about your profile anywhere.
[packages.md](../packages.md) lists what ends up in the image.

The router talks to the operator, the NTP pool and, depending on the profile:

| Destination | When | What it gets |
|---|---|---|
| `api.telegram.org` | Telegram keys set | SMS texts and senders, alerts, the replies to your commands (the Wi-Fi password among them) |
| your healthchecks.io URL | set | an empty GET every 5 minutes |
| `8.8.8.8`, `1.1.1.1` | IPv4 available | pings every 60 seconds to check the IPv4 link |
| `2001:4860:4860::8888`, `2606:4700:4700::1111` | IPv6 available | pings every 60 seconds to check the IPv6 link |
| the operator's DNS64 server | IPv6-only cellular connection | an AAAA lookup of `ipv4only.arpa` over the cellular link to find the prefix for IPv4 translation |
| the operator's DNS server | the link is down | a lookup of `openwrt.org`, at most one every 5 minutes, to tell a used-up data package from a dead link |
| the nearest speedtest.net server | you ask for a speed test | about 330 MB of test traffic |
| your WireGuard server | tunnel enabled | the tunnel |
| the operator's balance number | the weekly check and `/balance` | one SMS, which may cost money |
| your admin numbers | they text the router | one reply SMS each |
| Tailscale's control server, `login.tailscale.com` | Tailscale on | the sign-in, the router's name and its public keys |
| Tailscale's relay servers, `derpN-all.tailscale.com`, HTTPS on port 443 | Tailscale on, when two devices cannot connect directly | encrypted traffic between your devices, relayed |
| your other Tailscale devices | Tailscale on | encrypted traffic, directly over UDP port 41641 (Tailscale's default) when the network allows |

There is no telemetry. In a Tailscale image the OpenWrt package starts Tailscale with `TS_NO_LOGS_NO_SUPPORT=true`, so it does not upload its diagnostic logs to `log.tailscale.com`.
The bot answers only in the chat from the profile, and anyone in that chat can read the Wi-Fi password and restart the router, so keep it to people you trust.
A profile with a Telegram token, a WireGuard key, a heartbeat URL or admin numbers makes a private image: those values sit in the image as root-readable files, so do not pass that image on.
Any built image carries its Wi-Fi password and root hash, so share the repository, not a built image, and build one image per router.

Whoever gets hold of the router also has its WireGuard private key.
So on your WireGuard server allow the router's peer only its own tunnel address, and block connections from it into your network; the router never needs them.

## IPv6 on the LAN

A clean flash or button reset defaults to Auto (PDP type `ipv4v6`).
With an IPv6 call, OpenWrt assigns a /64 to `lan` from the delegated prefix or extends the session's routed /64 when the operator gives no delegation.
The router advertises that prefix and its DNS address once the LAN has the assignment and the cellular route is usable.
On a managed LAN, DHCPv6 stays disabled and the IPv6 prefixes come from the cellular session.
When the router detects IPv6 loss, odhcpd first tries to advertise the old prefix with a preferred lifetime of at most 60 seconds.
It then switches advertisements off with a final router lifetime of zero and resumes advertising when the session has a usable prefix again.
While IPv4 is healthy and netifd still lists an IPv6 call, `lw-linkwatch` reads that call's status once per pass and checks the call settings to confirm a new disconnect.
The withdrawal starts at a hotplug event of `wwan`, its children or `lan`, a change of the DHCP, network or system config, or the watcher's confirmed loss; an unreadable netifd status keeps the LAN as it is.
A change that did not reach odhcpd stays pending in RAM and the watcher or `wwan-recover` repeats it, so a withdrawal cut off between its two advertisements still completes.

A flash that keeps settings preserves the saved PDP type, including the `ipv4` that 0.6.0 and older images set.
The migration to the conditional /64 policy requires `dhcp.lan.interface=lan`, `ip6assign=60`, and no extra IPv6 policy options on the main LAN.
It matches the stock 0.6.0 settings, with RA and DHCPv6 in server mode and the stock SLAAC settings.
It also matches when RA and DHCPv6 are both disabled and the SLAAC settings are either stock or absent.
The migration checks the saved values, so a manually configured LAN that matches also moves to the new policy.
Each flash applies the profile's LAN address.
The unchanged stock ESP and UDP port 500 rules are limited to IPv4.
The image replaces odhcpd's init script. Running `apk upgrade odhcpd-ipv6only` restores the stock script, leaving the managed LAN IPv4-only until the next image flash.

## IPv4 lost while IPv6 works

With both an IPv4 and an IPv6 call, the router keeps the working IPv6 when IPv4 stops and cannot be restored in place.
After IPv4 has been lost for 10 minutes it reconnects once (`ifup wwan`, an outage of about 15 seconds).
While these dual-stack losses continue, the second reconnect waits at least 30 minutes after the first and the third waits at least 60 minutes after the second. A loss in a new session also has to last 10 minutes.
The count starts again after IPv4 has worked for 60 minutes without a break, or after a reboot. The chain can cause up to three short outages. If a reconnect brings up IPv6 alone, CLAT handles IPv4 as usual.
The session watcher service (`lw-linkwatch run`) makes the reconnects and keeps the count (in its memory, and in `/var/run/lw-linkwatch/v4chain`, in RAM, so a restart of the service keeps it). It counts only a loss it sees itself: the IPv4 call is gone from the modem and could not be restored in place. A manual `lw-linkwatch once` only says in the log that a reconnect is due. If the modem reports the IPv4 call up while IPv4 pings get no answer, nothing restarts the interface (it stays for a person). While `wwan-recover` is running, the reconnect waits; and for the minute around a reconnect the EDGE steps of `wwan-recover` (the switch to EDGE, the LTE probe and the way back) wait for the next cycle (a reservation file, 60 s at most). Ordinary starts delay nothing. Each reconnect writes one syslog line with the reconnect number, and the third one a line that no more follow.
A session with IPv4 alone, IPv6 alone (with or without CLAT) or IPv6 lost while IPv4 works is not touched by this (SPEC R49j).

## Tailscale

With `TS_ENABLED='1'` the image gives Tailscale these rules:

- The interface `tailscale0` is in its own firewall zone, `tailscale`. Input is accepted, so your devices reach the router. Output and forward are rejected, so the router starts no connection into your account.
- With `TS_ADVERTISE_LAN='1'` and the route approved, the zone forwards only to `lan`, and that forwarding is masqueraded: devices on the LAN see the router's LAN address, not the sender's. The rule matches any sender in Tailscale's range 100.64.0.0/10, so a WireGuard peer with an address in that range would be translated too. Nothing passes from `lan` or `wan` into the zone.
- Tailscale's own firewall handling is off, and it takes no DNS settings or routes from your account, so the firewall and DNS stay as the image sets them.
- Outgoing, the router uses UDP port 41641 (Tailscale's default), UDP port 3478 to learn its public address, and HTTPS port 443 to the control and relay servers. It opens no port on its internet side for Tailscale.

To limit what the router can reach in your account, [set the Tailscale access policy](tailscale.md#limit-what-the-router-can-reach).

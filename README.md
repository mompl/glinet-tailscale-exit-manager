<h1 align="center">TSEM: Tailscale Exit Manager</h1>
<p align="center"><b>Fail-closed exit-node manager for GL.iNet / OpenWrt routers.</b><br>Your router. Your exit node. Never the wrong way out.</p>

<p align="center">
  <a href="LICENSE"><img alt="License: Apache-2.0" src="https://img.shields.io/badge/license-Apache--2.0-blue"></a>
  <a href="https://github.com/mompl/glinet-tailscale-exit-manager/actions"><img alt="Tests" src="https://github.com/mompl/glinet-tailscale-exit-manager/actions/workflows/test.yml/badge.svg"></a>
  <img alt="Shell: POSIX sh" src="https://img.shields.io/badge/shell-POSIX%20sh-informational">
  <img alt="Routers: GL.iNet / OpenWrt" src="https://img.shields.io/badge/routers-GL.iNet%20%2F%20OpenWrt-0ea5e9">
</p>

<p align="center"><a href="https://mompl.github.io/glinet-tailscale-exit-manager/">Project page</a> · <a href="#install-one-step">Install</a> · <a href="docs/final-report.md">What is tested</a> · <a href="#donations">Support</a></p>

<p align="center">
  <img src="assets/gui-exit.png" alt="The TSEM page in the GL.iNet web UI: Germany is active via the primary exit node" width="640">
</p>

Fail-closed exit-node manager. Your LAN goes out through a Tailscale exit node you chose (all devices, or only the ones on your list),
or directly, or nowhere: it never silently falls back to your own internet connection.

<table>
  <tr>
    <td align="center"><b>SPLIT: only the listed devices use the exit node</b><br><img src="assets/gui-split.png" alt="SPLIT: two devices on the list use the exit node, everything else goes direct; devices can be renamed" width="300"></td>
    <td align="center"><b>Backup node took over</b><br><img src="assets/gui-failover.png" alt="Failover: the secondary exit node is active" width="300"></td>
    </tr>
  <tr>
    <td align="center"><b>BLOCKED: no device gets out</b><br><img src="assets/gui-blocked.png" alt="BLOCKED: no usable exit node, traffic is blocked on purpose" width="300"></td>
    <td align="center"><b>DIRECT: protection off, listed devices stay blocked</b><br><img src="assets/gui-direct.png" alt="DIRECT: protection off for everyone, the devices on the list stay blocked" width="300"></td>
  </tr>
</table>

<sub>These are the real interface file of TSEM (as shown under APPLICATIONS in the GL.iNet web UI), rendered with recorded replies of the real
controller on its mock backend, with neutral node names and documentation addresses. They are not photos of a live router. You can try it
on the <a href="https://mompl.github.io/glinet-tailscale-exit-manager/">project page</a>. Regenerate them with <code>tools/record-gui-fixtures.js</code>.</sub>

| Mode | What happens |
|---|---|
| **EXIT** (the protected mode; give it any name you like, e.g. "Germany" or "Office VPN": `--mode-label`, `TSEM_MODE_LABEL`) | All LAN traffic and the router's own traffic leave through the primary exit node. If it fails, the secondary takes over; if both fail, the router goes to BLOCKED. When the primary is healthy again it returns automatically. |
| **SPLIT** | Only the devices on the list use the exit node (with the kill switch and the failover); every other device and the router itself go out directly. With an empty list everything goes direct (a list that is empty protects nobody). |
| **DIRECT** | Protection off: normal internet through your WAN for the router and every other device. The devices on the split list are the exception: they stay BLOCKED and never go direct, not even in DIRECT. With an empty list DIRECT is fully open. |
| **BLOCKED** | Nothing gets out: no internet for any device and none for the router itself (no WAN leak), the list does not matter. You can choose it by hand; it is also what the kill switch does while EXIT has no usable exit node. |

Controls: GL.iNet web UI (**APPLICATIONS > Tailscale Exit Manager**), LuCI, the command line (`tsem`), Home Assistant, and the
physical toggle switch if your router has one (optional). The switch has two positions, **ON = EXIT, OFF = SPLIT, and it always wins**: every move sets EXIT or SPLIT at once, also out of DIRECT or BLOCKED, and after a reboot its position decides (`TSEM_HW_AT_BOOT`, default `switch`; `last` keeps the stored mode after a reboot). A DIRECT or BLOCKED chosen by hand therefore lasts until the next move of the switch or the next reboot. Routers without a switch (GL-E5800) keep their mode. Details: `docs/rc/operations.md`.

**Two public addresses (1.7.1):** the GUI shows the address through the exit node and the router's own direct address separately (`tsem egress --exit`); in SPLIT they differ on purpose. See `docs/rc/public-address.md`.

**Devices without Internet (1.7.0):** `tsem deny add MAC` keeps a device (an IP camera, say) off the Internet in every mode, also through the exit node and on connections that already exist; traffic inside the LAN stays open (`docs/rc/deny.md`). It is set in the GUI (card "Devices without Internet") or on the command line; Home Assistant control is not included yet.

**The GL.iNet page:** the status banner comes first, then the mode selection. The active mode glows in its tile and in the banner (EXIT green, SPLIT blue, DIRECT pink-red, BLOCKED yellow) with a stripe band and a label; DIRECT and BLOCKED also get a bolt every 3 seconds. While EXIT is still connecting, the EXIT tile says "waiting" and nothing glows; the BLOCKED tile glows only when you chose BLOCKED. The long explanations hide behind an (i) button on every card (remembered in the browser), the page shows "Loading the status ..." instead of a false error, and every device in the split list can get a name of your own with the pencil (`tsem device name MAC NAME`; kept after a restart and a firmware update).

> **Status (1.3).** Version 1.3 adds the SPLIT mode (only listed devices use the exit node), changes DIRECT so that listed devices stay blocked, lets the hardware switch choose between EXIT and SPLIT (it always wins), adds own device names and a new status banner (see `CHANGELOG.md`). Version 1.1 added an ordered list of up to 8 exit nodes, push messages without Home Assistant (ntfy/webhook), configuration backup/restore and access to the router over a WAN-side admin network. Version 1.2 adds the choice of your own or the public ntfy server with access tokens, temporary DIRECT (`tsem set direct --for 1h`), a leak test, and statistics with an optional weekly message (see `CHANGELOG.md`).

> **Hardware status.** Tested in network namespaces with real kernel netfilter and on real routers: **GL.iNet GL-MT3000** (firmware 4.11.x) and **GL.iNet GL-MG1300** (firmware 4.11.x) fully; **GL-E5800 (Mudi 7)** installed and checked with a simulated client (experimental, no real Wi-Fi client yet). 1.4.0 runs on these three routers. The hardware switch (ON = EXIT, OFF = SPLIT, always wins, also out of DIRECT and BLOCKED and after a reboot) was verified on a real router. **Not proven on a real router:** DIRECT and SPLIT with real clients over a longer time; the GL-X3000 is untested. Other GL.iNet/OpenWrt routers may work (the installer checks the device first and
> refuses what it does not recognise) but are untested. See `docs/final-report.md` for exactly what has and has not been tested.

> **Disclaimer: no warranty, use at your own risk.** TSEM changes the firewall and routing rules of your router. It is built to
> fail closed, but **no software can guarantee that no traffic ever leaks** (firmware differences, hardware offloading, bugs). Test
> it yourself with your router, firmware and clients, and keep a way to reach the router that does not depend on it (LAN cable,
> `ssh` over the LAN). It is not a replacement for advice from a security professional where your safety depends on it. The software
> is provided "as is" under the Apache License 2.0, without warranty of any kind, and the author is not liable for any damage, loss
> or consequence of its use (see `LICENSE`, sections 7 and 8). *Deutsch: Keine Gewährleistung und keine Haftung, Nutzung auf eigene
> Gefahr. Teste selbst und halte immer einen Zugang zum Router bereit, der nicht von TSEM abhängt.*

## Install (one step)

Requirements: a GL.iNet or OpenWrt router with **iptables**, **Tailscale installed, logged in and running**, and at least one
Tailscale **exit node** that is approved in your tailnet.

```sh
# on your computer: copy the release archive to the router, unpack it there, run the setup
scp tsem-<version>.tar.gz root@192.168.8.1:/tmp/
ssh root@192.168.8.1
cd /tmp && tar xzf tsem-<version>.tar.gz && cd tsem-<version>
sh setup.sh
```

`setup.sh` shows six steps with OK / WARN / FAIL, asks only for your exit nodes (and optionally the subnets behind them), and
ends with **SUCCESS**, **SUCCESS WITH WARNINGS** or **FAILED** plus a report file (`/etc/tsem/last-setup-report.txt`) you can attach to
an issue.

1. checks the router (tools, Tailscale, GL.iNet UI, hardware switch, free space)
2. installs everything in one transaction (any failure restores the previous state)
3. lets you pick the primary and secondary exit node from your tailnet
4. runs the self test
5. starts the service in **DIRECT** mode and proves the router still has internet; if not, it puts everything back
6. optional: switches to the protected mode (`--exit`)

It never switches to the protected mode by itself unless you pass `--exit`, and then it returns to DIRECT automatically if the
exit node does not come up.

Non-interactive: `sh setup.sh --yes --primary my-exit-node --secondary my-backup-node [--fallback third-node ...] [--exit] [--mode-label "Germany"]`
Options: `sh setup.sh --help`. Without a GL.iNet web UI the LuCI view is installed; without a hardware switch no switch hook is
installed (modes are set in the GUI, with `tsem set exit|direct`, or from Home Assistant).

The setup adapts to the router it runs on:
- **Missing IPv6 firewall tool:** if IPv6 is enabled in the kernel but `ip6tables` is missing, the package that matches the
  router's iptables flavour (`ip6tables-nft` or `ip6tables-zz-legacy`) is installed with `opkg`. This needs Internet on the router;
  `--no-deps` turns it off (the setup then stops and tells you which package to install).
- **Hardware toggle button:** if the router has one and its function is not set yet, the setup sets it to the tsem hook
  (`switch-button func=tailscale-de`; uninstall removes it again). A function you chose yourself (for example VPN) is never changed.
- **First start:** the setup starts in DIRECT and proves that the router still has Internet. The firmware reports the position of the hardware switch (if there is one) at every boot, so after the first reboot the mode follows the switch (ON = EXIT, OFF = SPLIT); a move of the switch decides at once. Until the firmware has reported a position, it is unknown.
- **Old prototype rule `ts_block_lan_leak`** (blackholes the LAN at boot): it is only reported; `--remove-legacy-rule` removes it, or
  you are asked in an interactive run. A backup is written to `/root/network.before-ts_block_lan_leak`.
- **Exit node names** come from Tailscale (give a name or a 100.x address, the other one is looked up).
- **An exit node the router already uses** (set in GL.iNet's own Tailscale page): tsem starts in DIRECT and would clear it, so the traffic
  would suddenly leave directly. The setup never decides that silently: without a choice it stops before changing anything.
  `--adopt-exit-node` takes the node over as the primary and goes straight to the exit-node mode (never through DIRECT); the GL.iNet
  page stops setting its own exit node (it re-applies it on every network event and would fight the failover), and `uninstall.sh`
  gives it back. If the exit-node mode does not come up, the previous exit node is set again and tsem is stopped.
  `--ignore-existing-exit-node` installs anyway and accepts the direct traffic.
- **GL-E5800 (Mudi 7):** this model has no hardware toggle switch, so it gets no switch hook. All other models are unchanged.

## Use

```sh
tsem status           # mode, state, exit node
tsem set exit         # protected mode (exit node + kill switch)
tsem set direct       # normal internet
tsem set direct --for 1h   # normal internet for an hour, then back to where it came from (30m, 2h, 90 = minutes; 1 minute to 24 hours)
tsem nodes            # exit nodes of your tailnet
tsem selftest         # checks the installation
tsem backup | restore # save / restore the settings (no secrets)
tsem-notify test      # send a test message (ntfy or webhook, see docs/rc/notifications.md)
```

**Watchdog.** If `tailscaled` is running but stops answering (seen when a small router runs out of memory), it is restarted after 45 seconds; the kill switch stays closed meanwhile and the selected exit node is kept. A `tailscaled` that has grown above 180 MB is restarted at night while the tunnel is idle. One that uses more than 200 MB while fewer than 60 MB are available is restarted at once (before the kernel kills it). Settings in `/etc/tsem/tsem.conf`: `TSEM_TS_WATCHDOG`, `TSEM_TS_RSS_MAX`, `TSEM_TS_RSS_HOUR`, `TSEM_TS_RSS_HARD`, `TSEM_TS_MEM_LOW` (0 turns the watchdog and the two memory limits off). Notification event `watchdog` reports each hang. `tsem diag` lists the incidents with the memory values.

## Remove

```sh
sh uninstall.sh --yes             # removes everything this package installed (backups restored)
sh install.sh --rollback --yes    # undo only the last installation
```

## More

`CHANGELOG.md`, `docs/rc/notifications.md` (messages to phones, own ntfy server), `docs/firmware-upgrade.md`, `docs/final-report.md` (what is tested, what is not), `docs/native-gui.md`, `docs/rc/operations.md`, `docs/rc/dns-ipv6.md`,
`docs/rc/router-egress.md` (what the kill switch allows and why), `homeassistant/` (integration), `docs/emergency-recovery.md`.
Run the tests: `sh tests/run.sh` (Linux with iptables; the packet tests need root and network namespaces).

## Donations

TSEM is free software. If it is useful to you, you can support its development voluntarily:

**Bitcoin:** `bc1quh4ucr0atp8h8q9xrzxvysypz0py3m8vpp0rny`

A donation is a voluntary gift. It creates no claim to support, features, updates or warranty. Please check the address against
this repository's `README.md` on GitHub before you send anything.

## Contributing and security

Contributions are welcome: see `CONTRIBUTING.md`. Please report security problems privately as described in `SECURITY.md`.

## License

Copyright 2026 mompl. Licensed under the Apache License, Version 2.0: see `LICENSE` and `NOTICE`.

# Changelog

## 1.7.3

Fixed
- **tailscaled could be killed by the kernel (out of memory) on a small router** (seen on a GL-MT3000: tailscaled at 216 MB on a 490 MB router, the exit tunnel and the whole split list were down for about 15 minutes). A `tailscaled` that uses more than `TSEM_TS_RSS_HARD` MB (default 200) while fewer than `TSEM_TS_MEM_LOW` MB (default 60) are available is now restarted at once, at any hour and also while traffic flows, at most once an hour (0 turns it off). A planned restart costs a few seconds.
- **The watchdog restart no longer lets the new `tailscaled` start while the old, large one is still in memory:** the old process is stopped first (SIGKILL after 8 seconds), then the new one is started.
- `tsem selftest` no longer warns `hw-select` on a model without a toggle button (GL-E5800, GL-X3000: empty `switch-button` section). A section with options but no function, or a different function, still warns.

## 1.7.2

Fixed
- **Device names were missing in the GUI after a reboot or firmware update** (camera tiles showed "no name"). The names came only from the DHCP lease file, which lives in RAM and is empty after a reboot until every device has renewed its lease. The names themselves were never lost: the GL.iNet client list (`/etc/config/gl-client`, `alias`) and static DHCP hosts (`/etc/config/dhcp`, `name`/`tag`) keep them. The device cards now use, in this order: your own name from TSEM (pencil) > the GL.iNet alias > the static DHCP name > the lease host name. Own names are unchanged and still win.

## 1.7.1

Added
- **Two public-address cards in the GUI**: "Public address, exit path" (measured through the tunnel interface: what the exit-node devices show) and "Public address, direct path" (the router itself). In SPLIT mode the old single card showed only the router's own address, which looked like a leak although the listed devices were leaving through the exit node. `tsem egress --exit [--json] [--refresh]`, API `egress` with `{"path":"exit"}`, answers carry `"path"`. See `docs/rc/public-address.md`.

Fixed
- **Log noise `can't open /var/run/tsem/ts_grace: no such file` every tick** (since 1.6.0, harmless): a failing `<file` redirect reports before a later `2>/dev/null` applies. The same pattern is fixed for the other small state files (`ts_hung`, `hourly`, `dnsup`, `ts_rejuvenated`, `history.alive`, `report_last`). New test: a tick prints nothing on stderr when these files do not exist.

## 1.7.0

Added
- **Devices without Internet**: `tsem deny add|remove|list MAC` (`TSEM_DENY_MACS`, up to 16). A listed device (an IP camera, say) is rejected for everything the router forwards, in every mode and also through the exit node, also on connections that already exist; traffic inside the LAN stays open. The rules are the first of the TSEM chain, in front of tailscaled's own accept for traffic to its interface (which made ordinary firewall rules and the GL.iNet client block ineffective on the exit path). Verified like the kill switch. See `docs/rc/deny.md`.
- Netns tests with the real kernel: direct, exit, established connection, flushed firewall.

- **GUI:** a card "Devices without Internet" (German: "Geräte ohne Internet") under the devices of the SPLIT mode, built from the same tiles: name, address, online state, a switch, rename, add by address. New API call `deny_set` (write) and a `denied` flag in `devices`.

Not included yet: Home Assistant control for the list (GUI, command line and `tsem.conf` work).

## 1.6.1

Fixed
- **The public address (GUI card, Home Assistant sensors, `tsem egress`) was empty while the kill switch is closed** when the router's own resolver list names only an upstream the guard blocks (e.g. a private WAN resolver in `resolv.conf`; curl exit 6). The name is now resolved once through the local resolver (dnsmasq on 127.0.0.1) and the request repeated with `--resolve`. The leak test benefits too. Found on a GL-MT3000 after a Home Assistant restart; tested with stubs and read-only on that router (the request through the exit path works).

## 1.6.0

Changed
- **Faster recovery from a hung `tailscaled`.** While it does not answer, or was just restarted, the exit nodes are no longer judged: the selected node and the guard stay as they are and the state reads DEGRADED. Before, the nodes were counted as failed, put into backoff and had to be selected and proven again after the restart. For 30 seconds after a restart a failed check does not count.
- The watchdog now waits 45 instead of 90 seconds (`TSEM_TS_WATCHDOG`; a value set in `tsem.conf` is kept).

Added
- **Message after a watchdog restart** (new event `watchdog` for `tsem-notify`): sent once the exit node works again, with the duration and the memory values; a second text if three restarts within an hour did not help. Routers with their own `NOTIFY_EVENTS` line have to add `watchdog` to it.
- **Preventive restart:** a `tailscaled` that uses more than `TSEM_TS_RSS_MAX` MB (default 180, 0 = off) is restarted in the hour `TSEM_TS_RSS_HOUR` (default 4, router local time), only while the tunnel is nearly idle (below 20 kB/s) and at most once a day. EXIT and SPLIT only. This interrupts the tunnel for a few seconds.

Fixed
- The incident log could record the memory of a helper process instead of that of `tailscaled`.

Tested on a router (1.5.0, GL-MT3000, `tailscaled` frozen with SIGSTOP): detected after 16 s, restarted after 112 s, traffic again after 134 s. The faster path of 1.6.0 and the preventive restart are tested with a simulated daemon.

## 1.5.0

Added
- **Watchdog for a hung `tailscaled`.** On routers with little memory `tailscaled` can stop answering for many minutes while its process stays alive (observed on a GL-MT3000: 26 minutes, ended only by the kernel's out-of-memory killer). The kill switch correctly blocks everything in that time. Now, in EXIT and SPLIT, a `tailscaled` that runs but does not answer for `TSEM_TS_WATCHDOG` seconds (default 90, minimum 30, 0 = off) is restarted. It never reacts to a missing Internet connection or a failing exit node, never starts a `tailscaled` that is not running, does not touch the guard, and restarts at most 3 times per hour.
- **Incidents:** `/etc/tsem/incidents` records when an exit node stops being active, when `tailscaled` does not answer and every watchdog restart, with the available memory and the memory of `tailscaled`. `tsem diag` shows the last 20, `tsem report` counts the restarts.

Changed
- While `tailscaled` does not answer, a probe round asks it once instead of three times, so the controller reacts sooner.

Not covered
- The watchdog does not prevent memory shortage; it shortens the outage. The restart path is tested with a simulated daemon only, not yet with a really hung `tailscaled` on a router.

## 1.4.0

Changed (breaking for scripts and dashboards that read the mode)
- **The exit-node mode is now called `exit` everywhere; `german` is gone as a name.** It is `exit` in `tsem status` and `--json` (`mode`, `guard`), in the ubus/API `set_mode` argument, in the intent file, the firewall rule marker (`tsem:exit`), the GUI, the MQTT state, the Home Assistant sensor value and the select. Reason: the mode is "all traffic through the exit node", the country was never part of it.
- **Compatibility, so nothing goes BLOCKED by the update:** an intent file written by 1.3.x (`mode=german`) is still read and rewritten as `exit` on the next change; `tsem set german`, `--if-mode german,...`, `set_mode` with `german`, `setup.sh --german`, `install.sh --initial-mode german`, a hardware state file with `german`, a stored DIRECT return mode or serve "previous mode" of `german` are all accepted as `exit`; a live firewall chain still marked `tsem:german` is read as the exit guard until the next apply replaces it. The Home Assistant integration reads `german` from a 1.3.x router as `exit`.
- **Not renamed on purpose:** the MQTT command topic `<base>/cmd/german` and the entity id `german_internet` (existing Home Assistant entities and automations keep working); the mode select `<base>/cmd/mode` takes the visible names EXIT, SPLIT, DIRECT, BLOCKED as before.
- **Downgrade:** a 1.3.x router cannot read an intent file written by 1.4.0 (`mode=exit` is unknown to it, so it would treat the router as BLOCKED, never DIRECT). Before going back to 1.3.x run `tsem set direct`, install the old version, then choose the mode again.
- **Home Assistant integration 1.4.0 needs router 1.4.0** (it sends `exit`).

Added
- **Home Assistant: a *Mode* select** (`select.<device>_mode`) with the options `exit`, `split`, `direct`, `blocked` (same values as the *Operating mode* sensor). It shows the desired mode; the attributes `reached` and `state` show what was verified. `direct` sends the confirmation like the switch does. BLOCKED counts as reached when the guard really is closed.

## 1.3.2

Changed
- **GUI: a mode change shows its progress.** From the click until the chosen mode is really in force the banner says "Switching to ..." with a moving bar in the target colour, the target tile pulses ("being set") and the old tile fades ("ending"). The page asks the controller every 1.5 s; after 30 s the banner says it takes longer and shows the real situation underneath.

## 1.3.1

Added
- **MQTT bridge: a *Mode* select for all four modes** (EXIT, SPLIT, DIRECT, BLOCKED; command topic `<base>/cmd/mode`, exact payloads only, never retained) and the sensors *Hardware Switch*, *Switch Matches Mode* and *Split Devices*. The older *German Internet* switch is unchanged.

Changed
- `install.sh` prints a note when an existing `/etc/tsem/tsem.conf` still has `TSEM_HW_AT_BOOT=last` (never rewrites it).

## 1.3.0

Changed (behaviour)
- **DIRECT never lets a device on the list go direct.** With a non-empty device list, DIRECT is "protection off for everybody else": the router and every other device go out directly, the devices on the list stay BLOCKED (kill switch closed for them, no exit node). With an empty list DIRECT is exactly as before. BLOCKED still stops every device. The list also decides at once: adding the first device while in DIRECT closes it, removing the last one opens DIRECT again (no waiting for the next poll).
- **The hardware switch always wins, from the first moment.** ON = EXIT, OFF = SPLIT (OFF used to be DIRECT). Moving the switch sets EXIT or SPLIT at once, from any mode, also out of DIRECT and BLOCKED, and after a reboot its position decides (`TSEM_HW_AT_BOOT` now defaults to `switch`; `last` keeps the stored mode after a reboot). A DIRECT or BLOCKED chosen by hand therefore lasts until the next move of the switch or the next reboot; `hw_match` is `no` for them. `tsem set --if-mode LIST` stays available for scripts.
- **Home Assistant:** the integration counts SPLIT and DIRECT-with-a-list as "reached" and shows `split` / `blocked` in the operating-mode sensor; its mode switch is still ON = EXIT, OFF = DIRECT (explicit), and shows SPLIT and BLOCKED as unknown. The MQTT bridge got a *Mode* select for all four modes right after the release (see Unreleased).
- **Upgrading: an old `TSEM_HW_AT_BOOT=last` stays.** The installer never rewrites `/etc/tsem/tsem.conf`, so a router whose configuration was saved before 1.3.0 (for example by the GUI) still has `TSEM_HW_AT_BOOT=last` and keeps the stored mode after a reboot. `install.sh` now prints a note when it finds that line; to follow the switch run `tsem config set TSEM_HW_AT_BOOT=switch`.
- **The BLOCKED tile glows only when BLOCKED was chosen.** While EXIT is still connecting (the kill switch is closed for a moment) the EXIT tile says "waiting" and nothing glows.

New
- **Own names for devices.** `tsem device name MAC [NAME]` (empty name removes it), API `device_name`, a pencil in every device tile. Stored in `/etc/tsem/devices.conf` (kept by firmware updates, part of `tsem backup`/`restore`); the DHCP name stays as the fallback.
- **GUI: mode selection first, explanations on demand.** The mode tiles sit directly under the status banner, each with a readable text; the active mode glows in its tile and in the status banner (EXIT green, SPLIT blue, DIRECT pink-red, BLOCKED yellow) with a stripe band and a label; DIRECT and BLOCKED also get a bolt every 3 seconds (the glow stays when "reduce motion" is on). The long explanations are hidden behind an (i) button per card and remembered on the device. The page shows "Loading the status ..." instead of a false error until the first answer arrives.
- **Profiles.** A profile is a saved list of exit nodes (names and mode label included), for example one per country. `tsem profile list [--json] | show NAME | save NAME | use NAME [--force] | delete NAME`, API `profile_list` / `profile_use`, a "Profile" card in the GL.iNet page. A profile holds nothing else: protection settings stay global, so a profile can never weaken the kill switch. Switching never opens the guard (the controller verifies the new nodes from scratch); in the exit mode a switch to nodes that cannot be used is refused unless `--force`. Up to 8 profiles in `profiles.conf`, included in `tsem backup` / `restore`. See `docs/rc/profiles.md`; the plan for the rest of 1.3.0 is `docs/design-1.3.0.md`.
- **Serve mode.** Every TSEM router can offer itself as an exit node for your own Tailscale devices. `tsem serve on|off|status [--json]`, API `serve_set` (turning on needs `confirm`), `serve` in status and JSON, a "Offer as exit node" card in the GL.iNet page. Off by default on every router; an install or an update never turns it on. Tailscale cannot offer and use an exit node at the same time, so `serve on` leaves the exit mode for DIRECT (the previous mode is remembered) and `serve off` brings it back; `tsem set exit` is refused while serving, BLOCKED is never left by serving, and `serve off` never opens the guard. The offer must still be approved in the Tailscale admin console (TSEM cannot do that). See `docs/rc/serve.md`.
- **Split mode.** A new mode next to EXIT, DIRECT and BLOCKED: only the devices on a list (identified by their MAC address, up to 16) use the exit node, with the kill switch and the failover; the router itself and every other device stay DIRECT. `tsem set split`, `tsem device list [--json] | add MAC | remove MAC`, setting `TSEM_SPLIT_MACS`, API `devices` / `device_set` and mode `split` in `set_mode`, a "Split" tile and a "Devices" card (names from the DHCP leases) in the GL.iNet page, `scope` and `split_macs` in the status. The exit-node logic is the one of the exit mode; the rules are per device: a MAC match in `TSEM_FWD` (reject unless it goes into the tunnel) and a mark (`0x1000000/0xf000000`, outside the bits tailscale uses) that the policy-routing rules act on, so a listed device is routed through table 52 or prohibited, never sent out directly. An empty list protects nobody (never "everybody"). The DNS of a listed device goes straight to `TSEM_DNS_REDIRECT` / `TSEM_DNS_ROUTER`. The egress probe is bound to the tunnel interface because the router itself is direct. Changing the list re-applies the rules at once and flushes the connections of the devices concerned. Verified in network namespaces (real kernel, two clients on a bridge, 13 scenarios); see `docs/rc/split.md`.
- **Fixed: a setting that shapes the installed rules was re-applied with its old value.** `tsem config set` re-read the file with the values of the first read still in place (the allowed networks, now also the split list). It re-reads cleanly now (`conf_reload`).
- **Profiles from the GUI.** The "Profile" card can save the current exit nodes under a name and delete a profile (API `profile_save` / `profile_delete`).

## 1.2.1

Fixed
- **Names did not resolve in the exit mode when the router's own resolver used a private upstream behind the uplink** (a travel router behind another router; found on real
  hardware in 1.2). Cause: dnsmasq binds its upstream sockets to the uplink interface, so the F03 redirect to `TSEM_DNS_ROUTER` could not move the query into the tunnel and the kill
  switch correctly rejected it there. Now, while a protected mode is active, tsem gives dnsmasq one small temporary file in `/tmp/dnsmasq.d` (RAM only, nothing in `/etc` is touched)
  with `server=<TSEM_DNS_ROUTER>`; DIRECT, the stop and the uninstall remove it again. New setting `TSEM_DNS_UPSTREAM` = `auto` (default: only when an upstream is private and not
  reachable through the LAN or the tailnet), `on`, `off`. Switching modes restarts dnsmasq once (a short DNS pause); nothing is opened by this.
- `tsem selftest` no longer warns about such an upstream when this is handled. The manual `uci` workaround from 1.2.0 is no longer needed (and can be removed).

## 1.2.0
## 1.2.0

Known limitation in 1.2.0 (fixed in 1.2.1), found on real hardware while testing 1.2
- A router whose own resolver (dnsmasq) uses a **private upstream resolver** (a travel router behind another router) cannot resolve names while the exit mode is active; the failure is closed, not open.
  `tsem selftest` and `tsem leaktest` now report it. Workaround and cause in `docs/rc/dns-ipv6.md`; a fix in tsem is planned.

New
- **Statistics and a weekly report.** `tsem report [--days N] [--json] [--notify]`: time in each mode, failovers, BLOCKED episodes, restarts. A small history (a few lines a week, only on changes) is kept;
  time the router was off is not counted as a mode. Optional weekly one-line message (add `report` to `NOTIFY_EVENTS`), a Statistics card in the GL.iNet page, API `report`. See `docs/rc/report.md`.
- **Leak test.** `tsem leaktest` (button "Leak test" in the GL.iNet page, API `leaktest`): checks the router's own traffic and rules in the current mode, in EXIT that the
  address seen outside is not your own uplink address (compared with the address remembered from DIRECT), IPv6, DNS and the kill switch; in BLOCKED that nothing leaves.
  Read-only. See `docs/rc/leak-test.md`.
- **Temporary DIRECT.** `tsem set direct --for 1h` (30m, 2h, 90 = minutes; 1 minute to 24 hours), in the GL.iNet page a "DIRECT for" choice, API `set_mode` with `duration`.
  The controller itself brings the router back to the mode it came from (EXIT or BLOCKED) when the time is over: no GUI and no Home Assistant needed. The timer
  belongs to that one DIRECT: any later action of yours (`tsem set`, the switch, the GUI) voids it, so nothing switches back by surprise; `tsem set direct` again removes it.
  A damaged timer file is ignored; if the clock goes backwards the router returns to protection. `tsem status` shows `direct_until` and `direct_return`.
- **Messages: choose your server.** Your own ntfy server or the public ntfy.sh, your choice; TSEM ships no address of anyone. Every address has its own
  access token (`NOTIFY_TOKEN_FILE`, `NOTIFY_TOKEN_FILE_FALLBACK`). `tsem-notify setup | show | token`, `setup.sh --notify-server/--notify-topic/--notify-token-file/--notify-fallback-server/--notify-public`,
  and a **Messages (ntfy)** card in the GL.iNet page (new API methods `notify_get`, `notify_set`, `notify_test`; not yet in LuCI). A topic or a token is never printed or returned.
  `tsem-notify test` names the server only. See `docs/rc/notifications.md`.

## 1.1.0

New
- **Ordered list of exit nodes (1 to 8).** Failover walks down the list; when all fail the router is BLOCKED (never DIRECT). Auto-return goes to the
  best healthy rank, not only rank 1. `setup.sh --fallback NAME` (repeatable), `tsem config set TSEM_NODES=... TSEM_NODE_NAMES=...`, the GL.iNet
  page (add/remove fallbacks), LuCI and the Home Assistant sensor show the whole list (`active_rank`, `node_list`). Configurations and a running
  failover state of 1.0 keep working unchanged.
- **Messages without Home Assistant** (`tsem-notify`, ntfy or webhook): failover, blocked, recovered, exit, direct, error. A message that cannot be
  sent while the kill switch is closed waits in a queue. `NOTIFY_URL_FALLBACK` is a second address (for example a server on the tailnet). The text
  names the exit node. Manual `set direct` / `set blocked` send a message too. See `docs/rc/notifications.md` (own ntfy server in Docker, public
  address for phones, tailnet address for routers).
- **`tsem backup` / `tsem restore`** of the settings (no mode, tokens or passwords).
- **Admin network while protected** (`TSEM_ADMIN_SUBNETS4/6`, `setup.sh --admin-subnet`): keep the router reachable over a WAN-side private network
  (for example the Wi-Fi uplink of a GL-E5800) in EXIT and BLOCKED.

Changed
- **`setup.sh` keeps a protected router protected.** Updating a router that is in the exit or blocked mode no longer passes through DIRECT
  (found on a Mudi 7, where it was open for about two minutes). If anything fails it stays closed.

Fixed
- GitHub CI: tests that need root run with sudo, scripts have their executable bit.

Firmware upgrades (field notes, GL-MG1300 4.11.1 -> 4.11.2): tsem survived and restored itself, including `ip6tables`. On a GL-E5800
(4.10.3 -> 4.10.4) the upgrade removed tsem completely, including the keep list: check `tsem status` after every firmware upgrade and run
`setup.sh` again if it is gone. Until then the router has NO kill switch. See `docs/firmware-upgrade.md`.

## 1.0.0
First public release (pre-release rc1): DIRECT / EXIT / BLOCKED, failover with hysteresis, kill switch, GL.iNet / LuCI GUI, Home Assistant integration.

Also in 1.1.0: `tsem selftest` warns (`multiwan`) when GL.iNet multi-WAN runs in balance mode with two uplinks (see docs/firmware-upgrade.md).
- **Firmware-upgrade protection written twice**: the keep list is now also installed as `/lib/upgrade/keep.d/tsem` (it keeps itself), not only as a block in
  `/etc/sysupgrade.conf`, because on a GL-E5800 the block did not survive and tsem was gone after the upgrade.

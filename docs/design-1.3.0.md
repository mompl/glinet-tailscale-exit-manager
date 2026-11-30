# Design draft: TSEM 1.3.0 (profiles, per-device rules, self-update)

> **Note (final 1.3.0):** this is the design written before the implementation. The built behaviour differs: SPLIT is a mode of its own (not an exception in DIRECT), DIRECT keeps the devices on the split list blocked, the hardware switch moves between EXIT (ON) and SPLIT (OFF) and always wins, and devices can have own names. The authoritative descriptions are `CHANGELOG.md`, `docs/rc/split.md` and `docs/rc/operations.md`.

Status: **draft for discussion, nothing is built yet.** Written after 1.2.1. Decisions that are not mine to take are listed at the end.

TSEM's promise is the kill switch: nothing leaves the router outside the exit node unless the user chose DIRECT. Every feature below is judged
against that promise first, convenience second. Where a feature could weaken it, the design says how, and what is proposed instead.

## Update after discussion (the travel case decides the scope)

Use case named by Chris: travelling (for example in Malaysia) with the GL-E5800, choosing between **German**, **Indonesian** and **local (Malaysian)**
Internet. German = the exit nodes at home, Indonesian = the router in the Lanna network (gllanna) as an exit node, local = DIRECT on the uplink.

Scope now, in this order:

1. **Profiles** (section 1), with the selection "Germany / Indonesia / Local (DIRECT)" in the GUI. **A profile never falls back to another country:**
   the backup stays inside the profile; if the whole country is down the router goes BLOCKED and says so (a silent change of country would
   mislead the user about where the traffic comes out).
2. **Serve mode** (new, section 4): every TSEM router can offer itself as an exit node for the user own Tailscale devices.
3. **Per-device overrides** (section 2, agreed model): the router mode is the rule, a device may get the opposite as an exception.
4. **Self-update**: dropped for now; at most a notification when a new version exists.

## 4. Serve mode (the router offers itself as an exit node)

Tailscale does not allow a device to advertise an exit node and use one at the same time (to be verified on the hardware, the 1.2 selftest already warns about it).
So serving and the TSEM exit mode exclude each other.

- `tsem serve on`: leaves EXIT, sets the router to DIRECT for its own traffic, runs `tailscale set --advertise-exit-node` and verifies that the
  prefs show it. `tsem serve off`: removes the advertisement and restores the mode that was active before (stored in the state directory).
  `tsem set exit` while serving is refused with the reason (or needs `serve off` first); the GUI shows both states and the way out.
- **Default off, on every router.** Offering an exit node lets other devices of the same tailnet use this uplink and its address; the exit node must also be
  approved in the Tailscale admin console (TSEM cannot and must not do that). Not on by accident: no setting turns it on at install, an update never changes it.
- Visible: `serve` in status and JSON, a GUI card, a notification event when it is switched on.
- Forwarding from `tailscale0` to the uplink: the kill switch only acts on LAN-origin traffic, so it does not block it, but the GL.iNet firewall zones may. **To be
  measured on gllanna before anything is promised** (the GL-E5800 and GL-MG1300 later).
- Serving needs a protected-mode decision: while serving, the router itself is unprotected (DIRECT). Chris accepted this for gllanna.
- Tests: mock (state transitions, refusal rules, restore of the previous mode, never serving while BLOCKED, never opening the kill switch by `serve off`);
  hardware on gllanna (an exit node client reaches the Internet through it and shows its address).

## 1. Profiles (switching the destination country with one step)

### Goal
Today the exit nodes are one ordered list (`TSEM_NODES`, up to 8). To change the country a user edits that list. A **profile** is a saved list
under a name ("Germany", "Home"), switched with one command or one tap.

### Design
- A profile holds: the ordered node list with names (same validators as `tsem config`), an optional mode label, and nothing else. Notification
  settings, subnets and the kill-switch options stay global, so a profile can never change protection settings.
- Stored as `/etc/tsem/profiles/<NAME>.conf` (mode 600, key=value, `TSEM_NODES`, `TSEM_NODE_NAMES`, `TSEM_MODE_LABEL`). The active name is in
  `/etc/tsem/profile`. Names: `[A-Za-z0-9_-]{1,20}`, at most 8 profiles. Included in `tsem backup` / `restore` and in the firmware-upgrade keep list.
- CLI: `tsem profile list | show NAME | save NAME | use NAME [--force] | delete NAME`. `save` stores the current list.
- API (rpcd): `profile_list` (read), `profile_use` (write, only the name). GUI: a card "Profile" with a selection and a button. The GUI never
  sends node addresses for this, only a name, so it cannot be used to inject values.
- `use` is **one step under the controller lock**: validate the file, check that the nodes exist in `tailscale status` and are online
  (`verify-nodes`), write the node list, reapply. The guard is never opened: the failover machine restarts at rank 1 with the guard closed
  (`german` stays `german`, `blocked` stays `blocked`). If no node of the new profile is usable, `use` refuses and changes nothing; `--force`
  applies it anyway and the router goes BLOCKED, which is safe.
- Mode changes are not part of a profile: switching a profile in DIRECT only changes what EXIT will use later.

### Risks and alternatives
- A typo in a profile can make EXIT unusable: mitigated by the check above and by BLOCKED being the failure mode.
- Alternative: profiles including per-profile ntfy or DNS settings. Rejected: it multiplies the ways a profile can weaken protection.
- Alternative: automatic country choice by latency or geo-IP. Not part of 1.3.0 (see "Later").

### Tests
Unit (mock): save/use/delete, invalid names and files, unusable nodes (refused, unchanged), `--force`, guard never `open` during `use`, backup
contains profiles. API ACL test. GUI card test. netns: the guard stays closed during a switch.

## 2. Per-device overrides (agreed model)

The **router mode stays the rule for every device, including unknown and new ones**; a device can get one exception. No device has to be known in advance.

| Router mode | Unknown / new device | Exception per device |
|---|---|---|
| EXIT | through the tunnel, protected from the first packet | **direct** |
| DIRECT | direct | **exit** (kill switch for this device only) |
| BLOCKED | nothing | none: BLOCKED means nothing leaves, bypass devices included |

The router itself always follows its own mode. Typical case (one laptop through the exit node, everything else direct): router mode DIRECT, exception "exit" for the laptop.

### Design
- Device = **MAC address** (survives DHCP changes). Phones must use a fixed (not rotating) private Wi-Fi address for the network: the GUI says so. Stored as
  `TSEM_DEVICE_EXIT` and `TSEM_DEVICE_DIRECT` (lists of MACs, 16 each, no duplicates, a MAC is in at most one list); changed by `tsem device exit|direct|default MAC`,
  the API and the GUI (a card "Devices" fed by the DHCP leases and the neighbour table, with names).
- Mechanism: netfilter `mangle` marks the packets of a device by MAC (IPv4 and IPv6); an `ip rule` per mark chooses table 52 (exit) or the main table (direct);
  the forward guard rejects a device marked "exit" when the tunnel is not usable (fail closed, only that device); in EXIT mode the unmarked default stays as today.
  The existing guard rules for the router mode are kept; the exceptions are rules added before them and removed again with the mode or `teardown`.
- DNS: a device that goes through the tunnel has its port 53 redirected straight to `TSEM_DNS_ROUTER` (not via the router resolver, whose upstream sockets are bound to the
  uplink, see 1.2.1). Local names do not resolve for such a device. A direct device uses the router resolver as before.
- IPv6: for devices set to "exit" in DIRECT mode IPv6 is rejected (by MAC) so nothing passes the tunnel; "direct" devices in EXIT mode may use IPv6 on the uplink (stated in the GUI).
- Applying a change flushes the device's conntrack entries so it takes the new path at once.
- Visibility: `tsem status`/JSON list the exceptions; the GUI warns while a "direct" exception exists in EXIT; `tsem leaktest` reports it as `WARN device-direct`
  (configured, not a failure); optional notification event `newdevice` ("new device in the Wi-Fi: name, MAC", default off) and `rules` when an exception is added.

### Risks and open technical points (to be measured on hardware, not assumed)
- `xt_mac` and `xt_mark` are loaded on the GL-MT3000; the `MARK` target and the behaviour with the GL.iNet firewall zones and flow offloading on each model are not proven yet.
- **Measured 2026-11-28 (Mango GL-MG1300 fw 4.11.2, Mudi GL-E5800 fw 4.10.4):** a rule with `-m mac --mac-source` + `-j MARK --set-xmark` and `CONNMARK --save-mark` can be created and removed in the mangle table on both (Mudi: legacy and nft iptables; Mango has only the nft-based `iptables` 1.8.7, no `iptables-legacy` binary, so the backend must not assume the legacy tool for this feature). Marks in use: Tailscale 0xff0000 (and 0xff00 in one chain on the Mudi), so per-device marks must use bits outside both, e.g. `0x0f000000`. Flow offloading is enabled on Mango and Mudi (`flow_offloading=1`): packets of an offloaded connection skip the mangle rules, so a change must flush the device's conntrack entries and the rules must be in place before the first packet. Real forwarding behaviour (device routed through table 52, direct exception) is still to be tested with a client device.
- A device with a rotating MAC cannot be tracked. A device behind another router or switch shares the MAC of that router.
- "Direct" exceptions in EXIT are the first deliberate gaps in the kill switch design: only MACs, visible warning, leak-test line, notification.

### Tests
Unit: validation, rule text per mode and exception, none in BLOCKED, removed with the mode and `teardown`, conntrack flush on change. **netns:** two clients, one exception: the
excepted client reaches the uplink, the other one does not, and the reverse in DIRECT; tunnel down: only the "exit" device is blocked; BLOCKED blocks both; no rule survives DIRECT.

## 3. Self-update

### Goal
Users learn that a new version exists and can install it with one step instead of copying archives.

### The danger
An updater is code that runs as root on the router and is fetched from the Internet. A compromised GitHub account or release would otherwise
become root on every router. `SHA256SUMS` from the same release proves nothing here, because an attacker replaces both files.

### Design
- **Signed releases.** The maintainer signs `SHA256SUMS` offline with `usign` (ed25519, part of OpenWrt: present on the GL-MG1300; the key
  pair is made with `usign -G`). The **private key never goes into the repository, CI or a router.** `SHA256SUMS.sig` is a release asset.
  The public key ships inside the package (`/etc/tsem/update.pub`).
- `tsem update check`: read-only. Asks the GitHub releases API of the configured repository over **HTTPS only**, compares versions, prints the
  new version and the changelog link. Setting `TSEM_UPDATE_CHANNEL=stable|prerelease` (default `prerelease` while there is no stable release).
  An optional weekly check in the existing hourly tick sends a notification event `update` (setting `TSEM_UPDATE_CHECK=off|notify`, default `off`).
- `tsem update apply [--yes]`: downloads package, `SHA256SUMS` and `.sig` to a fresh directory in RAM; **verifies the signature first,
  then the checksum, then that the version is newer** (a downgrade needs `--allow-downgrade`); only then it unpacks and runs the normal
  `setup.sh --yes` that is also used by hand, which keeps the mode and configuration. A failed self-test after the update rolls back with the
  existing `install.sh --rollback`. Nothing downloaded is executed before the signature has been verified.
- **Never unattended:** no automatic apply, no cron. Only an explicit command or button. The router refuses in BLOCKED (its own Internet is
  closed on purpose) and says why.
- Allowed hosts: `api.github.com`, `github.com`, `objects.githubusercontent.com` and nothing else, no downgrade to HTTP, redirects only
  inside that list.
- Releases are produced by the existing reproducible build; the signing step is added to the release script and run by the maintainer.

### Risks and alternatives
- **Chicken and egg:** 1.2.x has no public key. 1.3.0 must be installed by hand once; updates work from 1.3.0 on.
- **Key loss or compromise:** a lost key means a new key and a manual install. A rotation path would be a new key signed by the old one; proposed
  but not in 1.3.0.
- The signature protects against a changed release, not against a malicious maintainer (that is inherent) or a vulnerable `setup.sh`.
- Alternative A: **notify only** (`check`, no `apply`). Much smaller, no new root-code path, no key to manage. The user installs by hand as today.
- Alternative B (proposed above): notify plus signed `apply`.
- Alternative C: use the OpenWrt package manager (an own feed). More infrastructure and a signing system of its own; not proportionate.

### Tests
Unit with a local test key and a fake release directory: good signature accepted; bad or missing signature, wrong checksum, older version,
unknown host, HTTP URL and a truncated download all refused with nothing changed; failed self-test triggers rollback; BLOCKED refuses;
`check` never writes outside the state directory. Not testable without hardware: behaviour on a real firmware with a different `usign`.

## Order of work and testing

1. Profiles (smallest, no new risk).
2. Device rules, **block** first; **bypass** only after the netns tests above pass.
3. Self-update last, because it needs the signing process and the release script change.

Hardware tests need routers; netns and unit tests do not. A release candidate would be tested on the GL-MT3000 (`gllanna`), GL-MG1300 and
GL-E5800 as for 1.2.

## Decisions (updated)

Answered: gllanna is in Indonesia and may be unprotected while it serves; serve mode exists on every router, default off; profiles never fall back across countries.
Open: is there a second exit in Indonesia, or is gllanna alone enough? Is the update notification wanted?

## Original questions (superseded)

1. **Device rules:** only *block*, or *block and bypass*? (Bypass is the first deliberate hole in the kill switch.)
2. **Self-update:** *notify only* (A) or *notify plus signed apply* (B)? B needs a signing key that only you hold.
3. **Update channel default:** `prerelease` (all releases are pre-releases today) or wait for a first stable release?
4. **Profiles:** OK to keep notifications and DNS global (not part of a profile)?

## Later (not 1.3.0)

Latency-based node choice, heartbeat message, more Home Assistant sensors, configuration export in the GUI, mobile mode, LuCI cards for
the 1.2 and 1.3 features, MAC-based device rules, key rotation for updates.

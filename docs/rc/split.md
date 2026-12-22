# Split mode (v1.3): only chosen devices use the exit node

```sh
tsem device add aa:bb:cc:dd:ee:ff     # put a device on the list (also: remove, list [--json])
tsem set split                         # the router and every other device stay direct; the listed ones use the exit node
tsem set direct                        # protection off for everybody else; the listed devices stay BLOCKED (the list is kept; empty list = fully open)
```

In the GL.iNet page: the tile **SPLIT** and the card **Devices** (a switch per device, names from the DHCP leases, add by address). The hardware switch moves between EXIT (ON) and SPLIT (OFF) and always wins, also out of DIRECT and BLOCKED (`docs/rc/operations.md`).

## Own names

`tsem device name aa:bb:cc:dd:ee:ff "Fire Stick"` gives a device a name of your own (1 to 40 characters, none of `" \ $ ` = |`), `tsem device name aa:bb:cc:dd:ee:ff ""` removes it. The name is only a label for the pages; it never reaches a rule. It is stored in `devices.conf` next to `tsem.conf`, so it survives restarts and firmware updates and travels with `tsem backup`/`restore`. In the GL.iNet page tap the pencil in the device tile.

## What it does

| | listed device | every other device, the router itself |
|---|---|---|
| EXIT | tunnel | tunnel |
| **SPLIT** | **tunnel, with the kill switch and the failover** | **direct** |
| DIRECT | **blocked** (never direct; with an empty list: direct) | direct |
| BLOCKED | nothing | nothing |

DIRECT keeps the devices on the list closed: they are held by the same rules as in SPLIT, but without an exit node, so they have no Internet at all. Everybody else and the router go direct. With an empty list DIRECT is the plain "protection off" as before. The list decides at once (`tsem device add|remove` re-applies the guard, no waiting for the next poll). If you want a listed device to be reachable directly, take it off the list.

Which exit node: the same as in the exit mode, rank 1 of the list (primary), the secondary after a failover; the web page shows it in the Devices card. The exit nodes, the failover and the profiles work exactly as in the exit mode (`tsem status` shows the same states). If no exit node is usable the **listed devices** are stopped
(state BLOCKED, `scope=split`) while everything else keeps working.

## The rules (how it is built)

- `TSEM_FWD` gets, per listed MAC, the same rules the exit mode has for everybody: into the tunnel or rejected. A marker rule (`tsem:scope-split`) tells `tsem` that the chain
  covers the list only; a chain of the wrong scope is reported as `inconsistent`.
- A mangle chain `TSEM_MARK` (PREROUTING) marks the packets of the listed MACs with `0x1000000/0xf000000`.
- Policy routing by mark: unmarked packets use tailscale's table 52 without its default route and then the main table (direct); marked packets reach tailscale's `lookup 52`
  first (tunnel when an exit node is selected) and are otherwise limited to connected routes and prohibited, like the exit mode does for every LAN device.
- The DNS of a listed device is redirected to `TSEM_DNS_REDIRECT` (or `TSEM_DNS_ROUTER`), a resolver behind the exit node.
- The egress probe is bound to the tunnel interface (the router itself is direct, a plain request would never touch the exit node). It needs `curl`.
- Every apply closes before it opens; the two layers (netfilter and policy routing) each stop a listed device alone (tested).

## Limits (said openly)

- A device is recognised by its **MAC address**. A phone with a rotating ("private") Wi-Fi address must use a fixed address for this network. A device behind another router
  or switch looks like that router.
- An **empty list protects nobody**; it never means everybody.
- Flow offloading / fast paths can keep forwarding an established connection without looking at the rules. Like for the exit mode, a loaded fast path makes the guard
  `inconsistent` (reported), and a change of the list flushes the connections of the devices concerned (needs `conntrack`, otherwise everything is flushed).
- Serving as an exit node (`tsem serve on`) and the split mode exclude each other like serve and the exit mode do.
- IPv6 is handled by the same rules (`ip6tables`, `ip -6 rule`) but only IPv4 is exercised in the namespace tests so far.
- Home Assistant: the MQTT bridge (`tsem-mqtt`) has a *Mode* select for all four modes (EXIT, SPLIT, DIRECT, BLOCKED). The Home Assistant integration (API) shows SPLIT and BLOCKED in the *operating mode* sensor and counts SPLIT and DIRECT-with-a-list as reached; its mode switch only does EXIT (ON) and DIRECT (OFF) and shows SPLIT and BLOCKED as unknown.

## Where the names come from (1.7.2)

The tile shows, in this order: your own name from TSEM (pencil), the alias from the GL.iNet client list (`/etc/config/gl-client`), the name or tag of a static DHCP host (`/etc/config/dhcp`), the host name from the DHCP lease. The first three are stored in `/etc/config` and survive reboots and firmware updates; the lease file is in RAM and is empty after a reboot until the devices renew.

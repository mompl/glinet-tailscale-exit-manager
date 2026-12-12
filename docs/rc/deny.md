# Devices without Internet (TSEM_DENY_MACS, since 1.7.0)

Some devices must never reach the Internet, whatever the mode: IP cameras, smart-home gadgets that phone home. `tsem deny` keeps a list of such devices (by MAC address, up to 16).

```
tsem deny add aa:bb:cc:dd:ee:ff
tsem deny remove aa:bb:cc:dd:ee:ff
tsem deny list [--json]
```

In the GUI the same list is the card "Devices without Internet" (below the devices of the SPLIT mode): the same tiles with name, address and online state, one switch per device, rename, and a field to add a device by its address.

## What it does

- Every packet of a listed device that the router would **forward** is rejected: to the Internet over the uplink, through the exit node, and into other networks of the router (guest, IoT).
- It applies in **every mode** (DIRECT, EXIT, SPLIT, BLOCKED) and also on connections that already exist: the rules are the first ones of the TSEM chain, in front of every "established" accept and in front of the accept that `tailscaled` adds for traffic to its interface.
- Changing the list re-applies the rules and cuts the tracked connections of the device at once. The guard never opens meanwhile.
- The rules are verified like the kill switch: if the kernel does not hold exactly what the list says, the guard reports `inconsistent` and the next tick repairs it.

## What it does not do

- Traffic **inside the LAN** is not touched: a camera stays reachable for Home Assistant or a recorder in the same network, and it still gets DHCP and DNS from the router (these are not forwarded traffic).
- Traffic that never passes the router (device to device on the same switch or access point) cannot be seen by the router.
- It is not the GL.iNet "Block" switch for clients. That one blocks **all** frames of the device, also local access, and it does not apply on the exit-node path (tailscaled's accept comes first). A firewall rule with destination `wan` does not apply in exit mode either, because the traffic leaves through `tailscale0`.

## Notes

- A MAC on both lists (split and deny) gets no Internet: the deny rules come first.
- The device is matched by MAC address: a device with a randomised MAC address needs its fixed address set.
- Backup and restore (`tsem backup`) carry the list in `tsem.conf`.

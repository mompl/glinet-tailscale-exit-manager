# Serve mode (v1.3): the router as an exit node for your own devices

```sh
tsem serve status [--json]   # serve=on|off, advertised=on|off|unavailable, previous_mode
tsem serve on                # offer this router as an exit node
tsem serve off               # stop offering, bring the previous mode back
```

In the GL.iNet page the card **Offer as exit node** does the same.

## Rules (all enforced and tested)

- **Off by default, on every router.** No install and no update turns it on.
- **Approval is yours.** Offering is not enough: the exit node must be approved for this device in the Tailscale admin console. TSEM cannot and must not do that.
- **Offering and using an exit node exclude each other** (Tailscale restriction). `serve on` from the exit mode switches the router to DIRECT first and remembers
  the mode in `<state dir>/serve`; `serve off` restores it, going through the normal protected start (the guard is closed before the exit node is selected). While serving the
  router itself is unprotected (DIRECT): this is the price of the feature.
- `tsem set exit` is refused while serving ("run tsem serve off first"). BLOCKED stays possible; `serve off` then keeps BLOCKED instead of restoring the old mode.
- `serve on` is refused while the router is BLOCKED or the intent is invalid. A running DIRECT timer is removed (it would otherwise try to switch to the exit mode).
- If Tailscale does not accept the change, everything is rolled back (offer removed, previous mode restored) and the command fails. If the offer cannot be removed, the
  router keeps saying it serves (no false "off").

## Measured on hardware (GL-MT3000, firmware 4.x, tailscale 1.92.5)

Setting `--advertise-exit-node` keeps the advertised subnet routes and adds `0.0.0.0/0` and `::/0`. The GL.iNet firewall already has the zone `tailscale0` with
forwarding to `wan` and masquerading, and the `ts-forward` chain accepts the traffic, so no firewall change is needed. Real traffic through the router still requires
the admin-console approval and is checked by the user.

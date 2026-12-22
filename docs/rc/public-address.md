# Public address: exit path and direct path (since 1.7.1)

The GUI shows **two** cards, because in SPLIT mode the router and the devices on the list leave through different doors:

| Card | What it measures | In EXIT | In SPLIT | In DIRECT / BLOCKED |
|---|---|---|---|---|
| **Public address, exit path** | a request through the tunnel interface (`tailscale0`), the path of the exit-node devices | the exit node's address (all devices) | the exit node's address (devices on the list) | "no exit node in use" |
| **Public address, direct path** | a plain request of the router | the exit node's address (the router follows the exit) | the router's own provider address (the router is direct in SPLIT) | the router's own provider address |

Before 1.7.1 there was only the direct card. In SPLIT it showed the router's own address (for example the local provider abroad) although the listed devices were
correctly leaving through the exit node. Nothing was wrong with the exit path; the card just answered a different question.

## Command line

```
tsem egress [--json] [--refresh]         direct path (as before)
tsem egress --exit [--json] [--refresh]  exit path: asked through TSEM_TS_IFACE, only while an exit node is in use
```

Without an exit node `--exit` asks nothing and answers `{"ok":false,"reason":"no-exit","path":"exit"}` (exit code 1). Both answers carry `"path":"direct"` or
`"path":"exit"` and are cached apart (60 s, 5 s with `--refresh`). Only the direct answer is kept as the baseline of the leak test (`egress_direct`), the exit answer never is.

## API

`ubus call tsem egress` (direct) and `ubus call tsem egress '{"path":"exit"}'` (exit). Any other value of `path` means the direct path. Read-only, same ACL as before.

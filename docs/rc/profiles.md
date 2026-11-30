# Profiles (v1.3)

A **profile** is a saved list of exit nodes with their names and the mode label, for example one profile per country. You switch the list in one step instead of editing it.

```sh
tsem profile save Germany            # saves the CURRENT node list under this name
tsem config set TSEM_NODES="100.64.0.30" TSEM_NODE_NAMES="id-home" TSEM_MODE_LABEL=Indonesia
tsem profile save Indonesia
tsem profile list                    # name, number of nodes, active=yes|no
tsem profile use Germany             # switch
tsem profile show Germany            # nodes in order
tsem profile delete Indonesia
```

In the GL.iNet web page the card **Profile** shows the same list with a selection and a button. The card also saves the current exit nodes under a new name and deletes a profile (the same as `tsem profile save|delete`).

## What a profile can and cannot do

- It contains **only** the node list (rank 1 first, up to 8), the node names and the mode label. Notifications, DNS, subnets and every kill-switch setting stay global:
  a profile can never weaken the protection.
- **Switching never opens the kill switch.** The list is written like `tsem config set` does, the controller verifies the new nodes from scratch and the guard stays
  closed meanwhile (`german` stays `german`, `blocked` stays `blocked`).
- In the exit mode a switch to nodes that **cannot be used right now** is refused (the router would go BLOCKED), nothing is changed. `--force` applies it anyway. In DIRECT
  or BLOCKED nothing uses the list at the moment, so it is only a warning.
- **A fallback stays inside the profile.** If all nodes of a profile are down the router goes BLOCKED; it never continues through another profile, because that would silently
  change the country the traffic comes out in.
- "Active" is not stored: it is the profile whose list equals the live configuration. After a manual change of the node list no profile is active.
- Up to 8 profiles, names of 1 to 20 letters, digits, `-` or `_`. They are kept in `/etc/tsem/profiles.conf` (mode 600), which is part of the firmware-upgrade keep list and of
  `tsem backup` / `tsem restore`.

## API

`profile_list` (read) and `profile_use` (write, only a name, optional `force`). The web page never sends node addresses for a switch, only the name.

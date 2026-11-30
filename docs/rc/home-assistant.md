# Home Assistant

Lean MQTT bridge `tsem-mqtt` (needs `mosquitto-client`). HA never touches firewall or Tailscale; it only publishes commands that run `tsem set|failover --source ha`.

1. `cp /etc/tsem/mqtt.conf.example /etc/tsem/mqtt.conf`, fill broker/user. Put the password alone in the file named by `MQTT_PASSFILE` (`/etc/tsem/mqtt.pass`, mode 600); it is never put on a command line.
2. The init script starts `tsem-mqtt` automatically when `/etc/tsem/mqtt.conf` exists (restart the service after creating it).
3. MQTT discovery creates: the *Mode* select (EXIT / SPLIT / DIRECT / BLOCKED), switches *German internet*, *Auto failover*; button *Failover now*; sensors state, active exit, last error, DNS, last check; binary sensors kill switch, leak risk, primary ok, secondary ok, error.
The **Mode** select offers all four modes (EXIT, SPLIT, DIRECT, BLOCKED; command topic `<base>/cmd/mode`, exact payloads only, retained messages ignored). The older *German Internet* switch stays and only knows two states (ON = EXIT, OFF = DIRECT). Sensors *Hardware Switch*, *Switch Matches Mode* and *Split Devices* show the switch position, whether it matches the mode, and how many devices are on the split list. The hardware switch always wins (ON = EXIT, OFF = SPLIT) and may change the mode behind the select; the select follows within one interval.
Commands are never retained; state topics expire (`expire_after`) so a dead bridge shows as unavailable.

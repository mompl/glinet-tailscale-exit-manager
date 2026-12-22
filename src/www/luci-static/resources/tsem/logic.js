'use strict';

/*
 * TSEM UI logic shared by the LuCI view and the native GL.iNet view (single place that turns the controller's
 * status into statements; no DOM, no RPC). tools/build-native-view.js embeds this file into the native bundle.
 */

var TEXTS = {
	en: {
		title: 'Tailscale Exit Manager', desired: 'Desired mode', reached: 'Actually reached', controller: 'Controller state',
		unreachable: 'The controller cannot be reached (API error). Nothing below is current.',
		'mode.exit': '{mode}', 'mode.direct': 'DIRECT', 'mode.none': 'none (BLOCKED)', 'mode.blocked': 'BLOCKED',
		'r.exit_ok': '{mode} is active via the primary exit node.',
		'r.exit_secondary': '{mode} is active via the SECONDARY exit node (failover).',
		'r.exit_degraded': '{mode} is held, but the current exit node fails its checks. The kill switch keeps traffic from leaking.',
		'r.connecting': 'Not reached yet: the controller is still verifying the exit node. Traffic is blocked until it is proven.',
		'r.blocked_on': 'BLOCKED is active: no Internet at all for every device.',
		'r.blocked': 'NOT reached: BLOCKED (fail-closed). No usable exit node; LAN traffic to the Internet is blocked on purpose.',
		'r.direct_ok': 'DIRECT is active: the protection is OFF, all devices go out directly.',
			'r.direct_hold': 'DIRECT is active: all devices go out directly. The devices on the list stay BLOCKED.',
			loading: 'Loading the status ...', hint_toggle: 'Show or hide the explanation',
		'r.direct_not': 'DIRECT was requested but is NOT confirmed (the rules in place do not match).',
		'r.error': 'The controller reports an error.', 'r.intent': 'The saved mode is missing or invalid: the controller stays BLOCKED (never DIRECT).',
		'r.leak': 'LEAK RISK: the protection is not fully installed. Check the diagnostics.',
		'r.inconsistent': 'The firewall guard is in an inconsistent state.',
		'r.node_mismatch': 'Tailscale reports a different exit node than the controller expects',
		active_exit: 'Active exit node', none: 'none', primary: 'Primary', secondary: 'Secondary', fallback: 'Fallback', add_fallback: 'Add a fallback exit node', remove: 'Remove', fallback_hint: 'Fallbacks are tried in this order after the secondary.', report: 'Statistics', report_show: 'Show the last 7 days', report_backup: 'Backup exit node', report_off: 'Router was off', report_fo: 'Failovers', report_rs: 'Restarts', report_none: 'Not enough data yet', report_hint: 'Counted while the router was running; the history starts when this version is installed. A weekly message needs the event "report" in the message settings.', leak: 'Leak test', leak_run: 'Run leak test', leak_busy: 'Testing ...', leak_pass: 'No leak found', leak_warn: 'Passed, with warnings', leak_fail: 'LEAK or inconsistency found', leak_hint: 'Checks what the router itself can see: its public address (compared with your own), IPv6, DNS and the kill switch. A device behind the router shows its own view on any "what is my IP" page.', profile: 'Profile', profile_use: 'Use profile', profile_active: 'active', profile_none: 'No profile saved yet.', profile_force: 'The nodes of this profile cannot be used right now: the router would go BLOCKED. Switch anyway?', profile_hint: 'A profile is a saved set of exit nodes: primary, secondary and fallbacks in their order, plus the label of the mode (for example "Germany"). Use it to change the country in one step: set up one country, save it under a name, set up another one, save it too, then switch between them here. A profile does not contain the protection settings, the devices of the SPLIT mode or the messages; those stay the same for every profile. Switching never opens the kill switch: if the exit nodes of a profile do not work, the router stays blocked instead of going direct or using another profile.', profile_name: 'Name for the new profile', profile_save: 'Save current exit nodes as profile', profile_delete: 'Delete profile', profile_delete_confirm: 'Delete this profile? The exit nodes in use stay as they are.', profile_name_bad: 'A name has 1 to 20 letters, digits, - or _.', serve: 'Offer as exit node', serve_on: 'Offer this router as exit node', serve_off: 'Stop offering', serve_state_on: 'This router offers itself as an exit node.', serve_state_off: 'Not offered.', serve_confirm: 'Offering leaves the exit mode: this router itself is DIRECT (unprotected) while it offers. Continue?', serve_hint: 'Lets your other Tailscale devices use this router and its Internet connection as an exit node. Off by default. It must also be approved in the Tailscale admin console (TSEM cannot do that). The router cannot offer and use an exit node at the same time; stopping brings the previous mode back.', direct_for: 'DIRECT for', direct_forever: 'until I switch back', d15: '15 minutes', d1h: '1 hour', d4h: '4 hours', d12h: '12 hours', direct_timer: 'DIRECT until {t}, then back to {m} by itself.', direct_timer_cancel: 'Stay in DIRECT', notify: 'Messages (ntfy)', notify_current: 'Now', notify_off: 'off', notify_token_set: 'with access token', notify_kind: 'Server', notify_own: 'My own server', notify_public: 'Public server ntfy.sh', notify_server: 'Server address', notify_topic: 'Topic', notify_token: 'Access token', notify_fb_server: 'Backup server (optional)', notify_fb_token: 'Token of the backup server', notify_keep: 'empty = keep', notify_save: 'Save messages', notify_test: 'Send test message', notify_clear_fb: 'Remove backup server', notify_hint: 'Use your own server when you can. The backup server is tried when the first one cannot be reached (for example in your LAN). Tokens are stored on the router only and never shown again.', notify_public_warn: 'ntfy.sh is public: anyone who knows the topic can read the messages and send fake ones, and the text passes through that server. A long random topic is created for you.', notify_saved: 'Message settings saved.', notify_sent: 'Test message sent.', notify_failed: 'Could not send the test message.',
		'p.egress': 'Internet through this node works (verified)', 'p.egress-fail': 'node answers, but no Internet through it',
		'p.reach': 'reachable (ping only, Internet not tested)', 'p.unreachable': 'not reachable', 'p.rejected': 'rejected (not approved or wrong identity)',
		'p.pending': 'being applied', 'p.unknown': 'no data yet',
		protection: 'Protection', kill_switch: 'Kill switch', on: 'on', off: 'off', ipv6: 'IPv6 protection', dns: 'DNS protection',
		'v6.guarded': 'active (checked)', 'v6.off': 'off (DIRECT)', 'v6.unverified': 'NOT verified',
		'dns.none': 'no DNS redirect configured', 'dns.redirect': 'LAN DNS is redirected', 'dns.off': 'off (DIRECT)', 'dns.unverified': 'NOT verified',
		failover: 'Failover', failover_policy: 'Automatic failover', auto_return: 'Return to primary automatically',
		hw: 'Hardware switch', hw_on: 'ON ({mode})', hw_off: 'OFF (SPLIT)', hw_unknown: 'unknown (no switch state available)',
		hw_event: 'last reported by the firmware', hw_gpio: 'read from the switch (GPIO)', hw_file: 'read from the state file', hw_persisted: 'last known before the reboot, may be outdated', return_wait: 'Return to primary', rw_none: 'nothing to wait for', rw_disabled: 'off: the secondary stays until it fails', rw_not_usable: 'waiting: the primary does not answer right now', rw_counting: 'waiting (hysteresis)', hw_match_yes: 'matches the mode', hw_match_no: 'DIFFERS from the mode', hw_match_unknown: 'cannot be compared',
		last_action: 'Last mode change', by: 'by',
		change_mode: 'Change mode', to_exit: 'Switch to {mode}', to_direct: 'Switch to DIRECT', to_blocked: 'Block all traffic (BLOCKED)',
		confirm_direct: 'DIRECT turns the protection off: all devices go out directly with your normal address. Only the devices on the list stay blocked. Really switch to DIRECT?',
		failover_now: 'Fail over now', save: 'Save', exit_nodes: 'Exit nodes', manual_ip: 'IP', online: 'online', offline: 'offline',
		no_exit_option: 'does not offer exit-node', events: 'Event log', diag: 'Diagnostics', load_diag: 'Load diagnostics', params: 'Parameters (read-only)', allow_subnets: 'Allowed internal subnets', p_interval: 'Check interval (s)', p_fail: 'Failures before failover', p_up: 'Successes before an exit node counts as up', p_return: 'Successes before return to primary', p_dwell: 'Minimum dwell time (s)', p_backoff: 'Backoff (s)', p_timeout: 'Probe timeout (s)', download: 'Download report',
		requested: 'Requested', result_reached: 'Result', refused: 'Refused', saved: 'Saved', error: 'Error',
		still_waiting: 'The controller is still working on it; the status above shows what has really been reached.',
		conn_lost: 'Connection to the router interrupted, trying again', nets_max: 'At most 8 networks can be allowed.',
		'st.DISABLED': 'DIRECT (no protection active)', 'st.PRIMARY_ACTIVE': 'primary exit node active', 'st.SECONDARY_ACTIVE': 'backup exit node active',
		'st.DEGRADED': 'exit node unstable', 'st.CONNECTING_PRIMARY': 'connecting to the primary node', 'st.CONNECTING_SECONDARY': 'connecting to the backup node',
		'st.BLOCKED': 'blocked (BLOCKED)', 'st.ERROR': 'error',
		yes: 'yes', no: 'no',
		hw_at_boot: 'Hardware switch at boot', hw_boot_last: 'Keep the last mode (only a moved switch counts)', hw_boot_switch: 'Switch position always wins', hw_hint: 'The switch has two positions: ON = EXIT (all devices use the exit node), OFF = SPLIT (only the devices on the list). The switch always wins: moving it sets EXIT or SPLIT at once, also out of DIRECT or BLOCKED, and after a reboot its position decides.', hw_boot_hint: 'After every reboot the firmware reports the switch position again. "Keep the last mode": a reboot never drops the protection by itself; a switch that was moved while the router was off is applied. "Switch position always wins": the position decides after every reboot, even if it contradicts the mode you set here (then a reboot can end in SPLIT).',
		egress_title: 'Public address, direct path', egress_title_exit: 'Public address, exit path', egress_noexit: 'No exit node is in use right now (DIRECT, BLOCKED or still connecting), so there is no exit path to measure.', egress_btn: 'Check now', egress_busy: 'Asking myip.wtf ...', egress_hint: 'The address the Internet sees when the router itself goes out directly, asked from myip.wtf. In DIRECT and SPLIT this is also the address of every device that is not on the exit path. Only after a mode change and when you press the button.', egress_hint_exit: 'The address the Internet sees through the exit node, measured over the tunnel interface. This is what all devices show in EXIT and what the devices on the list show in SPLIT. Only after a mode change and when you press the button.', egress_fail: 'No answer (BLOCKED, no Internet path, or the service is unreachable).', egress_ip: 'Address', egress_loc: 'Location', egress_isp: 'Provider', egress_host: 'Host name', egress_tor: 'Tor exit node', egress_when: 'Checked', egress_stale: 'The mode or exit node has changed since this check: press "Check now" again.',
		reached_hint: 'Desired = what you chose. Reached = what the router has proven it is doing right now. They can differ for a moment.',
		test_failover: 'Test: switch to the backup node', test_failover_hint: 'Moves traffic to the backup exit node right now, to test what happens when the primary fails. With automatic return on, it goes back to the primary once that is healthy again. Only available while the exit-node mode is on.',
		nets_legend: 'Tap a network: green = stays reachable even when no exit node works, red = blocked. Then press Save.', nets_on: 'reachable', nets_off: 'blocked',
		nets_none: 'No networks are advertised by your tailnet right now.', nets_locked: 'Too large to release safely (only /16 or smaller)', nets_gone: '(no longer advertised)',
		'mode.split': 'SPLIT', 'tile.split': 'Only the devices on the list use the exit node. All others go direct.', 'r.split_ok': 'SPLIT is active: the chosen devices use the exit node, everything else is direct.', 'r.split_secondary': 'SPLIT is active via the SECONDARY exit node (failover). Everything else is direct.', 'r.split_degraded': 'SPLIT is held, but the current exit node fails its checks. The chosen devices are protected by the kill switch.', 'r.split_blocked': 'SPLIT: no usable exit node. The chosen devices are stopped on purpose, everything else is direct.', devices: 'Devices (Split mode)', devices_hint: 'SPLIT sends only the devices ticked here through the exit node, with the kill switch: if the exit node is down these devices have no Internet instead of going direct. All other devices and the router itself go out directly with your normal address. In DIRECT the devices on the list are blocked, they never go direct. The exit node used is the one shown under "Active exit node" (the primary, or the secondary after a failover), the same list as in EXIT mode. A device is recognised by its Wi-Fi address (MAC): on a phone, switch off the private/rotating address for this network. A device behind another router or switch looks like that router.', devices_none: 'No devices seen yet.', devices_offline: 'offline', devices_online: 'online', devices_mac: 'Add a device by its address (aa:bb:cc:dd:ee:ff)', devices_add: 'Add', devices_refresh: 'Refresh list', devices_noname: 'no name', devices_noname_hint: 'A name is shown only when the device told the router one when it got its address (DHCP). Many phones with a private Wi-Fi address, Fire TV sticks and some notebooks send none. The address (MAC) always identifies the device. Tap the pencil to give a device your own name: it is kept after a restart and after a firmware update.', devices_bad: 'That is not a valid device address.', devices_note: 'The list takes effect in SPLIT (these devices use the exit node) and in DIRECT (these devices stay blocked).', devices_rename: 'Rename', devices_back: 'Back', devices_name_bad: 'A name has 1 to 40 characters, without " \\ $ ` = |', devices_max: 'At most 16 devices.', deny: 'Devices without Internet', deny_lead: 'These devices get no Internet at all: not through your connection, not through the exit node, in every mode. The local network stays open, so a camera still reaches Home Assistant or a recorder.', deny_hint: 'A device on this list can talk to the other devices in your network, but everything it sends to the Internet is stopped by the router, also through the exit node and also on connections that are already open. This works in every mode, including DIRECT and BLOCKED, and it does not change when the exit node fails. Use it for IP cameras, smart-home gadgets and anything that should never call home. The list holds at most 16 devices and is separate from the list of the SPLIT mode. A device is recognised by its Wi-Fi address (MAC): on a phone, switch off the private/rotating address for this network. A device behind another router or switch looks like that router. Tap the pencil to give a device your own name.', settings: 'Settings', path_title: 'Traffic path', path_clients: 'Your devices', path_router: 'Router', path_internet: 'Internet', path_direct: 'direct', timeline: 'Recent events', timeline_none: 'Nothing to report yet.', label_mode: 'Name of the exit-node mode', subnets_edit: 'Networks reachable while BLOCKED', subnets_hint: 'Space separated, e.g. the LANs behind your exit nodes (each /16 or smaller, at most 8). Only these stay reachable when no exit node works. Leave empty for none.', 'tile.current': 'active', 'tile.pending': 'waiting', 'tile.going': 'being set', 'tile.leaving': 'ending', 'change.to': 'Switching to {m} ...', 'change.slow': 'Taking longer than expected', 'tile.exit': 'All devices use the exit node. If it fails, the Internet stops.', 'tile.direct': 'Protection off. Everyone goes direct, only the devices on the list stay blocked.', 'tile.blocked': 'No Internet at all for every device.', 'tile.lbl_direct': 'PROTECTION OFF', 'tile.lbl_blocked': 'ALL BLOCKED', 'tile.lbl_exit': 'ALL VIA EXIT', 'tile.lbl_split': 'SPLIT ACTIVE', last_check: 'Last check', error_label: 'Last error', boot_failed: 'Protection missing at boot'
	},
	de: {
		title: 'Tailscale Exit Manager', desired: 'Gewünschter Modus', reached: 'Tatsächlich erreicht', controller: 'Controller-Zustand',
		unreachable: 'Der Controller ist nicht erreichbar (API-Fehler). Nichts unten ist aktuell.',
		'mode.exit': '{mode}', 'mode.direct': 'DIRECT', 'mode.none': 'keiner (BLOCKED)', 'mode.blocked': 'BLOCKED',
		'r.exit_ok': '{mode} ist aktiv über den primären Exit-Node.',
		'r.exit_secondary': '{mode} ist aktiv über den SEKUNDÄREN Exit-Node (Failover).',
		'r.exit_degraded': '{mode} wird gehalten, aber der aktuelle Exit-Node besteht seine Prüfungen nicht. Der Kill-Switch verhindert Leaks.',
		'r.connecting': 'Noch nicht erreicht: der Controller prüft den Exit-Node. Bis zum Nachweis ist der Verkehr gesperrt.',
		'r.blocked_on': 'BLOCKED ist aktiv: gar kein Internet für alle Geräte.',
		'r.blocked': 'NICHT erreicht: BLOCKED (fail-closed). Kein nutzbarer Exit-Node; Internetverkehr der LAN-Clients ist absichtlich gesperrt.',
		'r.direct_ok': 'DIRECT ist aktiv: Schutz AUS, alle Geräte gehen direkt hinaus.',
			'r.direct_hold': 'DIRECT ist aktiv: alle Geräte gehen direkt hinaus. Die Geräte der Liste bleiben GESPERRT.',
			loading: 'Lade den Status ...', hint_toggle: 'Erklärung ein- oder ausblenden',
		'r.direct_not': 'DIRECT wurde angefordert, ist aber NICHT bestätigt (die gesetzten Regeln passen nicht).',
		'r.error': 'Der Controller meldet einen Fehler.', 'r.intent': 'Der gespeicherte Modus fehlt oder ist ungültig: der Controller bleibt BLOCKED (nie DIRECT).',
		'r.leak': 'LEAK-RISIKO: der Schutz ist nicht vollständig installiert. Diagnose prüfen.',
		'r.inconsistent': 'Der Firewall-Guard ist in einem inkonsistenten Zustand.',
		'r.node_mismatch': 'Tailscale meldet einen anderen Exit-Node als der Controller erwartet',
		active_exit: 'Aktiver Exit-Node', none: 'keiner', primary: 'Primär', secondary: 'Sekundär', fallback: 'Ausweich-Node', add_fallback: 'Ausweich-Exit-Node hinzufügen', remove: 'Entfernen', fallback_hint: 'Ausweich-Nodes werden nach dem Sekundären in dieser Reihenfolge versucht.', report: 'Statistik', report_show: 'Letzte 7 Tage anzeigen', report_backup: 'Ersatz-Exit-Node', report_off: 'Router war aus', report_fo: 'Umschaltungen auf den Ersatz', report_rs: 'Neustarts', report_none: 'Noch nicht genug Daten', report_hint: 'Gezählt wird, solange der Router lief; der Verlauf beginnt mit der Installation dieser Version. Eine Wochen-Meldung braucht das Ereignis "report" in den Meldungs-Einstellungen.', leak: 'Leak-Test', leak_run: 'Leak-Test starten', leak_busy: 'Teste ...', leak_pass: 'Kein Leck gefunden', leak_warn: 'Bestanden, mit Hinweisen', leak_fail: 'LECK oder Unstimmigkeit gefunden', leak_hint: 'Prüft, was der Router selbst sehen kann: seine öffentliche Adresse (verglichen mit deiner eigenen), IPv6, DNS und den Kill-Switch. Ein Gerät hinter dem Router zeigt seine eigene Sicht auf jeder „Was ist meine IP"-Seite.', profile: 'Profil', profile_use: 'Profil verwenden', profile_active: 'aktiv', profile_none: 'Noch kein Profil gespeichert.', profile_force: 'Die Knoten dieses Profils sind gerade nicht nutzbar: der Router würde BLOCKED. Trotzdem umschalten?', profile_hint: 'Ein Profil ist ein gespeicherter Satz Exit-Nodes: primär, sekundär und Ausweich-Nodes in ihrer Reihenfolge, dazu die Bezeichnung des Modus (zum Beispiel „Deutschland“). Damit wechselst du das Land in einem Schritt: ein Land einrichten, unter einem Namen speichern, ein anderes einrichten, ebenfalls speichern, dann hier umschalten. Ein Profil enthält nicht die Schutz-Einstellungen, die Geräte des SPLIT-Modus oder die Meldungen; die bleiben für alle Profile gleich. Das Umschalten öffnet nie den Kill-Switch: Funktionieren die Exit-Nodes eines Profils nicht, bleibt der Router gesperrt, statt direkt zu gehen oder ein anderes Profil zu nehmen.', profile_name: 'Name für das neue Profil', profile_save: 'Aktuelle Exit-Nodes als Profil speichern', profile_delete: 'Profil löschen', profile_delete_confirm: 'Dieses Profil löschen? Die verwendeten Exit-Nodes bleiben unverändert.', profile_name_bad: 'Ein Name hat 1 bis 20 Buchstaben, Ziffern, - oder _.', serve: 'Als Exit-Node anbieten', serve_on: 'Diesen Router als Exit-Node anbieten', serve_off: 'Anbieten beenden', serve_state_on: 'Dieser Router bietet sich als Exit-Node an.', serve_state_off: 'Nicht angeboten.', serve_confirm: 'Das Anbieten verlässt den Exit-Modus: der Router selbst ist solange DIREKT (ungeschützt). Fortfahren?', serve_hint: 'Erlaubt deinen anderen Tailscale-Geräten, diesen Router und seinen Internetzugang als Exit-Node zu nutzen. Standardmäßig aus. Zusätzlich muss es in der Tailscale-Verwaltung freigegeben werden (das kann TSEM nicht). Der Router kann nicht gleichzeitig anbieten und einen Exit-Node nutzen; beim Beenden kommt der vorherige Modus zurück.', direct_for: 'DIRECT für', direct_forever: 'bis ich zurückschalte', d15: '15 Minuten', d1h: '1 Stunde', d4h: '4 Stunden', d12h: '12 Stunden', direct_timer: 'DIRECT bis {t}, danach automatisch zurück auf {m}.', direct_timer_cancel: 'In DIRECT bleiben', notify: 'Meldungen (ntfy)', notify_current: 'Aktuell', notify_off: 'aus', notify_token_set: 'mit Zugangstoken', notify_kind: 'Server', notify_own: 'Mein eigener Server', notify_public: 'Öffentlicher Server ntfy.sh', notify_server: 'Serveradresse', notify_topic: 'Topic', notify_token: 'Zugangstoken', notify_fb_server: 'Ersatzserver (optional)', notify_fb_token: 'Token des Ersatzservers', notify_keep: 'leer = behalten', notify_save: 'Meldungen speichern', notify_test: 'Testmeldung senden', notify_clear_fb: 'Ersatzserver entfernen', notify_hint: 'Nimm möglichst deinen eigenen Server. Der Ersatzserver wird versucht, wenn der erste nicht erreichbar ist (zum Beispiel im LAN). Tokens liegen nur auf dem Router und werden nie wieder angezeigt.', notify_public_warn: 'ntfy.sh ist öffentlich: Wer das Topic kennt, kann die Meldungen lesen und falsche senden, und der Text läuft über diesen Server. Ein langes Zufalls-Topic wird für dich erzeugt.', notify_saved: 'Meldungs-Einstellungen gespeichert.', notify_sent: 'Testmeldung gesendet.', notify_failed: 'Die Testmeldung konnte nicht gesendet werden.',
		'p.egress': 'Internet über diesen Node funktioniert (nachgewiesen)', 'p.egress-fail': 'Node antwortet, aber kein Internet darüber',
		'p.reach': 'erreichbar (nur Ping, Internet nicht getestet)', 'p.unreachable': 'nicht erreichbar', 'p.rejected': 'abgelehnt (nicht freigegeben oder falsche Identität)',
		'p.pending': 'wird gerade gesetzt', 'p.unknown': 'noch keine Daten',
		protection: 'Schutz', kill_switch: 'Kill-Switch', on: 'an', off: 'aus', ipv6: 'IPv6-Schutz', dns: 'DNS-Schutz',
		'v6.guarded': 'aktiv (geprüft)', 'v6.off': 'aus (DIRECT)', 'v6.unverified': 'NICHT verifiziert',
		'dns.none': 'keine DNS-Umleitung konfiguriert', 'dns.redirect': 'LAN-DNS wird umgeleitet', 'dns.off': 'aus (DIRECT)', 'dns.unverified': 'NICHT verifiziert',
		failover: 'Failover', failover_policy: 'Automatischer Failover', auto_return: 'Automatisch zum Primary zurückkehren',
		hw: 'Hardware-Schalter', hw_on: 'AN ({mode})', hw_off: 'AUS (SPLIT)', hw_unknown: 'unbekannt (kein Schalterstatus verfügbar)',
		hw_event: 'zuletzt von der Firmware gemeldet', hw_gpio: 'direkt am Schalter gelesen (GPIO)', hw_file: 'aus der Statusdatei gelesen', hw_persisted: 'zuletzt vor dem Neustart bekannt, evtl. veraltet', return_wait: 'Rückkehr zum Primary', rw_none: 'nichts abzuwarten', rw_disabled: 'aus: der Secondary bleibt, bis er ausfällt', rw_not_usable: 'wartet: der Primary antwortet gerade nicht', rw_counting: 'wartet (Hysterese)', hw_match_yes: 'passt zum Modus', hw_match_no: 'WEICHT vom Modus ab', hw_match_unknown: 'nicht vergleichbar',
		last_action: 'Letzte Moduländerung', by: 'durch',
		change_mode: 'Modus ändern', to_exit: 'Auf {mode} schalten', to_direct: 'Auf DIRECT schalten', to_blocked: 'Gesamten Verkehr sperren (BLOCKED)',
		confirm_direct: 'DIRECT schaltet den Schutz aus: alle Geräte gehen direkt mit deiner normalen Adresse hinaus. Nur die Geräte der Liste bleiben gesperrt. Wirklich auf DIRECT schalten?',
		failover_now: 'Jetzt Failover', save: 'Speichern', exit_nodes: 'Exit-Nodes', manual_ip: 'IP', online: 'online', offline: 'offline',
		no_exit_option: 'bietet keinen Exit-Node an', events: 'Ereignisprotokoll', diag: 'Diagnose', load_diag: 'Diagnose laden', params: 'Parameter (nur lesend)', allow_subnets: 'Erlaubte interne Subnetze', p_interval: 'Prüfintervall (s)', p_fail: 'Fehlversuche vor Failover', p_up: 'Erfolge bis ein Exit-Node als aktiv gilt', p_return: 'Erfolge bis zur Rückkehr zum Primary', p_dwell: 'Mindestverweildauer (s)', p_backoff: 'Backoff (s)', p_timeout: 'Probe-Timeout (s)', download: 'Bericht herunterladen',
		requested: 'Angefordert', result_reached: 'Ergebnis', refused: 'Abgelehnt', saved: 'Gespeichert', error: 'Fehler',
		still_waiting: 'Der Controller arbeitet noch daran; der Status oben zeigt, was wirklich erreicht ist.',
		conn_lost: 'Verbindung zum Router unterbrochen, versuche es erneut', nets_max: 'Es können höchstens 8 Netze freigegeben werden.',
		'st.DISABLED': 'DIRECT (kein Schutz aktiv)', 'st.PRIMARY_ACTIVE': 'Primär-Exit-Node aktiv', 'st.SECONDARY_ACTIVE': 'Backup-Exit-Node aktiv',
		'st.DEGRADED': 'Exit-Node instabil', 'st.CONNECTING_PRIMARY': 'verbinde mit dem Primär-Node', 'st.CONNECTING_SECONDARY': 'verbinde mit dem Backup-Node',
		'st.BLOCKED': 'gesperrt (BLOCKED)', 'st.ERROR': 'Fehler',
		yes: 'ja', no: 'nein',
		hw_at_boot: 'Hardware-Schalter beim Neustart', hw_boot_last: 'Letzten Modus behalten (nur ein bewegter Schalter zählt)', hw_boot_switch: 'Schalterstellung gewinnt immer', hw_hint: 'Der Schalter hat zwei Stellungen: AN = EXIT (alle Geräte nutzen den Exit-Node), AUS = SPLIT (nur die Geräte der Liste). Der Schalter gewinnt immer: bewegst du ihn, gilt sofort EXIT oder SPLIT, auch aus DIRECT oder BLOCKED, und nach einem Neustart entscheidet seine Stellung.', hw_boot_hint: 'Die Firmware meldet nach jedem Neustart die Schalterstellung erneut. "Letzten Modus behalten": ein Neustart hebt den Schutz nie von selbst auf; ein Schalter, der bei ausgeschaltetem Router bewegt wurde, wird umgesetzt. "Schalterstellung gewinnt immer": die Stellung entscheidet nach jedem Neustart, auch wenn sie dem hier gewählten Modus widerspricht (dann kann ein Neustart in SPLIT enden).',
		egress_title: 'Öffentliche Adresse, direkter Weg', egress_title_exit: 'Öffentliche Adresse, Exit-Weg', egress_noexit: 'Zurzeit ist kein Exit-Node im Einsatz (DIRECT, BLOCKED oder noch beim Verbinden), deshalb gibt es keinen Exit-Weg zu messen.', egress_btn: 'Jetzt prüfen', egress_busy: 'Frage myip.wtf ...', egress_hint: 'Die Adresse, die das Internet sieht, wenn der Router selbst direkt ins Netz geht (gefragt bei myip.wtf). In DIRECT und SPLIT ist das auch die Adresse aller Geräte, die nicht auf dem Exit-Weg sind. Nur nach einem Moduswechsel und wenn du den Knopf drückst.', egress_hint_exit: 'Die Adresse, die das Internet über den Exit-Node sieht, gemessen über die Tunnel-Schnittstelle. So erscheinen alle Geräte in EXIT und die Geräte auf der Liste in SPLIT. Nur nach einem Moduswechsel und wenn du den Knopf drückst.', egress_fail: 'Keine Antwort (BLOCKED, kein Internetweg oder der Dienst ist nicht erreichbar).', egress_ip: 'Adresse', egress_loc: 'Standort', egress_isp: 'Anbieter', egress_host: 'Hostname', egress_tor: 'Tor-Exit-Node', egress_when: 'Geprüft', egress_stale: 'Der Modus oder Exit-Node hat sich seit dieser Prüfung geändert: bitte "Jetzt prüfen" erneut drücken.',
		reached_hint: 'Gewünscht = was du eingestellt hast. Erreicht = was der Router gerade nachweislich tut. Beides kann kurz auseinanderliegen.',
		test_failover: 'Test: auf den Backup-Node wechseln', test_failover_hint: 'Schaltet den Verkehr sofort auf den Backup-Exit-Node, um den Ausfall des Primär-Nodes zu testen. Mit automatischer Rückkehr geht es zurück, sobald der Primär-Node wieder gesund ist. Nur verfügbar, solange der Exit-Node-Modus an ist.',
		nets_legend: 'Netz antippen: grün = bleibt erreichbar, auch wenn kein Exit-Node funktioniert, rot = gesperrt. Danach Speichern drücken.', nets_on: 'erreichbar', nets_off: 'gesperrt',
		nets_none: 'Dein Tailnet bewirbt gerade keine Netze.', nets_locked: 'Zu groß für eine sichere Freigabe (nur /16 oder kleiner)', nets_gone: '(wird nicht mehr beworben)',
		'mode.split': 'SPLIT', 'tile.split': 'Nur Geräte der Liste nutzen den Exit-Node. Alle anderen gehen direkt.', 'r.split_ok': 'SPLIT ist aktiv: die ausgewählten Geräte nutzen den Exit-Node, alles andere geht direkt.', 'r.split_secondary': 'SPLIT ist aktiv über den SEKUNDÄREN Exit-Node (Failover). Alles andere geht direkt.', 'r.split_degraded': 'SPLIT wird gehalten, aber der aktuelle Exit-Node besteht seine Prüfungen nicht. Die ausgewählten Geräte sind durch den Kill-Switch geschützt.', 'r.split_blocked': 'SPLIT: kein nutzbarer Exit-Node. Die ausgewählten Geräte sind absichtlich gesperrt, alles andere geht direkt.', devices: 'Geräte (Split-Modus)', devices_hint: 'SPLIT schickt nur die hier angehakten Geräte durch den Exit-Node, mit Kill-Switch: ist der Exit-Node ausgefallen, haben diese Geräte kein Internet, statt direkt zu gehen. Alle anderen Geräte und der Router selbst gehen direkt mit deiner normalen Adresse raus. In DIRECT sind die Geräte der Liste gesperrt, sie gehen nie direkt. Verwendet wird der Exit-Node, der oben unter „Aktiver Exit-Node“ steht (der primäre, nach einem Failover der sekundäre), also dieselbe Liste wie im EXIT-Modus. Ein Gerät wird an seiner WLAN-Adresse (MAC) erkannt: beim Handy für dieses Netz die private/wechselnde Adresse ausschalten. Ein Gerät hinter einem anderen Router oder Switch sieht aus wie dieser Router.', devices_none: 'Noch keine Geräte gesehen.', devices_offline: 'offline', devices_online: 'online', devices_mac: 'Gerät per Adresse hinzufügen (aa:bb:cc:dd:ee:ff)', devices_add: 'Hinzufügen', devices_refresh: 'Liste aktualisieren', devices_noname: 'ohne Namen', devices_noname_hint: 'Ein Name erscheint nur, wenn das Gerät ihn dem Router beim Anfordern seiner Adresse (DHCP) mitgeteilt hat. Viele Handys mit privater WLAN-Adresse, Fire-TV-Sticks und manche Notebooks senden keinen. Die Adresse (MAC) erkennt das Gerät immer. Mit dem Stift gibst du einem Gerät einen eigenen Namen: er bleibt nach einem Neustart und nach einem Firmware-Update erhalten.', devices_bad: 'Das ist keine gültige Geräteadresse.', devices_note: 'Die Liste wirkt in SPLIT (diese Geräte nutzen den Exit-Node) und in DIRECT (diese Geräte bleiben gesperrt).', devices_rename: 'Umbenennen', devices_back: 'Zurück', devices_name_bad: 'Ein Name hat 1 bis 40 Zeichen, ohne " \\ $ ` = |', devices_max: 'Höchstens 16 Geräte.', deny: 'Geräte ohne Internet', deny_lead: 'Diese Geräte bekommen gar kein Internet: weder über deinen Anschluss noch über den Exit-Node, in jedem Modus. Das lokale Netz bleibt offen, eine Kamera erreicht also weiter Home Assistant oder einen Recorder.', deny_hint: 'Ein Gerät auf dieser Liste kann mit den anderen Geräten in deinem Netz sprechen, aber alles, was es ins Internet sendet, hält der Router an, auch über den Exit-Node und auch bei Verbindungen, die schon offen sind. Das gilt in jedem Modus, auch in DIRECT und BLOCKED, und ändert sich nicht, wenn der Exit-Node ausfällt. Gedacht für IP-Kameras, Smarthome-Geräte und alles, was nie nach Hause telefonieren soll. Die Liste fasst höchstens 16 Geräte und ist getrennt von der Liste des SPLIT-Modus. Ein Gerät wird an seiner WLAN-Adresse (MAC) erkannt: beim Handy für dieses Netz die private/wechselnde Adresse ausschalten. Ein Gerät hinter einem anderen Router oder Switch sieht aus wie dieser Router. Mit dem Stift gibst du einem Gerät einen eigenen Namen.', settings: 'Einstellungen', path_title: 'Verkehrsweg', path_clients: 'Deine Geräte', path_router: 'Router', path_internet: 'Internet', path_direct: 'direkt', timeline: 'Letzte Ereignisse', timeline_none: 'Noch nichts zu melden.', label_mode: 'Name des Exit-Node-Modus', subnets_edit: 'Netze erreichbar bei BLOCKED', subnets_hint: 'Durch Leerzeichen getrennt, z. B. die LANs hinter deinen Exit-Nodes (je /16 oder kleiner, höchstens 8). Nur diese bleiben erreichbar, wenn kein Exit-Node funktioniert. Leer = keine.', 'tile.current': 'aktiv', 'tile.pending': 'wartet', 'tile.going': 'wird gesetzt', 'tile.leaving': 'wird beendet', 'change.to': 'Wechsle zu {m} ...', 'change.slow': 'Dauert länger als erwartet', 'tile.exit': 'Alle Geräte nutzen den Exit-Node. Fällt er aus, stoppt das Internet.', 'tile.direct': 'Schutz aus. Alle gehen direkt, nur Geräte der Liste bleiben gesperrt.', 'tile.blocked': 'Gar kein Internet für alle Geräte.', 'tile.lbl_direct': 'SCHUTZ AUS', 'tile.lbl_blocked': 'ALLES GESPERRT', 'tile.lbl_exit': 'ALLES ÜBER EXIT', 'tile.lbl_split': 'SPLIT AKTIV', last_check: 'Letzte Prüfung', error_label: 'Letzter Fehler', boot_failed: 'Schutz beim Booten nicht installiert'
	}
};

function lang() {
	var l = (typeof document !== 'undefined' && document.documentElement && document.documentElement.lang) ||
		(typeof navigator !== 'undefined' && navigator.language) || 'en';
	return /^de/i.test(l) ? 'de' : 'en';
}

var MODE_LABEL = 'EXIT';
function T(key, l) { var d = TEXTS[l || lang()]; var s = (d && d[key] != null) ? d[key] : (TEXTS.en[key] != null ? TEXTS.en[key] : key); return String(s).replace(/{mode}/g, MODE_LABEL); }

/*
 * describe(status): the single place that turns the controller's status into statements.
 * tone: ok | warn | bad | info.  Returns { headline, tone, alerts[] }.
 */
var Logic = {
	describe: function(st, l) {
		if (st && typeof st.mode_label === 'string' && /^[A-Za-z0-9 _-]{1,20}$/.test(st.mode_label)) MODE_LABEL = st.mode_label;
		var out = { headline: '', tone: 'bad', alerts: [], reachedOk: false };
		if (!st || typeof st !== 'object' || !st.state) {
			out.headline = T('unreachable', l);
			return out;
		}
		if (st.leak_risk === true) out.alerts.push(T('r.leak', l));
		if (st.guard === 'inconsistent') out.alerts.push(T('r.inconsistent', l));
		if (st.intent && st.intent !== 'ok') out.alerts.push(T('r.intent', l));
		if (st.error) out.alerts.push(T('r.error', l) + ' ' + st.error);
		var s = st.state;
		if (st.mode === 'direct') {
			if (st.scope === 'split') {
				if (st.guard === 'blocked' && s === 'DISABLED') { out.headline = T('r.direct_hold', l); out.tone = 'warn'; out.reachedOk = true; }
				else { out.headline = T('r.direct_not', l); out.tone = 'bad'; }
			}
			else if (st.guard === 'open' && s === 'DISABLED') { out.headline = T('r.direct_ok', l); out.tone = 'warn'; out.reachedOk = true; }
			else { out.headline = T('r.direct_not', l); out.tone = 'bad'; }
		}
		else if (st.mode === 'blocked' && st.guard === 'blocked') { out.headline = T('r.blocked_on', l); out.tone = 'warn'; out.reachedOk = true; }
		else if (s === 'PRIMARY_ACTIVE') { out.headline = T(st.mode === 'split' ? 'r.split_ok' : 'r.exit_ok', l); out.tone = 'ok'; out.reachedOk = true; }
		else if (s === 'SECONDARY_ACTIVE') { out.headline = T(st.mode === 'split' ? 'r.split_secondary' : 'r.exit_secondary', l); out.tone = 'warn'; out.reachedOk = true; }
		else if (s === 'DEGRADED') { out.headline = T(st.mode === 'split' ? 'r.split_degraded' : 'r.exit_degraded', l); out.tone = 'warn'; }
		else if (s === 'CONNECTING_PRIMARY' || s === 'CONNECTING_SECONDARY') { out.headline = T('r.connecting', l); out.tone = 'info'; }
		else if (s === 'ERROR') { out.headline = T('r.error', l); out.tone = 'bad'; }
		else { out.headline = T(st.mode === 'split' ? 'r.split_blocked' : 'r.blocked', l); out.tone = 'warn'; }
		if (out.alerts.length && out.tone !== 'bad') out.tone = (st.leak_risk === true || st.guard === 'inconsistent') ? 'bad' : out.tone;
		var active = (s === 'PRIMARY_ACTIVE' || s === 'SECONDARY_ACTIVE' || s === 'DEGRADED');
		// "unavailable"/"unknown" = the controller could not read tailscale for a moment (e.g. while it reconnects): not a mismatch
		if (active && st.exit_node && st.exit_node !== 'unavailable' && st.exit_node !== 'unknown' && st.active_exit && st.exit_node !== st.active_exit)
			out.alerts.push(T('r.node_mismatch', l) + ': ' + st.exit_node + ' / ' + st.active_exit);
		return out;
	},

	probeText: function(kind, l) { return T('p.' + (kind || 'unknown'), l); },

	hwText: function(st, l) {
		var h = st.hw_state === 'on' ? T('hw_on', l) : st.hw_state === 'off' ? T('hw_off', l) : T('hw_unknown', l);
		var m = st.hw_match === 'yes' ? T('hw_match_yes', l) : st.hw_match === 'no' ? T('hw_match_no', l) : T('hw_match_unknown', l);
		var when = st.hw_event_ts ? ' ' + new Date(st.hw_event_ts * 1000).toISOString().replace('T', ' ').slice(0, 19) + ' UTC' : '';
		var src = st.hw_source === 'event' ? ' [' + T('hw_event', l) + when + ']'
			: st.hw_source === 'persisted' ? ' [' + T('hw_persisted', l) + when + ']'
			: st.hw_source === 'gpio' ? ' [' + T('hw_gpio', l) + ']'
			: st.hw_source === 'file' ? ' [' + T('hw_file', l) + ']' : '';
		return h + src + ' - ' + m;
	},

	/* F06: why a healthy primary is not selected again yet */
	returnWaitText: function(st, l) {
		var w = st.return_wait || 'none';
		if (w === 'none') return T('rw_none', l);
		if (w === 'disabled') return T('rw_disabled', l);
		if (w === 'primary_not_usable') return T('rw_not_usable', l);
		return T('rw_counting', l) + ': ' + w.replace(/,/g, ', ');
	},

	lastAction: function(st, l) {
		if (!st.seq || !st.last_change) return '-';
		var d = new Date(st.last_change * 1000);
		return (st.mode || '?').toUpperCase() + ' ' + T('by', l) + ' ' + (st.source || '?') + ', ' + d.toISOString().replace('T', ' ').slice(0, 19) + ' UTC (#' + st.seq + ')';
	},

	/* result line of a change: requested vs. what the status AFTER the change says */
	resultText: function(reply, l) {
		if (!reply) return T('error', l);
		var s = reply.status ? Logic.describe(reply.status, l) : null;
		if (reply.code === 'refused') return T('refused', l) + ': ' + reply.error;
		if (reply.ok === false) return T('error', l) + ': ' + (reply.error || reply.message || '?');
		var t = T('requested', l) + ': ' + (reply.requested || '?');
		if (s) t += ' - ' + T('result_reached', l) + ': ' + (s.reachedOk ? s.headline : s.headline + ' ' + T('still_waiting', l));
		return t;
	},

	/* read-only parameter rows [label, value] from config.params */
	paramRows: function(cfg, l) {
		var p = (cfg && cfg.params) || null;
		if (!p) return [];
		return [
			[ T('p_interval', l), p.interval + ' / ' + p.interval_recovery ],
			[ T('p_fail', l), String(p.fail_n) ], [ T('p_up', l), String(p.up_n) ], [ T('p_return', l), String(p.return_n) ],
			[ T('p_dwell', l), String(p.dwell) ], [ T('p_backoff', l), p.backoff_min + ' - ' + p.backoff_max ], [ T('p_timeout', l), String(p.probe_timeout) ],
			[ T('allow_subnets', l), p.allow_subnets4 || T('none', l) ]
		];
	},

	/* node option list for the pickers: only online exit-capable peers, plus the configured IPs themselves */
	nodeOptions: function(nodes, cfg) {
		var out = [], seen = {};
		(nodes || []).forEach(function(n) { if (n.exit_option && n.online) { out.push({ ip: n.ip, name: n.name }); seen[n.ip] = 1; } });
		[ [ cfg.primary, cfg.primary_name ], [ cfg.secondary, cfg.secondary_name ] ].forEach(function(c) {
			if (c[0] && !seen[c[0]]) { out.push({ ip: c[0], name: c[1] || c[0] }); seen[c[0]] = 1; }
		});
		return out;
	}
};

return { TEXTS: TEXTS, lang: lang, T: T, Logic: Logic };

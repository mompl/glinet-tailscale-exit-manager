# shellcheck shell=sh
# Split mode: only the devices on TSEM_SPLIT_MACS use the exit node (with the kill switch and the failover); the router and every other device stay
# DIRECT. The exit-node logic is the one of the exit mode. A list that is empty protects nobody, it never means "everybody".

M1=aa:bb:cc:00:00:01
M2=aa:bb:cc:00:00:02

go_split() { tsem set split --no-wait >/dev/null 2>&1; tk "${1:-8}"; }
scope() { cat "$TSEM_MOCK_DIR/scope" 2>/dev/null || echo none; }

test_split_runs_the_exit_logic_but_the_guard_covers_the_listed_devices_only() {
	tsem device add "$M1" >/dev/null 2>&1 || fail "add failed"
	go_split
	assert_eq mode split "$(st mode)"
	assert_eq state PRIMARY_ACTIVE "$(st state)"
	assert_eq scope "split $M1" "$(scope)"
	assert_eq guard exit "$(guard)"
	assert_eq status_scope split "$(st scope)"
	assert_eq status_macs "$M1" "$(st split_macs)"
	assert_eq exit "$P1" "$(cat "$TSEM_MOCK_DIR/exit")"
}

test_the_scope_is_all_in_the_exit_mode_and_in_direct_without_a_list() {
	tsem device add "$M1" >/dev/null 2>&1
	go_split
	go_exit
	assert_eq scope all "$(scope)"
	assert_eq status_scope all "$(st scope)"
	tsem device remove "$M1" >/dev/null 2>&1
	go_split
	tsem set direct --no-wait >/dev/null 2>&1; tk 3
	assert_eq guard open "$(guard)"
	assert_eq scope all "$(scope)"
}

test_an_empty_list_protects_nobody_but_the_mode_still_works() {
	go_split
	assert_eq scope "split " "$(scope)"
	assert_eq state PRIMARY_ACTIVE "$(st state)"
}

test_without_a_usable_node_the_listed_devices_are_blocked_and_the_scope_stays_split() {
	tsem device add "$M1" >/dev/null 2>&1
	: >"$TSEM_MOCK_DIR/down_all"
	go_split 10
	assert_eq state BLOCKED "$(st state)"
	assert_eq guard blocked "$(guard)"
	assert_eq scope "split $M1" "$(scope)"
	assert_eq mode split "$(st mode)"
}

test_split_fails_over_like_the_exit_mode() {
	tsem device add "$M1" >/dev/null 2>&1
	go_split
	mkdir -p "$TSEM_MOCK_DIR/down"; : >"$TSEM_MOCK_DIR/down/$P1"
	tk 12
	assert_eq exit "$P2" "$(cat "$TSEM_MOCK_DIR/exit")"
	assert_eq scope "split $M1" "$(scope)"
	case $(guard) in exit | blocked) ;; *) fail "the guard must stay closed" ;; esac
}

test_the_guard_never_opens_when_going_from_the_exit_mode_to_split_and_back() {
	go_exit
	_e=$(wc -l <"$TSEM_MOCK_DIR/events" | tr -d ' ')
	tsem set split --no-wait >/dev/null 2>&1; tk 8
	tsem set exit --no-wait >/dev/null 2>&1; tk 8
	assert_never_open_after "$_e"
	assert_eq mode exit "$(st mode)"
}

test_split_needs_a_primary_node_and_is_refused_while_serving() {
	tsem set direct --no-wait >/dev/null 2>&1; tk 2
	tsem serve on >/dev/null 2>&1 || fail "serve on failed"
	if _o=$(tsem set split --no-wait 2>&1); then fail "must be refused: $_o"; fi
	assert_contains hint "serve off" "$_o"
	assert_eq mode direct "$(st mode)"
}

test_serve_on_from_split_remembers_split_and_serve_off_brings_it_back() {
	tsem device add "$M1" >/dev/null 2>&1
	go_split
	tsem serve on >/dev/null 2>&1 || fail "serve on failed"
	assert_eq mode direct "$(st mode)"
	tsem serve off >/dev/null 2>&1 || fail "serve off failed"
	assert_eq mode split "$(st mode)"
}

test_device_add_normalises_validates_and_is_limited() {
	tsem device add AA-BB-CC-00-00-0A >/dev/null 2>&1 || fail "upper case and dashes must be accepted"
	assert_eq list "aa:bb:cc:00:00:0a" "$(tsem device list)"
	for _b in '' 'aa:bb' 'zz:bb:cc:00:00:01' '01:00:5e:00:00:01' 'ff:ff:ff:ff:ff:ff' '00:00:00:00:00:00' 'aa:bb:cc:00:00:01;id'; do
		if tsem device add "$_b" >/dev/null 2>&1; then fail "'$_b' must be refused"; fi
	done
	tsem device add AA-BB-CC-00-00-0A >/dev/null 2>&1 || fail "adding the same device twice is harmless"
	assert_eq count 1 "$(tsem device list | wc -l | tr -d ' ')"
	_i=1
	while [ "$_i" -le 15 ]; do tsem device add "aa:bb:cc:01:00:$(printf '%02x' "$_i")" >/dev/null 2>&1 || fail "device $_i must fit"; _i=$((_i + 1)); done
	if tsem device add aa:bb:cc:02:00:01 >/dev/null 2>&1; then fail "the 17th device must be refused"; fi
}

test_device_remove_and_the_json_list() {
	tsem device add "$M1" >/dev/null 2>&1; tsem device add "$M2" >/dev/null 2>&1
	assert_contains json "\"devices\":[\"$M1\",\"$M2\"]" "$(tsem device list --json)"
	tsem device remove "$M1" >/dev/null 2>&1 || fail "remove failed"
	assert_eq list "$M2" "$(tsem device list)"
	tsem device remove "$M1" >/dev/null 2>&1 || fail "removing an unknown device is harmless"
}

test_changing_the_list_in_split_reapplies_the_rules_and_flushes_the_changed_devices() {
	tsem device add "$M1" >/dev/null 2>&1
	go_split
	tsem device add "$M2" >/dev/null 2>&1 || fail "add failed"
	assert_eq scope "split $M1 $M2" "$(scope)"
	assert_contains flush "flush $M1 $M2" "$(cat "$TSEM_MOCK_DIR/events")"
	tsem device remove "$M1" >/dev/null 2>&1 || fail "remove failed"
	assert_eq scope "split $M2" "$(scope)"
	assert_eq guard exit "$(guard)"
}

test_changing_the_list_never_opens_the_guard() {
	tsem device add "$M1" >/dev/null 2>&1
	go_split
	_e=$(wc -l <"$TSEM_MOCK_DIR/events" | tr -d ' ')
	tsem device add "$M2" >/dev/null 2>&1
	tsem device remove "$M1" >/dev/null 2>&1
	assert_never_open_after "$_e"
}

test_the_list_is_kept_when_the_mode_changes() {
	tsem device add "$M1" >/dev/null 2>&1
	go_split; go_exit
	tsem set direct --no-wait >/dev/null 2>&1; tk 2
	assert_eq list "$M1" "$(tsem device list)"
}

test_failover_now_works_in_split() {
	tsem device add "$M1" >/dev/null 2>&1
	go_split
	tsem failover now >/dev/null 2>&1 || fail "failover now must work in split"
}

test_the_leak_test_knows_the_split_mode() {
	tsem device add "$M1" >/dev/null 2>&1
	go_split
	_o=$(tsem leaktest 2>&1)
	assert_contains info "SPLIT" "$_o"
	assert_contains guard "split-guard" "$_o"
}

test_an_invalid_list_in_the_config_file_is_ignored() {
	printf 'TSEM_SPLIT_MACS="aa:bb:cc:00:00:01 nonsense"\n' >>"$TSEM_CONF"
	assert_eq list "" "$(tsem device list)"
}

test_device_usage_error() {
	if tsem device bogus >/dev/null 2>&1; then fail "unknown subcommand must fail"; fi
}

# ---- DIRECT keeps the devices on the list closed (v1.3): they never go direct, everybody else and the router do
test_direct_with_a_list_holds_the_listed_devices_and_leaves_everybody_else_direct() {
	tsem device add "$M1" >/dev/null 2>&1
	go_split
	tsem set direct --no-wait >/dev/null 2>&1; tk 3
	assert_eq mode direct "$(st mode)"
	assert_eq guard blocked "$(guard)"
	assert_eq scope "split $M1" "$(scope)"
	assert_eq exit none "$(mexit)"
	assert_eq status_scope split "$(st scope)"
	assert_eq state DISABLED "$(st state)"
	assert_eq ks true "$(st kill_switch_active)"
	assert_eq leak false "$(st leak_risk)"
}

test_direct_with_an_empty_list_is_open_as_before() {
	go_split
	tsem set direct --no-wait >/dev/null 2>&1; tk 3
	assert_eq guard open "$(guard)"
	assert_eq scope all "$(scope)"
	assert_eq ks false "$(st kill_switch_active)"
}

test_direct_holds_from_every_mode_and_never_lets_the_listed_device_through() {
	tsem device add "$M1" >/dev/null 2>&1
	go_exit
	_e=$(wc -l <"$TSEM_MOCK_DIR/events" | tr -d ' ')
	tsem set direct --no-wait >/dev/null 2>&1; tk 3
	assert_eq guard blocked "$(guard)"; assert_eq scope "split $M1" "$(scope)"
	assert_never_open_after "$_e"
	tsem set blocked --no-wait >/dev/null 2>&1; tk 3
	assert_eq blocked-scope all "$(scope)"
	_e=$(wc -l <"$TSEM_MOCK_DIR/events" | tr -d ' ')
	tsem set direct --no-wait >/dev/null 2>&1; tk 3
	assert_eq guard blocked "$(guard)"; assert_eq scope "split $M1" "$(scope)"
	assert_never_open_after "$_e"
}

test_the_list_decides_the_direct_guard_at_once() {
	tsem set direct --no-wait >/dev/null 2>&1; tk 3
	assert_eq open-first open "$(guard)"
	tsem device add "$M1" >/dev/null 2>&1 || fail "add failed"
	assert_eq closed-at-once blocked "$(guard)"
	assert_eq scope "split $M1" "$(scope)"
	tsem device add "$M2" >/dev/null 2>&1
	assert_eq scope "split $M1 $M2" "$(scope)"
	tsem device remove "$M1" >/dev/null 2>&1; tsem device remove "$M2" >/dev/null 2>&1
	assert_eq open-again open "$(guard)"
	assert_eq scope all "$(scope)"
}

test_direct_hold_is_kept_by_the_tick_reapply_and_boot() {
	tsem device add "$M1" >/dev/null 2>&1
	tsem set direct --no-wait >/dev/null 2>&1; tk 4
	assert_eq tick blocked "$(guard)"
	tsem reapply >/dev/null 2>&1
	assert_eq reapply blocked "$(guard)"; assert_eq scope "split $M1" "$(scope)"
	tsem boot >/dev/null 2>&1
	assert_eq boot blocked "$(guard)"; assert_eq scope "split $M1" "$(scope)"
	assert_eq leak false "$(st leak_risk)"
}

test_direct_hold_clears_a_stray_exit_node_so_the_listed_devices_are_blocked_not_tunnelled() {
	tsem device add "$M1" >/dev/null 2>&1
	go_split
	assert_eq exit "$P1" "$(mexit)"
	tsem set direct --no-wait >/dev/null 2>&1; tk 2
	assert_eq exit none "$(mexit)"
	printf '%s\n' "$P1" >"$TSEM_MOCK_DIR/exit"
	tk 4
	assert_eq exit none "$(mexit)"
}

test_the_leak_test_knows_direct_with_a_list() {
	tsem device add "$M1" >/dev/null 2>&1
	tsem set direct --no-wait >/dev/null 2>&1; tk 3
	_o=$(tsem leaktest 2>&1)
	assert_contains hold "BLOCKED (never direct)" "$_o"
	assert_contains check "direct-hold" "$_o"
	assert_contains mode '"mode":"direct"' "$(tsem leaktest --json 2>/dev/null)"
}

test_blocked_covers_every_device_even_with_a_list() {
	tsem device add "$M1" >/dev/null 2>&1
	tsem set blocked --no-wait >/dev/null 2>&1; tk 3
	assert_eq guard blocked "$(guard)"; assert_eq scope all "$(scope)"; assert_eq status_scope all "$(st scope)"
}

# ---- own names for devices
test_a_device_name_is_stored_listed_and_removed() {
	tsem device name "$M1" "Büro Notebook" >/dev/null 2>&1 || fail "name refused"
	assert_contains file "DEV_AABBCC000001=Büro Notebook" "$(cat "$(dirname "$TSEM_CONF")/devices.conf")"
	tsem device name "$M1" "" >/dev/null 2>&1 || fail "removing the name failed"
	if grep -q DEV_AABBCC000001 "$(dirname "$TSEM_CONF")/devices.conf"; then fail "name must be gone"; fi
}

test_device_names_are_validated() {
	for _b in 'a"b' 'a\b' 'a$b' 'a`b' 'a=b' 'a|b' 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa'; do
		if tsem device name "$M1" "$_b" >/dev/null 2>&1; then fail "'$_b' must be refused"; fi
	done
	if tsem device name 'zz:bb' "x" >/dev/null 2>&1; then fail "bad address must be refused"; fi
	[ ! -s "$(dirname "$TSEM_CONF")/devices.conf" ] || fail "nothing may have been written"
}

test_device_names_travel_with_backup_and_restore() {
	tsem device name "$M1" "Fire Stick" >/dev/null 2>&1
	tsem backup "$T/bk.tar.gz" >/dev/null 2>&1 || fail "backup failed"
	tsem device name "$M1" "" >/dev/null 2>&1
	tsem restore "$T/bk.tar.gz" >/dev/null 2>&1 || fail "restore failed"
	assert_contains back "DEV_AABBCC000001=Fire Stick" "$(cat "$(dirname "$TSEM_CONF")/devices.conf")"
}

# 1.7.0: devices without Internet
test_deny_add_normalises_validates_lists_and_is_limited() {
	assert_eq empty "" "$(tsem deny list)"
	tsem deny add AA-BB-CC-00-00-01 >/dev/null 2>&1 || fail "add failed"
	assert_eq normalised "$M1" "$(tsem deny list)"
	tsem deny add "$M1" >/dev/null 2>&1
	assert_eq no_duplicate 1 "$(tsem deny list | wc -l | tr -d ' ')"
	tsem deny add not-a-mac >/dev/null 2>&1 && fail "invalid address accepted"
	tsem deny add 01:00:5e:00:00:01 >/dev/null 2>&1 && fail "multicast address accepted"
	assert_contains json "\"devices\":[\"$M1\"]" "$(tsem deny list --json)"
	_i=1; while [ "$_i" -le 16 ]; do tsem deny add "aa:bb:cc:01:00:$(printf '%02x' $_i)" >/dev/null 2>&1; _i=$((_i + 1)); done
	tsem deny add aa:bb:cc:02:00:01 >/dev/null 2>&1 && fail "more than 16 accepted"
	tsem deny remove "$M1" >/dev/null 2>&1 || fail "remove failed"
	case $(tsem deny list) in *"$M1"*) fail "still listed" ;; esac
	tsem deny frobnicate >/dev/null 2>&1 && fail "unknown subcommand accepted"
	return 0
}

test_the_deny_list_is_independent_of_the_split_list_and_changes_flush_the_device() {
	tsem device add "$M1" >/dev/null 2>&1
	tsem deny add "$M2" >/dev/null 2>&1 || fail "add failed"
	assert_eq split_list "$M1" "$(tsem device list)"
	assert_eq deny_list "$M2" "$(tsem deny list)"
	assert_contains flush "flush $M2" "$(cat "$TSEM_MOCK_DIR/events")"
}

test_changing_the_deny_list_never_opens_the_guard() {
	go_exit
	_e=$(wc -l <"$TSEM_MOCK_DIR/events" | tr -d ' ')
	tsem deny add "$M2" >/dev/null 2>&1
	tsem deny remove "$M2" >/dev/null 2>&1
	assert_eq guard exit "$(guard)"
	assert_never_open_after "$_e"
}

test_an_invalid_deny_list_in_the_config_file_is_ignored() {
	printf 'TSEM_DENY_MACS="not-a-mac"\n' >>"$TSEM_CONF"
	assert_eq ignored "" "$(tsem deny list)"
}

# shellcheck shell=sh
# Profiles: named exit-node lists, switched in one step. A profile never touches protection settings, never opens the guard, and a switch to
# nodes that cannot be used is refused while the exit mode is active.

A1=100.64.0.20
A2=100.64.0.21

_pf_base() { # a first node list is configured and saved as "home"
	# the test environment exports the primary and secondary: they would override the file, so the list comes from tsem.conf only
	unset TSEM_PRIMARY TSEM_SECONDARY TSEM_NODES TSEM_NODE_NAMES
	tsem config set TSEM_NODES="$P1 $P2" TSEM_NODE_NAMES="de-a de-b" TSEM_MODE_LABEL=Germany >/dev/null 2>&1 || fail "config set failed"
	tsem profile save home >/dev/null 2>&1 || fail "save failed"
}
_pf_second() { # a second list is saved as "travel", then the first one is active again
	tsem config set TSEM_NODES="$A1 $A2" TSEM_NODE_NAMES="id-a id-b" TSEM_MODE_LABEL=Indonesia >/dev/null 2>&1 || fail "config set failed"
	tsem profile save travel >/dev/null 2>&1 || fail "save failed"
	tsem profile use home >/dev/null 2>&1 || fail "use home failed"
}
_pf_prim() { tsem config get | sed -n 's/^primary=//p'; }

test_save_stores_the_current_list_and_marks_it_active() {
	_pf_base
	_o=$(tsem profile list)
	assert_contains name "home nodes=2 active=yes" "$_o"
	assert_contains show "1 $P1 de-a" "$(tsem profile show home)"
	assert_contains label "label=Germany" "$(tsem profile show home)"
}

test_use_switches_the_node_list_and_the_active_marker() {
	_pf_base; _pf_second
	assert_eq prim "$P1" "$(_pf_prim)"
	tsem profile use travel >/dev/null 2>&1 || fail "use travel failed"
	assert_eq prim "$A1" "$(_pf_prim)"
	_o=$(tsem profile list)
	assert_contains t "travel nodes=2 active=yes" "$_o"
	assert_contains h "home nodes=2 active=no" "$_o"
	assert_contains lab '"mode_label":"Indonesia"' "$(tsem config get --json)"
}

test_a_changed_live_list_means_no_profile_is_active() {
	_pf_base
	tsem config set TSEM_PRIMARY_NAME=de-changed >/dev/null 2>&1
	assert_contains none "home nodes=2 active=no" "$(tsem profile list)"
}

test_names_are_validated_and_unknown_profiles_are_refused() {
	_pf_base
	for _n in '' '-x' 'a b' 'a/b' 'abcdefghijklmnopqrstu' 'x;y'; do
		if tsem profile save "$_n" >/dev/null 2>&1; then fail "name '$_n' must be refused"; fi
	done
	if tsem profile use nope >/dev/null 2>&1; then fail "an unknown profile must be refused"; fi
	if tsem profile delete nope >/dev/null 2>&1; then fail "an unknown profile cannot be deleted"; fi
	if tsem profile show nope >/dev/null 2>&1; then fail "an unknown profile cannot be shown"; fi
}

test_at_most_eight_profiles() {
	_pf_base
	_i=2
	while [ "$_i" -le 8 ]; do tsem profile save "p$_i" >/dev/null 2>&1 || fail "profile $_i must fit"; _i=$((_i + 1)); done
	if tsem profile save p9 >/dev/null 2>&1; then fail "the ninth profile must be refused"; fi
	tsem profile save p3 >/dev/null 2>&1 || fail "saving an existing name again reuses its slot"
}

test_save_again_overwrites_the_same_profile() {
	_pf_base
	tsem config set TSEM_NODES="$A1" TSEM_NODE_NAMES="id-a" >/dev/null 2>&1
	tsem profile save home >/dev/null 2>&1
	assert_contains one "home nodes=1 active=yes" "$(tsem profile list)"
	assert_eq count 1 "$(tsem profile list | wc -l | tr -d ' ')"
}

test_delete_removes_the_profile_but_keeps_the_live_list() {
	_pf_base; _pf_second
	tsem profile delete travel >/dev/null 2>&1 || fail "delete failed"
	assert_eq count 1 "$(tsem profile list | wc -l | tr -d ' ')"
	assert_eq prim "$P1" "$(_pf_prim)"
}

test_in_the_exit_mode_a_switch_to_unusable_nodes_is_refused_and_changes_nothing() {
	_pf_base; _pf_second
	go_german
	mkdir -p "$TSEM_MOCK_DIR/node_bad"; : >"$TSEM_MOCK_DIR/node_bad/$A1"; : >"$TSEM_MOCK_DIR/node_bad/$A2"
	if _o=$(tsem profile use travel 2>&1); then fail "must be refused: $_o"; fi
	assert_contains why "BLOCKED" "$_o"
	assert_eq prim "$P1" "$(_pf_prim)"
	assert_eq mode german "$(st mode)"
}

test_force_applies_it_anyway_and_the_guard_is_never_open() {
	_pf_base; _pf_second
	go_german
	mkdir -p "$TSEM_MOCK_DIR/node_bad"; : >"$TSEM_MOCK_DIR/node_bad/$A1"; : >"$TSEM_MOCK_DIR/node_bad/$A2"
	tsem profile use travel --force >/dev/null 2>&1 || fail "--force must apply it"
	assert_eq prim "$A1" "$(_pf_prim)"
	tk 6
	case $(guard) in german | blocked) ;; *) fail "the guard must stay closed, it is '$(guard)'" ;; esac
	assert_eq mode german "$(st mode)"
}

test_in_direct_a_switch_to_unusable_nodes_only_warns() {
	_pf_base; _pf_second
	tsem set direct --no-wait >/dev/null 2>&1; tk 3
	mkdir -p "$TSEM_MOCK_DIR/node_bad"; : >"$TSEM_MOCK_DIR/node_bad/$A1"; : >"$TSEM_MOCK_DIR/node_bad/$A2"
	_o=$(tsem profile use travel 2>&1) || fail "in DIRECT nothing uses the list: $_o"
	assert_contains warn "warning" "$_o"
	assert_eq prim "$A1" "$(_pf_prim)"
	assert_eq mode direct "$(st mode)"
}

test_a_broken_profile_file_is_refused_and_nothing_changes() {
	_pf_base
	printf 'PROFILE_2_NAME=bad\nPROFILE_2_NODES=not-an-ip\nPROFILE_2_NODE_NAMES=\nPROFILE_2_LABEL=\n' >>"$(dirname "$TSEM_CONF")/profiles.conf"
	if tsem profile use bad >/dev/null 2>&1; then fail "an invalid node list must be refused"; fi
	assert_eq prim "$P1" "$(_pf_prim)"
}

test_a_profile_never_changes_protection_settings() {
	_pf_base; _pf_second
	_before=$(grep -v -E '^TSEM_(NODES|NODE_NAMES|PRIMARY|SECONDARY|PRIMARY_NAME|SECONDARY_NAME|MODE_LABEL)=' "$TSEM_CONF" | sort)
	tsem profile use travel >/dev/null 2>&1
	_after=$(grep -v -E '^TSEM_(NODES|NODE_NAMES|PRIMARY|SECONDARY|PRIMARY_NAME|SECONDARY_NAME|MODE_LABEL)=' "$TSEM_CONF" | sort)
	assert_eq same "$_before" "$_after"
}

test_the_json_list_is_one_object() {
	_pf_base; _pf_second
	_j=$(tsem profile list --json)
	case $_j in '{'*'}') ;; *) fail "not one JSON object: $_j" ;; esac
	assert_contains active '"active":"home"' "$_j"
	assert_contains max '"max":8' "$_j"
	assert_contains item '{"name":"travel","nodes":2,"label":"Indonesia","active":false}' "$_j"
	command -v python3 >/dev/null 2>&1 && { printf '%s' "$_j" | python3 -c 'import sys,json; d=json.load(sys.stdin); assert len(d["profiles"])==2' || fail "JSON does not parse"; }
	true
}

test_backup_and_restore_take_the_profiles_along() {
	_pf_base; _pf_second
	tsem backup "$T/b.tgz" >/dev/null 2>&1 || fail "backup failed"
	assert_contains arch "profiles.conf" "$(tar tzf "$T/b.tgz")"
	rm -f "$(dirname "$TSEM_CONF")/profiles.conf"
	assert_eq gone 0 "$(tsem profile list | wc -l | tr -d ' ')"
	tsem restore "$T/b.tgz" >/dev/null 2>&1 || fail "restore failed"
	assert_eq back 2 "$(tsem profile list | wc -l | tr -d ' ')"
}

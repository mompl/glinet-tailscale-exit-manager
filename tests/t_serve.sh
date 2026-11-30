# shellcheck shell=sh
# Serve mode: the router offers itself as an exit node. Off by default; excludes the exit mode; never leaves BLOCKED; "serve off" never opens the guard.

_sv_on() { [ "$(tsem serve status | sed -n 's/^serve=//p')" = on ]; }

test_serve_is_off_by_default_and_status_says_so() {
	assert_eq off off "$(tsem serve status | sed -n 's/^serve=//p')"
	assert_contains json '"serve":"off"' "$(tsem status --json)"
	assert_eq text off "$(tsem status | sed -n 's/^serve=//p')"
	[ ! -e "$TSEM_MOCK_DIR/serve" ] || fail "nothing may be offered by default"
}

test_serve_on_from_direct_offers_the_exit_node() {
	tsem set direct --no-wait >/dev/null 2>&1; tk 2
	tsem serve on >/dev/null 2>&1 || fail "serve on failed"
	_sv_on || fail "status must say serving"
	[ -e "$TSEM_MOCK_DIR/serve" ] || fail "the offer must reach the backend"
	assert_contains json '"serve":"on"' "$(tsem status --json)"
	assert_eq mode direct "$(st mode)"
	assert_contains prev '"previous_mode":"direct"' "$(tsem serve status --json)"
}

test_serve_on_leaves_the_exit_mode_and_off_restores_it_without_opening_the_guard() {
	go_german
	tsem serve on >/dev/null 2>&1 || fail "serve on failed"
	assert_eq mode direct "$(st mode)"
	assert_contains prev '"previous_mode":"german"' "$(tsem serve status --json)"
	_e=$(wc -l <"$TSEM_MOCK_DIR/events" | tr -d ' ')
	tsem serve off >/dev/null 2>&1 || fail "serve off failed"
	assert_eq off off "$(tsem serve status | sed -n 's/^serve=//p')"
	[ ! -e "$TSEM_MOCK_DIR/serve" ] || fail "the offer must be gone"
	assert_eq mode german "$(st mode)"
	tk 6
	case $(guard) in german | blocked) ;; *) fail "the guard must be closed after the exit mode came back, it is '$(guard)'" ;; esac
	assert_never_open_after "$_e"
}

test_serve_on_is_refused_while_blocked_and_changes_nothing() {
	tsem set blocked --no-wait >/dev/null 2>&1; tk 2
	if _o=$(tsem serve on 2>&1); then fail "must be refused: $_o"; fi
	assert_contains why "BLOCKED" "$_o"
	assert_eq mode blocked "$(st mode)"
	[ ! -e "$TSEM_MOCK_DIR/serve" ] || fail "nothing may be offered"
	_sv_on && fail "must not be serving"
	true
}

test_the_exit_mode_is_refused_while_serving() {
	tsem set direct --no-wait >/dev/null 2>&1; tk 2
	tsem serve on >/dev/null 2>&1 || fail "serve on failed"
	if _o=$(tsem set exit --no-wait 2>&1); then fail "must be refused: $_o"; fi
	assert_contains hint "serve off" "$_o"
	assert_eq mode direct "$(st mode)"
	tsem set blocked --no-wait >/dev/null 2>&1 || fail "BLOCKED must stay possible while serving"
	assert_eq mode blocked "$(st mode)"
}

test_a_refusal_by_tailscale_rolls_everything_back() {
	go_german
	: >"$TSEM_MOCK_DIR/fail_serve"
	if _o=$(tsem serve on 2>&1); then fail "must fail: $_o"; fi
	_sv_on && fail "must not claim to serve"
	[ ! -e "$TSEM_MOCK_DIR/serve" ] || fail "nothing may be offered"
	rm -f "$TSEM_MOCK_DIR/fail_serve"
	tk 6
	assert_eq mode german "$(st mode)"
	case $(guard) in german | blocked) ;; *) fail "the guard must be closed again, it is '$(guard)'" ;; esac
}

test_if_the_offer_cannot_be_removed_the_router_keeps_saying_it_serves() {
	tsem set direct --no-wait >/dev/null 2>&1; tk 2
	tsem serve on >/dev/null 2>&1 || fail "serve on failed"
	: >"$TSEM_MOCK_DIR/fail_serve"
	if tsem serve off >/dev/null 2>&1; then fail "must fail"; fi
	_sv_on || fail "the router must still say it serves (the offer is still there)"
	rm -f "$TSEM_MOCK_DIR/fail_serve"
	tsem serve off >/dev/null 2>&1 || fail "second try failed"
	_sv_on && fail "must be off now"
	true
}

test_serve_off_while_not_serving_is_harmless() {
	go_german
	tsem serve off >/dev/null 2>&1 || fail "must be a no-op"
	assert_eq mode german "$(st mode)"
}

test_serve_off_keeps_a_mode_the_user_chose_meanwhile() {
	go_german
	tsem serve on >/dev/null 2>&1 || fail "serve on failed"
	tsem set blocked --no-wait >/dev/null 2>&1; tk 2
	tsem serve off >/dev/null 2>&1 || fail "serve off failed"
	assert_eq mode blocked "$(st mode)"
}

test_serve_on_removes_a_running_direct_timer() {
	tsem set direct --for 30m --no-wait >/dev/null 2>&1; tk 2
	case $(tsem status --json) in *'"direct_until":0,'*) fail "the timer must be running before" ;; esac
	tsem serve on >/dev/null 2>&1 || fail "serve on failed"
	assert_contains until '"direct_until":0,' "$(tsem status --json)"
}

test_serve_survives_the_controller_ticks() {
	tsem set direct --no-wait >/dev/null 2>&1; tk 2
	tsem serve on >/dev/null 2>&1 || fail "serve on failed"
	tk 5
	_sv_on || fail "ticks must not change the serve state"
	assert_eq mode direct "$(st mode)"
}

test_serve_usage_error() {
	if tsem serve bogus >/dev/null 2>&1; then fail "unknown subcommand must fail"; fi
}

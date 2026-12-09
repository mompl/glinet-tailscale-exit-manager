# shellcheck shell=sh
# tailscaled watchdog and incidents: restart a daemon that runs but does not answer, never anything else; the guard is not touched.

_restarts() { _c=$(grep -c ' ts-restart$' "$TSEM_MOCK_DIR/events" 2>/dev/null); echo "${_c:-0}"; }
_inc() { cat "$TSEM_STATE_DIR/incidents" 2>/dev/null; }
_later() { export TSEM_NOW=$((TSEM_NOW + $1)); }

test_wd_restarts_a_hung_tailscaled_only_after_the_waiting_time() {
	go_exit
	_s=$(ev_seq)
	mflag ts_hung
	tk 1
	assert_eq "not on the first silent answer" 0 "$(_restarts)"
	_later 60; tk 1
	assert_eq "not before 90 s" 0 "$(_restarts)"
	_later 30; tk 1
	assert_eq "after 90 s" 1 "$(_restarts)"
	assert_never_open_after "$_s"
	assert_contains evidence "|tailscale-no-answer|" "$(_inc)"
	assert_contains restart "|tailscale-restarted|" "$(_inc)"
}

test_wd_a_short_hang_that_recovers_starts_the_waiting_time_again() {
	go_exit
	mflag ts_hung; tk 1
	munflag ts_hung; _later 80; tk 1
	mflag ts_hung; _later 20; tk 1
	assert_eq "the old start time was dropped" 0 "$(_restarts)"
}

test_wd_never_reacts_to_a_dead_exit_node_or_missing_internet() {
	go_exit
	mflag down_all
	tk 5; _later 600; tk 5
	assert_eq "no restart" 0 "$(_restarts)"
}

test_wd_never_starts_a_tailscaled_that_is_not_running() {
	go_exit
	mflag ts_stopped; mflag ts_hung
	tk 1; _later 600; tk 1
	assert_eq "no restart" 0 "$(_restarts)"
}

test_wd_at_most_three_restarts_per_hour_then_again_later() {
	go_exit
	mflag ts_hung; mflag ts_hung_stays
	_i=0
	while [ "$_i" -lt 8 ]; do tk 1; _later 100; tk 1; _later 100; _i=$((_i + 1)); done
	assert_eq "limited" 3 "$(_restarts)"
	assert_eq "limit noted once" 1 "$(_inc | grep -c '|restart-limit|')"
	_later 3600; tk 1; _later 100; tk 1
	assert_eq "an hour later" 4 "$(_restarts)"
}

test_wd_zero_switches_it_off_and_small_values_are_raised_to_30() {
	go_exit
	mflag ts_hung
	export TSEM_TS_WATCHDOG=0
	tk 1; _later 600; tk 1
	assert_eq off 0 "$(_restarts)"
	export TSEM_TS_WATCHDOG=1
	tk 1; _later 10; tk 1
	assert_eq "not after 10 s" 0 "$(_restarts)"
	_later 30; tk 1
	assert_eq "after 30 s" 1 "$(_restarts)"
}

test_wd_does_nothing_in_direct_and_blocked() {
	mflag ts_hung
	tsem set direct >/dev/null 2>&1; tk 1; _later 600; tk 1
	tsem set blocked --no-wait >/dev/null 2>&1; tk 1; _later 600; tk 1
	assert_eq "no restart" 0 "$(_restarts)"
}

test_wd_leaving_an_active_state_is_recorded_and_the_report_counts_restarts() {
	go_exit
	mdown "$P1"; tk 2
	assert_contains incident "|state-" "$(_inc)"
	mup "$P1"
	mflag ts_hung; tk 1; _later 100; tk 1
	assert_contains report "tailscaled restarts by the watchdog: 1" "$(tsem report)"
}

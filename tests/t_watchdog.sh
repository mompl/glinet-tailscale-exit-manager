# shellcheck shell=sh
# tailscaled watchdog and incidents: restart a daemon that runs but does not answer, never anything else; the guard is not touched.

_restarts() { _c=$(grep -c ' ts-restart$' "$TSEM_MOCK_DIR/events" 2>/dev/null); echo "${_c:-0}"; }
_inc() { cat "$TSEM_STATE_DIR/incidents" 2>/dev/null; }
assert_not_contains() { case $3 in *"$2"*) fail "$1: '$3' contains '$2'" ;; esac; }
_later() { export TSEM_NOW=$((TSEM_NOW + $1)); }

test_wd_restarts_a_hung_tailscaled_only_after_the_waiting_time() {
	go_exit
	_s=$(ev_seq)
	mflag ts_hung
	tk 1
	assert_eq "not on the first silent answer" 0 "$(_restarts)"
	_later 30; tk 1
	assert_eq "not before 45 s" 0 "$(_restarts)"
	_later 15; tk 1
	assert_eq "after 45 s" 1 "$(_restarts)"
	assert_never_open_after "$_s"
	assert_contains evidence "|tailscale-no-answer|" "$(_inc)"
	assert_contains restart "|tailscale-restarted|" "$(_inc)"
}

test_wd_a_short_hang_that_recovers_starts_the_waiting_time_again() {
	go_exit
	mflag ts_hung; tk 1
	munflag ts_hung; _later 40; tk 1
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

test_wd_a_hang_keeps_the_exit_node_and_the_guard_and_reports_degraded() {
	go_exit
	_s=$(ev_seq)
	mflag ts_hung; mflag down_all # nothing answers through a hung daemon
	tk 3; _later 50; tk 1
	assert_eq "restarted after the default 45 s" 1 "$(_restarts)"
	assert_contains "reported honestly" "state=DEGRADED" "$(tsem status)"
	assert_contains "guard stays" "guard=exit" "$(tsem status)"
	assert_not_contains "no node was given up" "|state-BLOCKED|" "$(_inc)"
	# the daemon is back but not connected yet: failures within the grace time do not count
	tk 5
	assert_contains "still the same node" "state=DEGRADED" "$(tsem status)"
	munflag down_all; _later 10; tk 1
	assert_contains "back without a new selection" "state=PRIMARY_ACTIVE" "$(tsem status)"
	assert_never_open_after "$_s"
}

test_wd_after_the_grace_time_a_dead_node_counts_again() {
	go_exit
	mflag ts_hung; tk 1; _later 50; tk 1
	mdown "$P1"; _later 31; tk 4
	assert_not_contains "left the dead node" "state=PRIMARY_ACTIVE" "$(tsem status)"
	assert_not_contains "not stuck" "state=DEGRADED" "$(tsem status)"
}

test_wd_sends_one_message_when_the_exit_node_works_again() {
	_notify_stub
	go_exit
	echo 204800 >"$TSEM_MOCK_DIR/ts_rss"
	mflag ts_hung; tk 1; _later 50; tk 1
	sleep 1
	assert_not_contains "not before the recovery" "alert " "$(cat "$TSEM_MOCK_DIR/notified" 2>/dev/null)"
	_later 10; tk 3
	sleep 1
	assert_eq "once" 1 "$(grep -c '^alert ' "$TSEM_MOCK_DIR/notified")"
	assert_contains duration "works again after about " "$(cat "$TSEM_MOCK_DIR/notified")"
	assert_contains memory "tailscaled 200 MB" "$(cat "$TSEM_MOCK_DIR/notified")"
}

_notify_stub() {
	export TSEM_NOTIFY_CONF="$TSEM_MOCK_DIR/notify.conf" TSEM_NOTIFY_BIN="$TSEM_MOCK_DIR/notify.sh"
	: >"$TSEM_NOTIFY_CONF"
	printf '#!/bin/sh\necho "$*" >>"%s/notified"\n' "$TSEM_MOCK_DIR" >"$TSEM_NOTIFY_BIN"
	chmod +x "$TSEM_NOTIFY_BIN"
}

# 2027-01-15 04:00 UTC, the default quiet hour
_quiet_hour() { export TZ=UTC0 TSEM_NOW=1799985600; echo 1000 >"$TSEM_MOCK_DIR/ts_bytes"; echo 204800 >"$TSEM_MOCK_DIR/ts_rss"; }

test_mem_restarts_a_large_tailscaled_in_the_quiet_hour_once_a_day() {
	go_exit
	_s=$(ev_seq)
	_quiet_hour
	tk 1
	assert_eq "first look only measures" 0 "$(_restarts)"
	_later 20; tk 1
	assert_eq "idle and large" 1 "$(_restarts)"
	assert_contains incident "|tailscale-memory-restart|" "$(_inc)"
	_later 40; tk 1; _later 20; tk 1; _later 20; tk 1
	assert_eq "only once" 1 "$(_restarts)"
	assert_never_open_after "$_s"
}

test_mem_never_while_traffic_flows_when_small_at_other_hours_or_off() {
	go_exit
	_quiet_hour
	tk 1; _later 20; echo 9000000 >"$TSEM_MOCK_DIR/ts_bytes"; tk 1
	assert_eq "busy" 0 "$(_restarts)"
	echo 102400 >"$TSEM_MOCK_DIR/ts_rss"; _later 20; tk 1; _later 20; tk 1
	assert_eq "small" 0 "$(_restarts)"
	echo 204800 >"$TSEM_MOCK_DIR/ts_rss"; export TSEM_TS_RSS_MAX=0; _later 20; tk 1; _later 20; tk 1
	assert_eq "off" 0 "$(_restarts)"
	unset TSEM_TS_RSS_MAX; _later 7200; tk 1; _later 20; tk 1
	assert_eq "06:00" 0 "$(_restarts)"
}

# 1.7.3: a large tailscaled on a router that is short of memory is restarted at once (not only in the quiet hour, not only when idle)
_meminfo() { mkdir -p "$T/proc"; printf 'MemTotal:  490000 kB\nMemAvailable: %s kB\n' "$1" >"$T/proc/meminfo"; export TSEM_PROC=$T/proc; }

test_mem_hard_restarts_a_large_tailscaled_at_once_when_memory_is_short() {
	go_exit
	_s=$(ev_seq)
	_meminfo 40000
	echo 215040 >"$TSEM_MOCK_DIR/ts_rss"
	echo 99999999 >"$TSEM_MOCK_DIR/ts_bytes"
	tk 1
	assert_eq "restarted at once, traffic or not" 1 "$(_restarts)"
	assert_contains incident "|tailscale-memory-low|" "$(_inc)"
	assert_never_open_after "$_s"
	_later 60; tk 1; _later 60; tk 1
	assert_eq "not again within the hour" 1 "$(_restarts)"
	_later 3700; tk 1
	assert_eq "again after an hour if it is still large and memory short" 2 "$(_restarts)"
}

test_mem_hard_leaves_alone_what_is_small_what_has_memory_to_spare_and_when_off() {
	go_exit
	_meminfo 40000; echo 102400 >"$TSEM_MOCK_DIR/ts_rss"; tk 1
	assert_eq "small tailscaled" 0 "$(_restarts)"
	_meminfo 300000; echo 215040 >"$TSEM_MOCK_DIR/ts_rss"; _later 20; tk 1
	assert_eq "memory to spare" 0 "$(_restarts)"
	_meminfo 40000; export TSEM_TS_RSS_HARD=0; _later 20; tk 1
	assert_eq "off" 0 "$(_restarts)"
}

# the real restart (backend_ipt) with a fake init script and a fake pidof: stop, wait for the old process, then start
_fake_restart_setup() {
	mkdir -p "$T/fb"; : >"$T/fb/log"
	printf '#!/bin/sh\nif [ -r "%s/fb/pid" ] && kill -0 "$(cat "%s/fb/pid")" 2>/dev/null; then cat "%s/fb/pid"; else exit 1; fi\n' "$T" "$T" "$T" >"$T/fb/pidof"
	printf '#!/bin/sh\necho "$1" >>"%s/fb/log"\ncase "$1" in stop) [ -e "%s/fb/stubborn" ] || { kill -9 "$(cat "%s/fb/pid")" 2>/dev/null; sleep 1; } ;; esac\n' "$T" "$T" "$T" >"$T/fb/init"
	chmod +x "$T/fb/pidof" "$T/fb/init"
	sleep 300 & echo $! >"$T/fb/pid"
}
_fake_restart() { ( PATH=$T/fb:$PATH; export PATH TSEM_TS_INIT=$T/fb/init TSEM_TS_STOP_WAIT=2; . "$ROOT/src/usr/lib/tsem/backend_ipt.sh" >/dev/null 2>&1; be_ts_restart ); }

test_restart_stops_the_old_tailscaled_before_the_new_one_starts() {
	_fake_restart_setup
	_p=$(cat "$T/fb/pid")
	_fake_restart
	assert_eq "stop, then start" "stop start" "$(tr '\n' ' ' <"$T/fb/log" | sed 's/ $//')"
	kill -0 "$_p" 2>/dev/null && { kill -9 "$_p" 2>/dev/null; fail "old process still alive"; }
	return 0
}

test_restart_kills_an_old_tailscaled_that_ignores_the_stop_before_starting() {
	_fake_restart_setup
	_p=$(cat "$T/fb/pid"); : >"$T/fb/stubborn"
	_fake_restart
	assert_eq "stop, then start" "stop start" "$(tr '\n' ' ' <"$T/fb/log" | sed 's/ $//')"
	if kill -0 "$_p" 2>/dev/null; then kill -9 "$_p" 2>/dev/null; fail "the stubborn process was not killed"; fi
	return 0
}

# shellcheck shell=sh
# Mock backend for tests. Touches nothing outside $TSEM_MOCK_DIR.
#
# Every mutation is appended to $TSEM_MOCK_DIR/events as "<n> guard <state>" or
# "<n> exit <node>" so tests can assert ordering (guard blocked BEFORE the exit
# node changes, guard never "open" during failover).
#
# Fault injection (create/remove files in $TSEM_MOCK_DIR):
#   down_all        every probe fails
#   down/<ip>       probes of <ip> fail
#   dns_down        be_probe_dns fails
#   fail_exit       be_exit_set fails
#   ts_down         tailscaled dead: be_exit_set fails, be_exit_get = unavailable
#   fail_guard      be_guard_set fails (and changes nothing)
#   drift_guard     be_guard_get reports inconsistent
#   node_bad/<ip>   exit node <ip> fails the identity check; scan_fail: tailscale status unavailable
#   ts_hung         tailscaled runs but does not answer (watchdog); ts_hung_stays: a restart does not help
#   ts_stopped      no tailscaled process at all

be_ts_rss() { cat "$TSEM_MOCK_DIR/ts_rss" 2>/dev/null; }
be_ts_bytes() { cat "$TSEM_MOCK_DIR/ts_bytes" 2>/dev/null; }
be_ts_alive() {
	[ ! -e "$TSEM_MOCK_DIR/ts_stopped" ] || return 2
	[ ! -e "$TSEM_MOCK_DIR/ts_hung" ] || return 1
	return 0
}
be_ts_restart() {
	_mock_ev ts-restart
	[ -e "$TSEM_MOCK_DIR/ts_hung_stays" ] || rm -f "$TSEM_MOCK_DIR/ts_hung"
	return 0
}

_mock_ev() {
	_mn=$(cat "$TSEM_MOCK_DIR/seq" 2>/dev/null || echo 0)
	_mn=$((_mn + 1))
	echo "$_mn" >"$TSEM_MOCK_DIR/seq"
	echo "$_mn $*" >>"$TSEM_MOCK_DIR/events"
}

be_guard_set() {
	case $1 in open | exit | blocked) ;; *) return 1 ;; esac
	[ ! -e "$TSEM_MOCK_DIR/fail_guard" ] || { _mock_ev guard-fail "$1"; return 1; }
	_mock_ev guard "$1"
	echo "$1" >"$TSEM_MOCK_DIR/guard"
	# split mode: the guard covers the listed devices only (the mock records the scope the real backend would apply)
	_mm=$(intent_mode_peek)
	# DIRECT with a non-empty list holds the listed devices: the same scope as the split mode (as in backend_ipt.sh)
	_msp=0; case $_mm in split) _msp=1 ;; direct) [ -z "$TSEM_SPLIT_MACS" ] || _msp=1 ;; esac
	if [ "$_msp" = 1 ] && [ "$1" != open ]; then echo "split $TSEM_SPLIT_MACS" >"$TSEM_MOCK_DIR/scope"; else echo all >"$TSEM_MOCK_DIR/scope"; fi
	command -v dnsup_sync >/dev/null 2>&1 && dnsup_sync "$([ "$_msp" = 1 ] && echo open || echo "$1")"
	return 0
}

# the scope the current intent wants (as backend_ipt.sh): split (also DIRECT with a non-empty list) or all
_mock_scope_want() {
	_mw=$(intent_mode_peek)
	case $_mw in split) echo "split $TSEM_SPLIT_MACS" ;; direct) if [ -n "$TSEM_SPLIT_MACS" ]; then echo "split $TSEM_SPLIT_MACS"; else echo all; fi ;; *) echo all ;; esac
}
be_guard_get() {
	[ ! -e "$TSEM_MOCK_DIR/drift_guard" ] || { echo inconsistent; return 0; }
	_mg=$(cat "$TSEM_MOCK_DIR/guard" 2>/dev/null || echo none)
	# a closed guard built for the other scope is inconsistent (the real backend compares the rules with the wanted scope)
	case $_mg in exit | blocked) [ "$(cat "$TSEM_MOCK_DIR/scope" 2>/dev/null)" = "$(_mock_scope_want)" ] || { echo inconsistent; return 0; } ;; esac
	echo "$_mg"
}

be_guard_remove() { _mock_ev guard-removed; rm -f "$TSEM_MOCK_DIR/guard" "$TSEM_MOCK_DIR/scope"; command -v dnsup_sync >/dev/null 2>&1 && dnsup_sync open; return 0; }

be_exit_set() {
	if [ -e "$TSEM_MOCK_DIR/fail_exit" ] || [ -e "$TSEM_MOCK_DIR/ts_down" ]; then
		_mock_ev exit-fail "$1"
		return 1
	fi
	_mock_ev exit "$1"
	echo "$1" >"$TSEM_MOCK_DIR/exit"
}

be_exit_get() {
	if [ -e "$TSEM_MOCK_DIR/ts_down" ]; then echo unavailable; return 0; fi
	cat "$TSEM_MOCK_DIR/exit" 2>/dev/null || echo none
}

# Exit-node identity: node_bad/<ip> makes the node fail verification (wrong host, offline, not an exit node)
be_nodes_scan() {
	[ ! -e "$TSEM_MOCK_DIR/scan_fail" ] || return 1
	# peers: host|ip[,ip]|online|exitoption|dnslabel  (same format as the real scan)
	mkdir -p "$TSEM_RUN_DIR" 2>/dev/null
	if [ -f "$TSEM_MOCK_DIR/peers" ]; then cp "$TSEM_MOCK_DIR/peers" "$TSEM_RUN_DIR/peers"; else : >"$TSEM_RUN_DIR/peers"; fi
	return 0
}
be_node_why() {
	[ -n "$1" ] || { echo "ok (no name configured: identity NOT verified)"; return 0; }
	[ ! -e "$TSEM_MOCK_DIR/scan_fail" ] || { echo "tailscale status unavailable"; return 1; }
	if [ -e "$TSEM_MOCK_DIR/node_bad/$2" ]; then echo "mock: node failed verification"; return 1; fi
	echo ok
}
be_node_check() { be_node_why "$1" "$2" >/dev/null; }

be_probe_reach() {
	[ ! -e "$TSEM_MOCK_DIR/down_all" ] || return 1
	[ ! -e "$TSEM_MOCK_DIR/down/$1" ] || return 1
	return 0
}

# egress_fail/<ip>: the peer answers (reach ok) but the Internet through it does not work
be_probe_egress() {
	_me=$(be_exit_get)
	case $_me in none | unavailable | pending | '') return 1 ;; esac
	[ ! -e "$TSEM_MOCK_DIR/egress_fail/$_me" ] || return 1
	be_probe_reach "$_me"
}
be_probe_detail() { echo "mock"; }

# split mode: the changed devices whose tracked connections the real backend forgets
be_dev_flush() { [ -n "$(echo $1)" ] || return 0; _mock_ev flush "$(echo $1)"; return 0; }

# serve mode: $TSEM_MOCK_DIR/serve exists while the router "offers" an exit node; fail_serve or ts_down make the change fail
be_serve_set() {
	case $1 in on | off) ;; *) return 1 ;; esac
	if [ -e "$TSEM_MOCK_DIR/fail_serve" ] || [ -e "$TSEM_MOCK_DIR/ts_down" ]; then _mock_ev serve-fail "$1"; return 1; fi
	_mock_ev serve "$1"
	if [ "$1" = on ]; then : >"$TSEM_MOCK_DIR/serve"; else rm -f "$TSEM_MOCK_DIR/serve"; fi
	return 0
}
be_serve_get() {
	if [ -e "$TSEM_MOCK_DIR/ts_down" ]; then echo unavailable; return 0; fi
	if [ -e "$TSEM_MOCK_DIR/serve" ]; then echo on; else echo off; fi
}

be_probe_dns() { [ ! -e "$TSEM_MOCK_DIR/dns_down" ]; }

# private networks that peers advertise to this router (one CIDR per line)
be_subnets_scan() { [ -f "$TSEM_MOCK_DIR/subnets" ] && cat "$TSEM_MOCK_DIR/subnets"; return 0; }

# shellcheck shell=sh
# Local API (rpcd exec plugin "tsem"): validation, reached-vs-requested replies, permissions (ACL),
# concurrency. The plugin is the only thing the GUI and Home Assistant talk to.

_api_setup() {
	command -v python3 >/dev/null 2>&1 || need_skip "python3 is not installed (JSON stand-in for jsonfilter)"
	export PATH=$ROOT/tests/stubs:$PATH
	mkdir -p "$T/bin"
	printf '#!/bin/sh\nexec "%s" "%s/src/usr/sbin/tsem" "$@"\n' "$SH" "$ROOT" >"$T/bin/tsem"
	chmod +x "$T/bin/tsem"
	export TSEM_BIN=$T/bin/tsem
	export TSEM_GLCLIENT_FILE=$T/no-gl-client TSEM_DHCP_CONFIG=$T/no-dhcp-config
	export TSEM_CONF=$T/tsem.conf
	unset TSEM_PRIMARY TSEM_SECONDARY
	printf 'TSEM_PRIMARY=%s\nTSEM_SECONDARY=%s\n' "$P1" "$P2" >"$TSEM_CONF"
	export TSEM_LOGREAD=$T/logread
	printf '#!/bin/sh\nprintf "%%s\\n" "Wed tsem: probe primary: egress ok" "tsem: weird \\"quote\\" and back\\\\slash"\n' >"$T/logread"
	chmod +x "$T/logread"
}
api() { # METHOD [JSON]
	_am=$1; shift
	printf '%s' "${1:-{\}}" | "$SH" "$ROOT/src/usr/libexec/rpcd/tsem" call "$_am"
}
jget() { python3 -c 'import sys,json
d=json.load(sys.stdin)
for k in sys.argv[1].split("."):
    d=d[k]
print(str(d).lower() if isinstance(d,bool) else d)' "$1"; }
jvalid() { python3 -c 'import sys,json; json.load(sys.stdin)'; }

test_api_list_is_valid_json_and_matches_acl() {
	_api_setup
	"$SH" "$ROOT/src/usr/libexec/rpcd/tsem" list | jvalid || fail "list is not valid JSON"
	python3 - "$ROOT" <<'PY' || fail "ACL does not match the methods"
import json, subprocess, sys
root = sys.argv[1]
lst = json.loads(subprocess.check_output(["sh", root + "/src/usr/libexec/rpcd/tsem", "list"]))
acl = json.load(open(root + "/src/usr/share/rpcd/acl.d/tsem.json"))
reads = set(acl["tsem-read"]["read"]["ubus"]["tsem"])
assert "write" not in acl["tsem-read"], "read ACL must not grant write"
writes = set(acl["tsem-write"]["write"]["ubus"]["tsem"])
assert reads.isdisjoint(writes)
assert set(acl["tsem-write"]["read"]["ubus"]["tsem"]) == reads
assert reads | writes == set(lst), (reads | writes, set(lst))
assert writes == {"set_mode", "set_failover", "failover_now", "config_set", "notify_set", "notify_test", "profile_use", "profile_save", "profile_delete", "serve_set", "device_set", "device_name", "deny_set"}
# no wildcard / unauthenticated grants anywhere
raw = open(root + "/src/usr/share/rpcd/acl.d/tsem.json").read()
assert '"*"' not in raw and "unauthenticated" not in raw
PY
}

test_api_status_is_the_controllers_status() {
	_api_setup
	_o=$(api status)
	assert_eq ok true "$(printf '%s' "$_o" | jget ok)"
	assert_eq state BLOCKED "$(printf '%s' "$_o" | jget status.state)"
	assert_eq mode none "$(printf '%s' "$_o" | jget status.mode)"
	assert_eq ipv6 unverified "$(printf '%s' "$_o" | jget status.ipv6_protection)"
}

test_api_set_mode_accepts_the_old_name_german() {
	_api_setup
	_o=$(api set_mode '{"mode":"german","source":"gui"}')
	assert_eq requested exit "$(printf '%s' "$_o" | jget requested)"
	assert_eq mode exit "$(printf '%s' "$_o" | jget status.mode)"
}

test_api_set_mode_exit_reports_requested_and_reached() {
	_api_setup
	# both exit nodes are down: the request is accepted, but the reply must NOT claim an active exit node
	mdown "$P1"; mdown "$P2"
	_o=$(api set_mode '{"mode":"exit","source":"gui"}')
	assert_eq requested exit "$(printf '%s' "$_o" | jget requested)"
	assert_eq src gui "$(printf '%s' "$_o" | jget status.source)"
	assert_eq mode exit "$(printf '%s' "$_o" | jget status.mode)"
	assert_eq active none "$(printf '%s' "$_o" | jget status.active_exit)"
	assert_eq guard blocked "$(printf '%s' "$_o" | jget status.guard)"
	tk 8
	assert_eq state BLOCKED "$(api status | jget status.state)"
	# the primary comes back: only now an exit node is reported as active
	mup "$P1"; tk 8
	_o=$(api status)
	assert_eq state PRIMARY_ACTIVE "$(printf '%s' "$_o" | jget status.state)"
	assert_eq active "$P1" "$(printf '%s' "$_o" | jget status.active_exit)"
	assert_never_open_after 0
}

test_api_direct_needs_explicit_confirmation() {
	_api_setup
	go_exit 8
	_o=$(api set_mode '{"mode":"direct","source":"ha"}')
	assert_eq ok false "$(printf '%s' "$_o" | jget ok)"
	assert_eq code confirmation_required "$(printf '%s' "$_o" | jget code)"
	assert_eq mode exit "$(st mode)"
	assert_eq guard exit "$(guard)"
	_o=$(api set_mode '{"mode":"direct","source":"ha","confirm":true}')
	assert_eq ok true "$(printf '%s' "$_o" | jget ok)"
	assert_eq mode direct "$(st mode)"
	assert_eq guard open "$(guard)"
	assert_eq source ha "$(st source)"
}

test_api_rejects_invalid_arguments_without_side_effects() {
	_api_setup
	go_exit 8
	_i=$(isum)
	for _j in '{"mode":"open"}' '{"mode":""}' '{}' '{"mode":"exit","source":"x y"}' '{"mode":"exit","source":"hw"}' \
		'{"mode":"exit\"; touch '"$T"'/pwned; \""}' '{"mode":"exit","source":"gui;touch '"$T"'/pwned"}' 'not json'; do
		_o=$(api set_mode "$_j")
		assert_eq "ok for $_j" false "$(printf '%s' "$_o" | jget ok)"
	done
	[ ! -e "$T/pwned" ] || fail "injection executed"
	assert_eq intent "$_i" "$(isum)"
	assert_eq mode exit "$(st mode)"
	_o=$(api no_such_method)
	assert_eq code not_found "$(printf '%s' "$_o" | jget code)"
}

test_api_failover_policy_and_failover_now() {
	_api_setup
	go_exit 8
	_o=$(api set_failover '{"mode":"off","source":"gui"}')
	assert_eq failover off "$(printf '%s' "$_o" | jget status.failover)"
	_o=$(api set_failover '{"mode":"sometimes"}')
	assert_eq ok false "$(printf '%s' "$_o" | jget ok)"
	api set_failover '{"mode":"auto"}' >/dev/null
	tk 4
	_o=$(api failover_now)
	assert_eq requested failover_now "$(printf '%s' "$_o" | jget requested)"
	tk 8
	assert_eq exit "$P2" "$(mexit)"
	# the secondary is down -> a manual failover back is refused, the guard stays closed
	mdown "$P1"; tk 2
	_o=$(api failover_now)
	assert_eq ok false "$(printf '%s' "$_o" | jget ok)"
	assert_eq code refused "$(printf '%s' "$_o" | jget code)"
	assert_never_open_after 0
}

test_api_config_set_validates_and_persists() {
	_api_setup
	_o=$(api config_set '{"primary":"100.64.0.20","primary_name":"alpha","secondary":"100.64.0.21","secondary_name":"beta","auto_return":false}')
	assert_eq ok true "$(printf '%s' "$_o" | jget ok)"
	assert_eq primary 100.64.0.20 "$(printf '%s' "$_o" | jget config.primary)"
	assert_eq auto_return false "$(printf '%s' "$_o" | jget config.auto_return)"
	grep -q '^TSEM_PRIMARY=100.64.0.20$' "$TSEM_CONF" || fail "config file not updated"
	grep -q '^TSEM_AUTO_RETURN=0$' "$TSEM_CONF" || fail "auto_return not stored"
	# the same file still parses with the controller's own loader
	assert_eq primary 100.64.0.20 "$(api config_get | jget config.primary)"
	_c=$(md5sum <"$TSEM_CONF")
	for _j in '{"primary":"999.1.1.1"}' '{"primary":""}' '{"primary":"100.64.0.5","secondary":"100.64.0.5"}' '{"secondary":"x;y"}' \
		'{"primary_name":"bad name"}' '{"auto_return":"maybe"}' '{}' '{"primary":"100.64.0.9$(id)"}'; do
		_o=$(api config_set "$_j")
		assert_eq "ok for $_j" false "$(printf '%s' "$_o" | jget ok)"
		assert_eq "unchanged after $_j" "$_c" "$(md5sum <"$TSEM_CONF")"
	done
}

test_api_config_set_never_opens_the_guard() {
	_api_setup
	go_exit 8
	assert_eq state PRIMARY_ACTIVE "$(st state)"
	_s=$(ev_seq)
	api config_set '{"primary":"100.64.0.50","primary_name":"","secondary":"100.64.0.51"}' >/dev/null
	assert_never_open_after "$_s"
	assert_eq mode exit "$(st mode)"
	assert_eq secondary 100.64.0.51 "$(api config_get | jget config.secondary)"
}

test_api_config_set_edits_the_mode_name_and_the_blocked_subnets() {
	_api_setup
	_o=$(api config_set '{"mode_label":"Office VPN","allow_subnets4":"10.5.0.0/24 10.6.0.0/24"}')
	assert_eq ok true "$(printf '%s' "$_o" | jget ok)"
	assert_eq label "Office VPN" "$(printf '%s' "$_o" | jget config.mode_label)"
	assert_eq subnets "10.5.0.0/24 10.6.0.0/24" "$(printf '%s' "$_o" | jget config.params.allow_subnets4)"
	assert_eq status_label "Office VPN" "$(api status | jget status.mode_label)"
	_c=$(md5sum <"$TSEM_CONF")
	for _j in '{"allow_subnets4":"10.0.0.0/8"}' '{"allow_subnets4":"0.0.0.0/0"}' '{"allow_subnets4":"172.16.0.0/12"}' '{"allow_subnets4":"10.5.0.0/24;reboot"}' 		'{"allow_subnets4":"10.1.0.0/24 10.2.0.0/24 10.3.0.0/24 10.4.0.0/24 10.5.0.0/24 10.6.0.0/24 10.7.0.0/24 10.8.0.0/24 10.9.0.0/24"}' 		'{"allow_subnets4":"not-a-net"}' '{"mode_label":"evil label!"}' '{"mode_label":""}' '{"mode_label":"abcdefghijklmnopqrstuvwxyz"}'; do
		_o=$(api config_set "$_j")
		assert_eq "refused $_j" false "$(printf '%s' "$_o" | jget ok)"
		assert_eq "unchanged after $_j" "$_c" "$(md5sum <"$TSEM_CONF")"
	done
	_o=$(api config_set '{"allow_subnets4":""}')
	assert_eq cleared true "$(printf '%s' "$_o" | jget ok)"
	assert_eq none "" "$(api config_get | jget config.params.allow_subnets4)"
}

test_api_changing_the_blocked_subnets_while_protected_never_opens_the_guard() {
	_api_setup
	go_exit 8
	assert_eq state PRIMARY_ACTIVE "$(st state)"
	_s=$(ev_seq)
	_o=$(api config_set '{"allow_subnets4":"10.9.0.0/24"}')
	assert_eq ok true "$(printf '%s' "$_o" | jget ok)"
	assert_never_open_after "$_s"
	assert_eq mode exit "$(st mode)"
	assert_eq state PRIMARY_ACTIVE "$(st state)"
}

test_api_subnets_lists_advertised_and_allowed_networks_read_only() {
	_api_setup
	printf '10.5.0.0/24\n10.6.0.0/24\n10.0.0.0/8\n' >"$TSEM_MOCK_DIR/subnets"
	api config_set '{"allow_subnets4":"10.5.0.0/24 10.9.0.0/24"}' >/dev/null
	_o=$(api subnets)
	assert_eq ok true "$(printf '%s' "$_o" | jget ok)"
	assert_eq avail true "$(printf '%s' "$_o" | jget result.available)"
	assert_contains advertised '"cidr":"10.6.0.0/24","allowed":false,"present":true,"selectable":true' "$(tsem subnets --json)"
	assert_contains allowed '"cidr":"10.5.0.0/24","allowed":true,"present":true,"selectable":true' "$(tsem subnets --json)"
	assert_contains configured_only '"cidr":"10.9.0.0/24","allowed":true,"present":false,"selectable":true' "$(tsem subnets --json)"
	assert_contains blanket_not_selectable '"cidr":"10.0.0.0/8","allowed":false,"present":true,"selectable":false' "$(tsem subnets --json)"
	_c=$(md5sum <"$TSEM_CONF")
	api subnets >/dev/null
	assert_eq "reading changes nothing" "$_c" "$(md5sum <"$TSEM_CONF")"
}

test_api_nodes_lists_peers_with_role() {
	_api_setup
	printf 'alpha|%s|true|true|alpha\nlaptop|100.64.0.99|true|false|laptop\n' "$P1" >"$TSEM_MOCK_DIR/peers"
	_o=$(api nodes)
	assert_eq available true "$(printf '%s' "$_o" | jget result.available)"
	printf '%s' "$_o" | python3 -c 'import sys,json
n=json.load(sys.stdin)["result"]["nodes"]
assert n[0]["role"]=="primary" and n[0]["exit_option"] is True and n[1]["role"]=="none" and n[1]["exit_option"] is False, n' || fail "nodes wrong"
	mflag scan_fail
	assert_eq available false "$(api nodes | jget result.available)"
}

test_api_events_and_diag_are_valid_json() {
	_api_setup
	_o=$(api events)
	printf '%s' "$_o" | jvalid || fail "events not valid JSON"
	printf '%s' "$_o" | python3 -c 'import sys,json
e=json.load(sys.stdin)["events"]; assert len(e)==2 and "back\\slash" in e[1], e' || fail "event escaping wrong"
	api diag | jvalid || fail "diag not valid JSON"
}

test_api_concurrent_mode_changes_leave_a_consistent_state() {
	_api_setup
	_i=0
	while [ "$_i" -lt 6 ]; do
		if [ $((_i % 2)) -eq 0 ]; then api set_mode '{"mode":"exit","source":"gui"}' >/dev/null 2>&1 &
		else api set_mode '{"mode":"direct","confirm":true,"source":"ha"}' >/dev/null 2>&1 & fi
		_i=$((_i + 1))
	done
	wait
	assert_rc intent-valid 0 tsem intent-check
	_m=$(st mode)
	case $_m in exit | direct) ;; *) fail "mode is '$_m'" ;; esac
	# the last writer wins and the guard matches it. exit: the guard is 'blocked' until an exit node is proven and
	# 'exit' once the activation tick of the last writer has finished (a normal progression that depends only on
	# timing); the invariant is that it is never open.
	case $_m in
	exit) case $(guard) in blocked | exit) ;; *) fail "guard in exit must be blocked or exit, got '$(guard)'" ;; esac ;;
	direct) assert_eq guard open "$(guard)" ;;
	esac
	assert_eq leak false "$(st leak_risk)"
}

test_api_without_controller_is_a_clean_error() {
	_api_setup
	_o=$(printf '{}' | TSEM_BIN=$T/nope "$SH" "$ROOT/src/usr/libexec/rpcd/tsem" call status)
	assert_eq code backend "$(printf '%s' "$_o" | jget code)"
}

# ---- tsem-api-check (read-only security check run on the router)
_chk_stubs() { # unauth behaviour: refuse | read | write
	mkdir -p "$T/chk"
	cat >"$T/chk/curl" <<STUB
#!/bin/sh
case "\$*" in
*session*login*) echo '{"jsonrpc":"2.0","id":1,"result":[6]}' ;;
*'"status"'*) [ "\${CHK_MODE:-refuse}" = read ] && echo '{"jsonrpc":"2.0","id":1,"result":[0,{"ok":true,"status":{}}]}' || echo '{"jsonrpc":"2.0","id":1,"error":{"code":-32002,"message":"Access denied"}}' ;;
*config_set*) [ "\${CHK_MODE:-refuse}" = write ] && echo '{"jsonrpc":"2.0","id":1,"result":[0,{"ok":false,"code":"invalid_argument"}]}' || echo '{"jsonrpc":"2.0","id":1,"result":[6]}' ;;
esac
STUB
	printf '#!/bin/sh\necho set_mode\n' >"$T/chk/ubus"
	printf '#!/bin/sh\n[ "$1" = -q ] && shift\n[ "$2" = uhttpd.main.listen_http ] || [ "$1" = get ] && echo "0.0.0.0:8080"\n' >"$T/chk/uci"
	cat >"$T/chk/iptables" <<'STUB'
#!/bin/sh
case ${CHK_WAN:-none} in
nochain) exit 1 ;;
accept) echo "-N zone_wan_input"; echo "-A zone_wan_input -p tcp -m tcp --dport 8080 -j ACCEPT" ;;
*) echo "-N zone_wan_input"; echo "-A zone_wan_input -j input_wan_rule"; echo "-A zone_wan_input -j zone_wan_src_REJECT" ;;
esac
STUB
	chmod +x "$T/chk/"*
}
_chk() {
	PATH=$T/chk:$PATH TSEM_PLUGIN=$ROOT/src/usr/libexec/rpcd/tsem TSEM_ACL=$ROOT/src/usr/share/rpcd/acl.d/tsem.json "$SH" "$ROOT/src/usr/sbin/tsem-api-check" "$@"
}

test_api_check_passes_when_unauthenticated_access_is_refused() {
	_api_setup; _chk_stubs
	_o=$(_chk); _rc=$?
	assert_eq rc 0 "$_rc"
	assert_contains plugin "PASS plugin" "$_o"
	assert_contains unauth "PASS unauth-read" "$_o"
	assert_contains write "PASS unauth-write" "$_o"
	assert_contains wan "PASS wan-exposure" "$_o"
	assert_contains result "API_CHECK=ok" "$_o"
}

test_api_check_fails_on_unauthenticated_read_or_write_or_wan_accept() {
	_api_setup; _chk_stubs
	_o=$(CHK_MODE=read _chk); assert_eq read-rc 1 $?; assert_contains r "FAIL unauth-read" "$_o"
	_o=$(CHK_MODE=write _chk); assert_eq write-rc 1 $?; assert_contains w "FAIL unauth-write" "$_o"
	_o=$(CHK_WAN=accept _chk); assert_eq wan-rc 1 $?; assert_contains wan "FAIL wan-exposure" "$_o"
	assert_contains fail "API_CHECK=fail" "$_o"
}

test_api_check_reports_unverified_not_pass_without_endpoint_or_firewall() {
	_api_setup; _chk_stubs
	printf '#!/bin/sh\nexit 7\n' >"$T/chk/curl"
	_o=$(_chk)
	assert_contains endpoint "WARN http-endpoint" "$_o"
	case $_o in *"PASS unauth-read"*) fail "an unreachable endpoint must not be reported as a pass" ;; esac
	_chk_stubs
	_o=$(CHK_WAN=nochain _chk)
	assert_contains wan "UNVERIFIED wan-exposure" "$_o"
}

test_api_check_flags_a_wildcard_acl() {
	_api_setup; _chk_stubs
	cp "$ROOT/src/usr/share/rpcd/acl.d/tsem.json" "$T/acl.json"
	sed -i 's/"set_mode"/"*"/' "$T/acl.json"
	_o=$(PATH=$T/chk:$PATH TSEM_PLUGIN=$ROOT/src/usr/libexec/rpcd/tsem TSEM_ACL=$T/acl.json "$SH" "$ROOT/src/usr/sbin/tsem-api-check")
	assert_contains acl "FAIL acl" "$_o"
}

test_config_get_exposes_read_only_parameters_and_they_cannot_be_written() {
	_api_setup
	assert_eq interval 5 "$(api config_get | jget config.params.interval)"
	assert_eq failn 3 "$(api config_get | jget config.params.fail_n)"
	_o=$(api config_set '{"interval":"1","fail_n":"1"}')
	assert_eq refused false "$(printf '%s' "$_o" | jget ok)"
	assert_eq unchanged 5 "$(api config_get | jget config.params.interval)"
}

test_every_entry_point_works_without_a_path_from_its_caller() {
	# The web server bridge runs the plugin from io.popen WITHOUT a PATH; GNU timeout then cannot find tailscale
	# (seen on a GL-MT3000 as "tailscale status unavailable" on every GUI action). Each layer fixes the PATH itself.
	grep -qF 'PATH=\"${PATH:+$PATH:}/usr/sbin:/usr/bin:/sbin:/bin\" sh ' "$ROOT/src/usr/lib/oui-httpd/rpc/tsem" || fail "bridge must set PATH for the plugin"
	grep -q '^PATH=${PATH:+$PATH:}/usr/sbin:/usr/bin:/sbin:/bin; export PATH' "$ROOT/src/usr/libexec/rpcd/tsem" || fail "plugin must extend PATH"
	grep -q '^PATH=${PATH:+$PATH:}/usr/sbin:/usr/bin:/sbin:/bin; export PATH' "$ROOT/src/usr/sbin/tsem" || fail "controller must extend PATH"
	# and it really works with an empty environment
	_o=$(env -i TSEM_LIBDIR="$ROOT/src/usr/lib/tsem" "$SH" "$ROOT/src/usr/sbin/tsem" 2>&1); assert_contains usage "usage" "$_o"
}

test_api_egress_reads_the_public_address_sanitises_it_and_is_read_only() {
	_api_setup
	export TSEM_RUN_DIR=$T/run; mkdir -p "$TSEM_RUN_DIR"
	printf '#!/bin/sh\ncat <<J\n{\n  "YourFuckingIPAddress": "203.0.113.7",\n  "YourFuckingLocation": "Bonn, <b>NW</b>, Germany",\n  "YourFuckingHostname": "h-7.example.net",\n  "YourFuckingISP": "Example ISP \\\\"GmbH\\\\"",\n  "YourFuckingTorExit": false,\n  "YourFuckingCountry": "Germany",\n  "YourFuckingCountryCode": "DE"\n}\nJ\n' >"$T/curl-ok"
	chmod +x "$T/curl-ok"
	export TSEM_CURL=$T/curl-ok
	_o=$(api egress)
	assert_eq ok true "$(printf '%s' "$_o" | jget ok | tr 'A-Z' 'a-z')"
	assert_eq ip "203.0.113.7" "$(printf '%s' "$_o" | jget result.ip)"
	assert_eq cc "DE" "$(printf '%s' "$_o" | jget result.country_code)"
	# the answer is untrusted text: no markup characters survive
	case $_o in *'<'* | *'>'* | *'\\"GmbH'*) fail "unsanitised text in the reply: $_o" ;; esac
	assert_contains loc "Bonn" "$_o"
	# the GUI button asks with --refresh: within 5 s it is answered from the cache, later it asks again
	printf '#!/bin/sh\necho "{ \\"YourFuckingIPAddress\\": \\"198.51.100.9\\" }"\n' >"$T/curl-ok2"; chmod +x "$T/curl-ok2"
	export TSEM_CURL=$T/curl-ok2
	assert_eq cached "203.0.113.7" "$(api egress | jget result.ip)"
	assert_eq refreshed "198.51.100.9" "$(TSEM_NOW=$(( $(date +%s) + 10 )) "$SH" "$ROOT/src/usr/sbin/tsem" egress --json --refresh | jget ip)"
	# unreachable / garbage: ok=false, never a made-up address
	rm -f "$TSEM_RUN_DIR/egress"; printf '#!/bin/sh\necho "<html>nope</html>"\n' >"$T/curl-bad"; chmod +x "$T/curl-bad"; export TSEM_CURL=$T/curl-bad
	assert_eq failed false "$(api egress | jget result.ok | tr 'A-Z' 'a-z')"
	# the method exists in the read ACL only
	grep -q '"egress"' "$ROOT/src/usr/share/rpcd/acl.d/tsem.json" || fail "egress missing in the ACL"
	# 1.6.1: the router resolver is unreachable while protected (curl exit 6): the name is resolved through 127.0.0.1 and asked again
	rm -f "$TSEM_RUN_DIR/egress"
	printf '#!/bin/sh\ncase "$*" in *--resolve\\ myip.wtf:443:203.0.113.99*) echo "{ \\"YourFuckingIPAddress\\": \\"192.0.2.44\\" }" ;; *) exit 6 ;; esac\n' >"$T/curl-dns"; chmod +x "$T/curl-dns"
	printf '#!/bin/sh\nprintf "Server:    127.0.0.1\\nAddress 1: 127.0.0.1 localhost\\n\\nName:      myip.wtf\\nAddress 1: 203.0.113.99\\n"\n' >"$T/nslookup-ok"; chmod +x "$T/nslookup-ok"
	export TSEM_CURL=$T/curl-dns TSEM_NSLOOKUP=$T/nslookup-ok
	assert_eq via_local_resolver "192.0.2.44" "$(api egress | jget result.ip)"
	rm -f "$TSEM_RUN_DIR/egress"; printf '#!/bin/sh\nexit 1\n' >"$T/nslookup-bad"; chmod +x "$T/nslookup-bad"; export TSEM_NSLOOKUP=$T/nslookup-bad
	assert_eq no_resolution_no_address false "$(api egress | jget result.ok | tr 'A-Z' 'a-z')"
	unset TSEM_CURL TSEM_RUN_DIR TSEM_NSLOOKUP
}

test_api_egress_exit_path_is_asked_through_the_tunnel_interface_and_kept_apart() {
	_api_setup
	export TSEM_RUN_DIR=$T/run TSEM_STATE_DIR=$T/state; mkdir -p "$TSEM_RUN_DIR" "$TSEM_STATE_DIR"
	# a stand-in curl that answers per interface and records how it was called
	printf '#!/bin/sh\necho "$*" >>"%s/curl.args"\ncase "$*" in *--interface\\ tailscale0*) echo "{ \\"YourFuckingIPAddress\\": \\"185.0.2.50\\", \\"YourFuckingCountryCode\\": \\"DE\\" }" ;; *) echo "{ \\"YourFuckingIPAddress\\": \\"203.0.113.7\\", \\"YourFuckingCountryCode\\": \\"ID\\" }" ;; esac\n' "$T" >"$T/curl-path"
	chmod +x "$T/curl-path"; export TSEM_CURL=$T/curl-path
	rm -f "$TSEM_MOCK_DIR/exit"
	# no exit node in use: nothing is asked, and the reason says so
	_o=$(api egress '{"path":"exit"}')
	assert_eq noexit_ok false "$(printf '%s' "$_o" | jget result.ok)"
	assert_eq noexit_reason no-exit "$(printf '%s' "$_o" | jget result.reason)"
	[ ! -s "$T/curl.args" ] || fail "an exit-path request without an exit node must not ask the Internet"
	# an exit node is in use: the exit path is asked through tailscale0, the direct path plainly
	printf '%s\n' "$P1" >"$TSEM_MOCK_DIR/exit"
	_o=$(api egress '{"path":"exit"}')
	assert_eq exit_ip 185.0.2.50 "$(printf '%s' "$_o" | jget result.ip)"
	assert_eq exit_path exit "$(printf '%s' "$_o" | jget result.path)"
	_o=$(api egress)
	assert_eq direct_ip 203.0.113.7 "$(printf '%s' "$_o" | jget result.ip)"
	assert_eq direct_path direct "$(printf '%s' "$_o" | jget result.path)"
	assert_eq one_interface_call 1 "$(grep -c -- '--interface tailscale0' "$T/curl.args")"
	assert_eq two_calls 2 "$(wc -l <"$T/curl.args" | tr -d ' ')"
	# the two answers are cached apart: asking again for the exit path does not return the direct address
	assert_eq exit_cached 185.0.2.50 "$(api egress '{"path":"exit"}' | jget result.ip)"
	# any value other than "exit" means the direct path (no way to smuggle an option through)
	assert_eq other_value_is_direct 203.0.113.7 "$(api egress '{"path":"--interface eth0"}' | jget result.ip)"
	# the exit measurement must never overwrite the baseline of the leak test (the router's own direct address)
	[ ! -e "$TSEM_STATE_DIR/egress_direct" ] || [ "$(cat "$TSEM_STATE_DIR/egress_direct")" != 185.0.2.50 ] || fail "exit address written as the direct baseline"
	rm -f "$TSEM_MOCK_DIR/exit"
	unset TSEM_CURL TSEM_RUN_DIR TSEM_STATE_DIR
}

_api_notify_setup() {
	_api_setup
	printf '#!/bin/sh\nexec "%s" "%s/src/usr/sbin/tsem-notify" "$@"\n' "$SH" "$ROOT" >"$T/bin/tsem-notify"; chmod +x "$T/bin/tsem-notify"
	export TSEM_NOTIFY_BIN=$T/bin/tsem-notify TSEM_NOTIFY_CONF=$T/notify.conf TSEM_NOTIFY_TOKEN=$T/notify.token TSEM_NOTIFY_TOKEN2=$T/notify.token2
	export TSEM_RUN_DIR=$T/run TSEM_CURL=$T/bin/curl TSEM_SYSLOG=0
	mkdir -p "$T/run"
	printf '#!/bin/sh\nprintf "%%s\n" "$*" >>"%s/curl.args"\nexit 0\n' "$T" >"$T/bin/curl"; chmod +x "$T/bin/curl"
}

test_api_notify_set_saves_server_topic_and_tokens_and_never_returns_them() {
	_api_notify_setup
	_r=$(api notify_set '{"server":"https://ntfy.example","topic":"very-secret-topic","fallback_server":"http://192.0.2.10:8098","token":"tk_main123","fallback_token":"tk_lan456","name":"r7"}')
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	assert_eq server ntfy.example "$(printf '%s' "$_r" | jget notify.server)"
	assert_eq fallback 192.0.2.10:8098 "$(printf '%s' "$_r" | jget notify.fallback_server)"
	assert_eq token true "$(printf '%s' "$_r" | jget notify.token)"
	assert_eq fbtoken true "$(printf '%s' "$_r" | jget notify.fallback_token)"
	case $_r in *very-secret-topic* | *tk_main123* | *tk_lan456*) fail "the reply must never contain the topic or a token" ;; esac
	assert_contains topic-in-file "NOTIFY_URL=https://ntfy.example/very-secret-topic" "$(cat "$T/notify.conf")"
	assert_eq tokenfile "tk_main123" "$(cat "$T/notify.token")"
	assert_eq mode 600 "$(stat -c %a "$T/notify.token" 2>/dev/null || stat -f %Lp "$T/notify.token")"
	_g=$(api notify_get)
	assert_eq get-server ntfy.example "$(printf '%s' "$_g" | jget notify.server)"
	case $_g in *very-secret-topic* | *tk_main123*) fail "notify_get must never contain the topic or a token" ;; esac
}

test_api_notify_set_keeps_an_existing_token_when_none_is_sent() {
	_api_notify_setup
	api notify_set '{"server":"https://ntfy.example","topic":"t1","token":"tk_keep1"}' >/dev/null
	_r=$(api notify_set '{"server":"https://other.example","topic":"t2"}')
	assert_eq server other.example "$(printf '%s' "$_r" | jget notify.server)"
	assert_eq token-kept true "$(printf '%s' "$_r" | jget notify.token)"
	assert_eq content "tk_keep1" "$(cat "$T/notify.token")"
}

test_api_notify_set_public_and_bad_input() {
	_api_notify_setup
	# a fresh router has no topic to carry over: a server alone is not enough
	assert_eq no-topic false "$(api notify_set '{"server":"https://x.example"}' | jget ok)"
	_r=$(api notify_set '{"public":true}')
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	assert_eq host ntfy.sh "$(printf '%s' "$_r" | jget notify.server)"
	case $(sed -n 's/^NOTIFY_URL=//p' "$T/notify.conf") in https://ntfy.sh/tsem-*) ;; *) fail "public must use ntfy.sh with a random topic" ;; esac
	_before=$(cat "$T/notify.conf")
	for _j in '{}' '{"server":"ftp://x/y","topic":"t"}' '{"server":"https://x.example","topic":"a/b"}' '{"server":"https://x.example","topic":"t","token":"a;b"}' '{"server":"https://x.example","topic":"t","events":"X;Y"}'; do
		_e=$(api notify_set "$_j")
		assert_eq "refused $_j" false "$(printf '%s' "$_e" | jget ok)"
		assert_eq "code $_j" invalid_argument "$(printf '%s' "$_e" | jget code)"
		assert_eq "config untouched after $_j" "$_before" "$(cat "$T/notify.conf")"
	done
}

test_api_notify_get_without_config_and_notify_test() {
	_api_notify_setup
	assert_eq none false "$(api notify_get | jget notify.configured)"
	assert_eq refused false "$(api notify_test | jget ok)"
	api notify_set '{"server":"https://ntfy.example","topic":"t1"}' >/dev/null
	_t=$(api notify_test)
	assert_eq sent true "$(printf '%s' "$_t" | jget ok)"
	case $_t in *t1*) ;; esac
	assert_contains url "https://ntfy.example/t1" "$(cat "$T/curl.args")"
}

test_api_notify_set_keeps_topic_name_events_and_the_backup_server_when_the_form_leaves_them_empty() {
	_api_notify_setup
	printf 'NOTIFY_TYPE=ntfy\nNOTIFY_URL=https://ntfy.example/keep-this-topic\nNOTIFY_URL_FALLBACK=http://192.0.2.10:8098/keep-this-topic\nNOTIFY_NAME=router9\nNOTIFY_EVENTS="failover blocked recovered exit direct error"\n' >"$T/notify.conf"
	# only a token is sent, as when the user pastes a new token into the form
	_r=$(api notify_set '{"token":"tk_new789"}')
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	_c=$(cat "$T/notify.conf")
	assert_contains url "NOTIFY_URL=https://ntfy.example/keep-this-topic" "$_c"
	assert_contains fb "NOTIFY_URL_FALLBACK=http://192.0.2.10:8098/keep-this-topic" "$_c"
	assert_contains name "NOTIFY_NAME=router9" "$_c"
	assert_contains events 'NOTIFY_EVENTS="failover blocked recovered exit direct error"' "$_c"
	assert_contains tokfile "NOTIFY_TOKEN_FILE=$T/notify.token" "$_c"
	# the backup server can be removed on purpose
	_r=$(api notify_set '{"clear_fallback":true}')
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	case $(cat "$T/notify.conf") in *NOTIFY_URL_FALLBACK*) fail "the backup server must be gone" ;; esac
	assert_contains url-still "NOTIFY_URL=https://ntfy.example/keep-this-topic" "$(cat "$T/notify.conf")"
}

test_api_set_mode_direct_with_a_duration_starts_the_timer_and_bad_ones_are_refused() {
	_api_setup
	_r=$(api set_mode '{"mode":"direct","confirm":true,"duration":"30m"}')
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	_u=$(printf '%s' "$_r" | jget status.direct_until)
	[ "$_u" -gt 0 ] || fail "the reply must show the timer (direct_until), got $_u"
	assert_eq return exit "$(printf '%s' "$_r" | jget status.direct_return)"
	for _j in '{"mode":"direct","confirm":true,"duration":"0"}' '{"mode":"direct","confirm":true,"duration":"abc"}' '{"mode":"direct","confirm":true,"duration":"25h"}' \
		'{"mode":"exit","duration":"30m"}' '{"mode":"direct","confirm":true,"duration":"5;reboot"}'; do
		assert_eq "refused $_j" false "$(api set_mode "$_j" | jget ok)"
	done
	# DIRECT again without a duration removes the timer
	_r=$(api set_mode '{"mode":"direct","confirm":true}')
	assert_eq removed 0 "$(printf '%s' "$_r" | jget status.direct_until)"
}

test_api_leaktest_returns_the_result_object_even_when_the_test_fails() {
	_api_setup
	# no valid mode in this fixture: the test FAILs, and the API still hands over the result
	_r=$(api leaktest)
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	assert_eq result fail "$(printf '%s' "$_r" | jget result.result)"
	assert_contains scope router "$(printf '%s' "$_r" | jget result.scope)"
}

test_api_report_returns_the_numbers_for_the_period() {
	_api_setup
	_t=$TSEM_NOW
	printf '%s\n' "$((_t - 100000))|BOOT" "$((_t - 100000))|PRIMARY_ACTIVE" "$((_t - 1000))|BLOCKED" >"$TSEM_STATE_DIR/history"
	_r=$(api report '{"days":3}')
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	assert_eq days 3 "$(printf '%s' "$_r" | jget result.days)"
	assert_eq exit 99000 "$(printf '%s' "$_r" | jget result.seconds.exit)"
	assert_eq blocked 1000 "$(printf '%s' "$_r" | jget result.seconds.blocked)"
	assert_eq refused false "$(api report '{"days":500}' | jget ok)"
	assert_eq refused2 false "$(api report '{"days":"x;y"}' | jget ok)"
}

test_api_profiles_list_and_use() {
	_api_setup
	tsem config set TSEM_NODES="$P1 $P2" TSEM_NODE_NAMES="de-a de-b" TSEM_MODE_LABEL=Germany >/dev/null 2>&1
	tsem profile save home >/dev/null 2>&1
	tsem config set TSEM_NODES="100.64.0.20" TSEM_NODE_NAMES="id-a" TSEM_MODE_LABEL=Indonesia >/dev/null 2>&1
	tsem profile save travel >/dev/null 2>&1
	_r=$(api profile_list)
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	assert_eq active travel "$(printf '%s' "$_r" | jget result.active)"
	assert_eq max 8 "$(printf '%s' "$_r" | jget result.max)"
	_u=$(api profile_use '{"name":"home"}')
	assert_eq ok true "$(printf '%s' "$_u" | jget ok)"
	assert_eq now home "$(api profile_list | jget result.active)"
	assert_eq label Germany "$(tsem config get --json | jget mode_label)"
}

test_api_profile_use_validates_the_name_and_reports_a_refusal() {
	_api_setup
	tsem config set TSEM_NODES="$P1" TSEM_NODE_NAMES="de-a" >/dev/null 2>&1
	tsem profile save home >/dev/null 2>&1
	for _n in '' '-x' 'a b' 'x;y' '$(id)' 'abcdefghijklmnopqrstu'; do
		assert_eq "bad:$_n" false "$(api profile_use "{\"name\":\"$_n\"}" | jget ok)"
	done
	assert_eq unknown false "$(api profile_use '{"name":"nope"}' | jget ok)"
}

test_api_serve_set_needs_confirmation_and_reports_the_state() {
	_api_setup
	tsem set direct --no-wait >/dev/null 2>&1; tk 2
	assert_eq noconf false "$(api serve_set '{"enable":true}' | jget ok)"
	assert_eq nothing off "$(tsem status --json | jget serve)"
	_r=$(api serve_set '{"enable":true,"confirm":true}')
	assert_eq on true "$(printf '%s' "$_r" | jget ok)"
	assert_eq status on "$(printf '%s' "$_r" | jget status.serve)"
	_r=$(api serve_set '{"enable":false}')
	assert_eq off true "$(printf '%s' "$_r" | jget ok)"
	assert_eq status off "$(printf '%s' "$_r" | jget status.serve)"
	assert_eq bad false "$(api serve_set '{"enable":"maybe"}' | jget ok)"
}

test_api_profile_save_and_delete() {
	_api_setup
	tsem config set TSEM_NODES="$P1 $P2" TSEM_NODE_NAMES="de-a de-b" TSEM_MODE_LABEL=Germany >/dev/null 2>&1
	assert_eq save true "$(api profile_save '{"name":"home"}' | jget ok)"
	assert_eq listed home "$(api profile_list | jget result.active)"
	for _n in '' '-x' 'a b' 'x;y' 'abcdefghijklmnopqrstu'; do
		assert_eq "bad:$_n" false "$(api profile_save "{\"name\":\"$_n\"}" | jget ok)"
	done
	assert_eq del true "$(api profile_delete '{"name":"home"}' | jget ok)"
	assert_eq gone "" "$(api profile_list | jget result.active)"
	assert_eq unknown false "$(api profile_delete '{"name":"nope"}' | jget ok)"
}

test_api_devices_lists_the_network_and_marks_the_split_list() {
	_api_setup
	printf '1790000000 aa:bb:cc:00:00:01 10.20.0.50 phone-chris 01:aa\n1790000001 AA:BB:CC:00:00:02 10.20.0.51 * 01:bb\n' >"$T/leases"
	printf 'IP address       HW type     Flags       HW address            Mask     Device\n10.20.0.50       0x1         0x2         aa:bb:cc:00:00:01     *        br-lan\n10.20.0.99       0x1         0x2         aa:bb:cc:00:00:99     *        br-lan\n10.20.0.77       0x1         0x0         aa:bb:cc:00:00:77     *        br-lan\n192.168.1.1      0x1         0x2         aa:bb:cc:00:00:88     *        apclix0\n' >"$T/arp"
	export TSEM_DHCP_LEASES="$T/leases" TSEM_ARP_FILE="$T/arp"
	tsem device add aa:bb:cc:00:00:02 >/dev/null 2>&1
	tsem device add aa:bb:cc:00:00:55 >/dev/null 2>&1
	_r=$(api devices)
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	assert_eq max 16 "$(printf '%s' "$_r" | jget result.max)"
	_d=$(printf '%s' "$_r" | jget result.devices)
	assert_contains lease "'mac': 'aa:bb:cc:00:00:01', 'name': 'phone-chris', 'label': '', 'ip': '10.20.0.50', 'online': True, 'listed': False, 'denied': False" "$_d"
	assert_contains listed "'mac': 'aa:bb:cc:00:00:02', 'name': '', 'label': '', 'ip': '10.20.0.51', 'online': False, 'listed': True, 'denied': False" "$_d"
	assert_contains arp_only "'mac': 'aa:bb:cc:00:00:99', 'name': '', 'label': '', 'ip': '10.20.0.99', 'online': True, 'listed': False, 'denied': False" "$_d"
	assert_contains unseen_listed "'mac': 'aa:bb:cc:00:00:55', 'name': '', 'label': '', 'ip': '', 'online': False, 'listed': True, 'denied': False" "$_d"
	case $_d in *aa:bb:cc:00:00:88*) fail "a neighbour of the uplink side must not be listed" ;; esac
	case $_d in *aa:bb:cc:00:00:77*) fail "an incomplete neighbour entry (flags 0x0) must not be listed" ;; esac
	unset TSEM_DHCP_LEASES TSEM_ARP_FILE
}

test_api_devices_names_come_from_the_client_list_and_static_hosts_when_no_lease_exists() {
	# 1.7.2: after a reboot the lease file (RAM) is empty; the names the router keeps in /etc/config must still show
	_api_setup
	: >"$T/leases"
	printf 'IP address       HW type     Flags       HW address            Mask     Device\n10.20.0.60       0x1         0x2         aa:bb:cc:00:01:01     *        br-lan\n10.20.0.61       0x1         0x2         aa:bb:cc:00:01:02     *        br-lan\n10.20.0.62       0x1         0x2         aa:bb:cc:00:01:03     *        br-lan\n10.20.0.63       0x1         0x2         aa:bb:cc:00:01:04     *        br-lan\n' >"$T/arp"
	printf "config client\n\toption mac 'AA:BB:CC:00:01:01'\n\toption class 'camera'\n\toption alias 'Back Door PT2'\n\nconfig client\n\toption alias 'Lanna'\\\\''s Mac'\n\toption mac 'aa:bb:cc:00:01:02'\n" >"$T/glc"
	printf "config host\n\toption mac 'AA:BB:CC:00:01:03'\n\toption ip '10.20.0.63'\n\toption tag 'Outlets Bed'\n\nconfig host\n\toption name 'ha-static'\n\toption tag 'ignored-tag'\n\toption mac 'AA:BB:CC:00:01:01'\n" >"$T/dhc"
	export TSEM_DHCP_LEASES="$T/leases" TSEM_ARP_FILE="$T/arp" TSEM_GLCLIENT_FILE="$T/glc" TSEM_DHCP_CONFIG="$T/dhc"
	_d=$(api devices | jget result.devices)
	assert_contains alias "'mac': 'aa:bb:cc:00:01:01', 'name': '', 'label': 'Back Door PT2'" "$_d"
	assert_contains alias_with_apostrophe "'mac': 'aa:bb:cc:00:01:02', 'name': '', 'label': \"Lanna's Mac\"" "$_d"
	assert_contains static_host_tag "'mac': 'aa:bb:cc:00:01:03', 'name': '', 'label': 'Outlets Bed'" "$_d"
	assert_contains none "'mac': 'aa:bb:cc:00:01:04', 'name': '', 'label': ''" "$_d"
	# an own name (devices.conf) wins over the router's names
	tsem device name aa:bb:cc:00:01:01 "My Camera" >/dev/null 2>&1
	_d=$(api devices | jget result.devices)
	assert_contains own_name_wins "'mac': 'aa:bb:cc:00:01:01', 'name': '', 'label': 'My Camera'" "$_d"
	unset TSEM_DHCP_LEASES TSEM_ARP_FILE TSEM_GLCLIENT_FILE TSEM_DHCP_CONFIG
}

test_api_devices_without_any_source_is_an_empty_list() {
	_api_setup
	export TSEM_DHCP_LEASES="$T/none" TSEM_ARP_FILE="$T/none2"
	_r=$(api devices)
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	assert_eq empty "[]" "$(printf '%s' "$_r" | jget result.devices)"
	unset TSEM_DHCP_LEASES TSEM_ARP_FILE
}

test_api_device_set_adds_and_removes_and_validates() {
	_api_setup
	assert_eq add true "$(api device_set '{"mac":"AA:BB:CC:00:00:01","enable":true}' | jget ok)"
	assert_eq listed aa:bb:cc:00:00:01 "$(tsem device list)"
	assert_eq remove true "$(api device_set '{"mac":"aa:bb:cc:00:00:01","enable":false}' | jget ok)"
	assert_eq gone "" "$(tsem device list)"
	for _m in '' 'zz:bb:cc:00:00:01' 'aa:bb' 'aa:bb:cc:00:00:01;id' '01:00:5e:00:00:01'; do
		assert_eq "bad:$_m" false "$(api device_set "{\"mac\":\"$_m\",\"enable\":true}" | jget ok)"
	done
	assert_eq noenable false "$(api device_set '{"mac":"aa:bb:cc:00:00:01"}' | jget ok)"
}

test_api_deny_set_adds_and_removes_and_validates() {
	_api_setup
	assert_eq add true "$(api deny_set '{"mac":"AA:BB:CC:00:00:01","enable":true}' | jget ok)"
	assert_eq listed aa:bb:cc:00:00:01 "$(tsem deny list)"
	assert_eq split_list_untouched "" "$(tsem device list)"
	assert_eq remove true "$(api deny_set '{"mac":"aa:bb:cc:00:00:01","enable":false}' | jget ok)"
	assert_eq gone "" "$(tsem deny list)"
	for _m in '' 'zz:bb:cc:00:00:01' 'aa:bb' 'aa:bb:cc:00:00:01;id' '01:00:5e:00:00:01'; do
		assert_eq "bad:$_m" false "$(api deny_set "{\"mac\":\"$_m\",\"enable\":true}" | jget ok)"
	done
	assert_eq noenable false "$(api deny_set '{"mac":"aa:bb:cc:00:00:01"}' | jget ok)"
}

test_api_devices_marks_the_deny_list_independent_of_the_split_list() {
	_api_setup
	printf '1790000000 aa:bb:cc:00:00:01 10.20.0.50 cam-garden 01:aa\n' >"$T/leases"
	: >"$T/arp"
	export TSEM_DHCP_LEASES="$T/leases" TSEM_ARP_FILE="$T/arp"
	tsem deny add aa:bb:cc:00:00:01 >/dev/null 2>&1
	tsem deny add aa:bb:cc:00:00:66 >/dev/null 2>&1
	tsem device add aa:bb:cc:00:00:02 >/dev/null 2>&1
	_d=$(api devices | jget result.devices)
	assert_contains denied_seen "'mac': 'aa:bb:cc:00:00:01', 'name': 'cam-garden', 'label': '', 'ip': '10.20.0.50', 'online': False, 'listed': False, 'denied': True" "$_d"
	assert_contains denied_unseen "'mac': 'aa:bb:cc:00:00:66', 'name': '', 'label': '', 'ip': '', 'online': False, 'listed': False, 'denied': True" "$_d"
	assert_contains split_only "'mac': 'aa:bb:cc:00:00:02', 'name': '', 'label': '', 'ip': '', 'online': False, 'listed': True, 'denied': False" "$_d"
	unset TSEM_DHCP_LEASES TSEM_ARP_FILE
}

test_api_set_mode_accepts_split() {
	_api_setup
	_r=$(api set_mode '{"mode":"split","source":"gui"}')
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	assert_eq mode split "$(printf '%s' "$_r" | jget status.mode)"
	assert_eq scope split "$(printf '%s' "$_r" | jget status.scope)"
}

test_api_device_name_sets_shows_and_clears_a_label() {
	_api_setup
	printf '1790000000 aa:bb:cc:00:00:01 10.20.0.50 phone-chris 01:aa\n' >"$T/leases"
	printf 'IP address       HW type     Flags       HW address            Mask     Device\n' >"$T/arp"
	_dvf=$(dirname "$TSEM_CONF")/devices.conf
	export TSEM_DHCP_LEASES="$T/leases" TSEM_ARP_FILE="$T/arp" TSEM_DEVICES_FILE="$_dvf"
	_r=$(api device_name '{"mac":"aa:bb:cc:00:00:01","name":"Büro Notebook"}')
	assert_eq ok true "$(printf '%s' "$_r" | jget ok)"
	_d=$(api devices | jget result.devices)
	assert_contains label "'name': 'phone-chris', 'label': 'Büro Notebook'" "$_d"
	# the DHCP name stays, the label is the user's own and survives a leases change
	printf '' >"$T/leases"
	tsem device add aa:bb:cc:00:00:01 >/dev/null 2>&1
	assert_contains label-kept "'label': 'Büro Notebook'" "$(api devices | jget result.devices)"
	_r=$(api device_name '{"mac":"aa:bb:cc:00:00:01","name":""}')
	assert_eq cleared true "$(printf '%s' "$_r" | jget ok)"
	assert_contains gone "'label': ''" "$(api devices | jget result.devices)"
	for _b in 'a"b' 'a=b' 'a|b' 'a$b'; do
		_r=$(api device_name "{\"mac\":\"aa:bb:cc:00:00:01\",\"name\":\"$_b\"}" 2>/dev/null)
		assert_eq "refused $_b" false "$(printf '%s' "$_r" | jget ok 2>/dev/null || echo false)"
	done
	_r=$(api device_name '{"mac":"zz:bb","name":"x"}')
	assert_eq badmac false "$(printf '%s' "$_r" | jget ok)"
	unset TSEM_DHCP_LEASES TSEM_ARP_FILE TSEM_DEVICES_FILE
}

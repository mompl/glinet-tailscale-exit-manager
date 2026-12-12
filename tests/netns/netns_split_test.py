#!/usr/bin/env python3
"""Packet-path tests for the split mode (IPv4) in Linux network namespaces.

Topology: like netns_test.py, but the LAN is a real bridge (br-lan) with TWO clients on it:

   client C (listed in TSEM_SPLIT_MACS) --+
                                          +--br-lan--- ROUTER R ---apclix0--- W ("WAN" answers)
   client D (not listed)  ----------------+                |
                                                       tailscale0 ---- X ("TUN" answers)

Split mode: C must use the tunnel (answer "TUN", never "WAN"), D and the router itself stay direct (answer "WAN").
R runs the REAL tsem scripts with the REAL iptables and ip-rule backend (the mini ip of this directory, which knows fwmark rules).
The bridge itself is built with the real `ip`: without it these tests are skipped (a failure with TSEM_STRICT=1).
"""
import os
import pickle
import shutil
import sys
import time
import traceback

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import netns_test as nt  # noqa: E402
from netns_test import INTERNET, NET, NS, Env, Fail, LeakMonitor, P1, check, held_tcp, tcp_probe, udp_probe  # noqa: E402

M_C = "aa:bb:cc:00:00:01"
M_D = "aa:bb:cc:00:00:02"
REAL_IP = shutil.which("ip", path="/usr/sbin:/sbin:/usr/bin:/bin")


class SplitEnv(Env):
    def __init__(self, macs=M_C):
        super().__init__()
        # the list lives in the configuration file (an environment variable would win over it and `tsem device` could not change it)
        with open(self.env["TSEM_CONF"], "w") as fh:
            fh.write('TSEM_SPLIT_MACS="%s"' % macs + chr(10))
        R, C = self.R, self.C
        self.D = NS("D")
        D = self.D
        ip = REAL_IP
        D.run([ip, "link", "set", "lo", "up"])
        R.run([ip, "link", "del", "br-lan"])  # the single veth of the base topology (its peer in C goes with it)
        R.run([ip, "link", "add", "br-lan", "type", "bridge"])
        R.run([ip, "addr", "add", "10.20.0.1/24", "dev", "br-lan"])
        R.run([ip, "link", "set", "br-lan", "up"])
        R.run("echo 0 > /proc/sys/net/ipv4/conf/br-lan/rp_filter")
        for peer, ns, addr, mac, port in (("lanc", C, "10.20.0.50/24", M_C, "pc"), ("land", D, "10.20.0.51/24", M_D, "pd")):
            R.run([ip, "link", "add", port, "type", "veth", "peer", "name", peer])
            R.run([ip, "link", "set", peer, "netns", str(ns.pid)])
            R.run([ip, "link", "set", port, "master", "br-lan"])
            R.run([ip, "link", "set", port, "up"])
            ns.run([ip, "link", "set", peer, "address", mac])
            ns.run([ip, "link", "set", peer, "up"])
            ns.run([ip, "addr", "add", addr, "dev", peer])
            ns.run([ip, "route", "add", "default", "via", "10.20.0.1"])

    def go_split(self, maxticks=14):
        self.tsem("set", "split", "--no-wait", "--source", "test")
        for _ in range(maxticks):
            if self.status()["state"] in ("PRIMARY_ACTIVE", "SECONDARY_ACTIVE"):
                return
            self.tick()
        raise Fail("did not become active: " + str(self.status()))

    def d(self, proto="udp", dst=INTERNET, port=9000):
        if proto == "udp":
            return self.D.call(udp_probe, dst, port, 0.5)
        return self.D.call(tcp_probe, dst, port)

    def rules(self):
        """ip rules without the ones tailscaled owns (its fwmark 0x80000 rule)"""
        return "".join(l + chr(10) for l in self.ip(self.R, "rule", "show").stdout.splitlines() if "0x80000" not in l)

    def close(self):
        self.D.kill()
        super().close()


def s_split_listed_device_uses_the_tunnel_everybody_else_is_direct(e):
    e.go_split()
    st = e.status()
    check(st["state"] == "PRIMARY_ACTIVE" and st["guard"] == "exit" and st["leak_risk"] == "false" and st["scope"] == "split", str(st))
    check(e.client("udp") == "TUN" and e.client("tcp") == "TUN", "the listed device must use the tunnel")
    check(e.d("udp") == "WAN" and e.d("tcp") == "WAN", "an unlisted device must stay direct")
    check(e.r_udp() == "WAN", "the router itself must stay direct in split mode")
    check(e.client("udp", "10.20.0.1", 9001) == "ROUTER" and e.d("udp", "10.20.0.1", 9001) == "ROUTER", "management access must stay for both")
    check(e.d("udp", P1) == "TUN" and e.client("udp", P1) == "TUN", "the tailnet is reachable for everybody")


def s_split_with_the_tunnel_gone_only_the_listed_device_is_stopped(e):
    e.go_split()
    e.ip(e.R, "route", "del", "default", "table", "52")
    check(e.client("udp") is None and e.client("tcp") is None, "the listed device must not leak when the tunnel route is gone")
    check(e.d("udp") == "WAN" and e.d("tcp") == "WAN", "the other device must be unaffected")
    for _ in range(14):
        e.tick()
    st = e.status()
    check(st["guard"] in ("exit", "blocked") and st["leak_risk"] == "false" and st["mode"] == "split", str(st))
    check(e.client("udp") is None and e.client("tcp") is None, "still stopped after the controller reacted")
    check(e.d("udp") == "WAN", "the other device is still direct")


def s_split_blocked_when_no_node_works_listed_device_stopped_others_direct(e):
    e.flag("ping_all_down")
    e.tsem("set", "split", "--no-wait", "--source", "test")
    for _ in range(6):
        e.tick()
    st = e.status()
    check(st["state"] == "BLOCKED" and st["guard"] == "blocked" and st["scope"] == "split", str(st))
    check(e.client("udp") is None and e.client("tcp") is None, "BLOCKED: the listed device must have no way out")
    check(e.d("udp") == "WAN" and e.d("tcp") == "WAN", "BLOCKED in split mode must not stop the other devices")
    check(e.r_udp() == "WAN", "nor the router itself")


def s_split_transitions_never_leak_the_listed_device(e):
    e.tsem("device", "remove", M_C, check_rc=True)
    e.tsem("set", "direct", "--no-wait", check_rc=True)
    check(e.client() == "WAN", "precondition: DIRECT with an empty list is open")
    m = LeakMonitor(e)
    m.start()
    time.sleep(0.2)
    e.tsem("device", "add", M_C, check_rc=True)  # DIRECT closes the device at once
    t0 = time.monotonic()
    e.tsem("set", "split", "--no-wait", "--source", "hw", check_rc=True)
    for _ in range(14):
        e.tick()
        if e.status()["state"] == "PRIMARY_ACTIVE":
            break
    time.sleep(0.2)
    e.go_exit()      # split -> exit mode
    time.sleep(0.2)
    e.go_split()       # exit mode -> split
    time.sleep(0.2)
    m.stop = True
    m.join()
    check(not m.leaks_since(t0), "WAN leak of the listed device during the mode changes: %r" % m.leaks_since(t0)[:3])
    check(m.seen("TUN"), "the tunnel never became usable")


def s_split_an_empty_list_protects_nobody(e):
    with open(e.env["TSEM_CONF"], "w") as fh:
        fh.write('TSEM_SPLIT_MACS=""' + chr(10))
    e.go_split()
    st = e.status()
    check(st["state"] == "PRIMARY_ACTIVE" and st["scope"] == "split" and st["leak_risk"] == "false", str(st))
    check(e.client("udp") == "WAN" and e.d("udp") == "WAN", "an empty list must never mean everybody")


def s_split_the_dns_of_the_listed_device_goes_through_the_tunnel(e):
    e.go_split()
    check(e.client("udp", INTERNET, 53) == "DNS-TUN", "the listed device must resolve through the tunnel")
    check(e.d("udp", INTERNET, 53) == "DNS-WAN", "an unlisted device keeps its own resolver path")


def s_split_back_to_direct_leaves_no_rule_behind(e):
    e.go_split()
    e.tsem("device", "remove", M_C, check_rc=True)  # an empty list: DIRECT is the plain "protection off"
    e.tsem("set", "direct", "--no-wait", check_rc=True)
    e.tick()
    check("fwmark" not in e.rules(), "split ip rules must be gone: " + e.rules())
    check("-j MARK" not in e.iptc("-t", "mangle", "-S", "TSEM_MARK"), "the mark rules must be gone")
    st = e.status()
    check(st["guard"] == "open" and st["leak_risk"] == "false" and st["scope"] == "all", str(st))
    check(e.client() == "WAN" and e.d() == "WAN", "everybody is direct again")


def s_split_to_the_exit_mode_protects_everybody_and_removes_the_split_rules(e):
    e.go_split()
    e.go_exit()
    check("fwmark" not in e.rules(), "no split rule may remain: " + e.rules())
    check("-j MARK" not in e.iptc("-t", "mangle", "-S", "TSEM_MARK"), "no mark rule may remain")
    check(e.client() == "TUN" and e.d() == "TUN", "in the exit mode every device uses the tunnel")
    st = e.status()
    check(st["scope"] == "all" and st["guard"] == "exit" and st["leak_risk"] == "false", str(st))


def s_split_an_established_connection_does_not_bypass(e):
    e.tsem("device", "remove", M_C, check_rc=True)
    e.tsem("set", "direct", "--no-wait", check_rc=True)
    ctl_r, ctl_w = os.pipe()
    res_r, res_w = os.pipe()
    e.C.spawn(held_tcp, INTERNET, ctl_r, res_w)
    kind, first = pickle.loads(os.read(res_r, 4096))
    check(first == "WAN", "the flow must start on the WAN path, got %r" % (first,))
    e.tsem("device", "add", M_C, check_rc=True)
    e.tsem("set", "split", "--no-wait", check_rc=True)
    os.write(ctl_w, b"g")
    kind, second = pickle.loads(os.read(res_r, 4096))
    check(second is None, "an ESTABLISHED flow of the listed device kept working through the WAN: %r" % (second,))


def s_split_adding_and_removing_a_device_takes_effect_at_once(e):
    e.go_split()
    check(e.d("udp") == "WAN", "precondition")
    e.tsem("device", "add", M_D, check_rc=True)
    check(e.d("udp") == "TUN" and e.d("tcp") == "TUN", "a device that was added must use the tunnel now")
    check(e.client("udp") == "TUN", "the first device is unaffected")
    e.tsem("device", "remove", M_C, check_rc=True)
    check(e.client("udp") == "WAN" and e.client("tcp") == "WAN", "a device that was removed must be direct now")
    check(e.d("udp") == "TUN", "the other device keeps the tunnel")
    st = e.status()
    check(st["guard"] == "exit" and st["leak_risk"] == "false" and st["split_macs"] == M_D, str(st))


def s_split_layer2_alone_stops_the_listed_device_when_the_marks_are_gone(e):
    e.go_split()
    e.iptc("-t", "mangle", "-F", "TSEM_MARK")
    check(e.client("udp") is None and e.client("tcp") is None, "without marks the netfilter rule for the MAC must still stop the listed device")
    st = e.status()
    check(st["guard"] == "inconsistent" and st["leak_risk"] == "true", "the loss of the marks must be reported: " + str(st))
    e.tick()
    check(e.status()["guard"] in ("exit", "blocked") and e.client("udp") == "TUN", "tick must restore the marks")


def s_split_layer1_alone_stops_the_listed_device_when_the_firewall_is_flushed(e):
    e.go_split()
    e.iptc("-F", "FORWARD")
    e.iptc("-P", "FORWARD", "ACCEPT")
    e.ip(e.R, "route", "del", "default", "table", "52")
    check(e.client("udp") is None and e.client("tcp") is None, "policy routing alone must stop the marked device")
    check(e.d("udp") == "WAN", "the unmarked device is unaffected")


def s_direct_with_a_list_stops_the_listed_device_and_leaves_everybody_else_direct(e):
    e.tsem("set", "direct", "--no-wait", check_rc=True)
    for _ in range(3):
        e.tick()
    st = e.status()
    check(st["mode"] == "direct" and st["guard"] == "blocked" and st["scope"] == "split" and st["leak_risk"] == "false", str(st))
    check(e.client("udp") is None and e.client("tcp") is None, "DIRECT: the listed device must have no way out, neither direct nor through a tunnel")
    check(e.d("udp") == "WAN" and e.d("tcp") == "WAN", "DIRECT: an unlisted device goes direct")
    check(e.r_udp() == "WAN", "DIRECT: the router itself goes direct")
    check(e.client("udp", "10.20.0.1", 9001) == "ROUTER", "management access stays for the listed device")
    check(e.client("udp", INTERNET, 53) is None, "DNS of the listed device is held too")


def s_direct_follows_the_list_at_once(e):
    e.tsem("device", "remove", M_C, check_rc=True)
    e.tsem("set", "direct", "--no-wait", check_rc=True)
    check(e.status()["guard"] == "open" and e.client() == "WAN" and e.d() == "WAN", "an empty list: DIRECT is open")
    e.tsem("device", "add", M_C, check_rc=True)
    check(e.client("udp") is None and e.client("tcp") is None, "the first listed device is closed at once, without waiting for a poll")
    check(e.d("udp") == "WAN", "the other device stays direct")
    st = e.status()
    check(st["guard"] == "blocked" and st["scope"] == "split" and st["leak_risk"] == "false", str(st))
    e.tsem("device", "add", M_D, check_rc=True)
    check(e.d("udp") is None and e.client("udp") is None, "both listed devices are held")
    e.tsem("device", "remove", M_C, check_rc=True)
    e.tsem("device", "remove", M_D, check_rc=True)
    st = e.status()
    check(st["guard"] == "open" and st["scope"] == "all" and st["leak_risk"] == "false", str(st))
    check(e.client() == "WAN" and e.d() == "WAN" and "fwmark" not in e.rules(), "the last device removed: DIRECT is open again, no rule left behind: " + e.rules())


def s_direct_never_lets_the_listed_device_through_when_changing_modes(e):
    e.go_exit()
    m = LeakMonitor(e)
    m.start()
    time.sleep(0.2)
    t0 = time.monotonic()
    for mode in ("direct", "split", "direct", "blocked", "direct"):
        e.tsem("set", mode, "--no-wait", "--source", "test", check_rc=True)
        for _ in range(8):
            e.tick()
            if mode != "split" or e.status()["state"] == "PRIMARY_ACTIVE":
                break
        time.sleep(0.2)
    m.stop = True
    m.join()
    check(not m.leaks_since(t0), "WAN leak of the listed device while switching between DIRECT, SPLIT and BLOCKED: %r" % m.leaks_since(t0)[:3])
    st = e.status()
    check(st["mode"] == "direct" and st["guard"] == "blocked" and st["scope"] == "split", str(st))
    check(e.client() is None and e.d() == "WAN", "final state: listed device held, the other one direct")


def s_blocked_stops_every_device_even_with_a_list(e):
    e.tsem("set", "blocked", "--no-wait", check_rc=True)
    for _ in range(3):
        e.tick()
    st = e.status()
    check(st["mode"] == "blocked" and st["guard"] == "blocked" and st["scope"] == "all" and st["leak_risk"] == "false", str(st))
    check(e.client("udp") is None and e.d("udp") is None and e.d("tcp") is None, "BLOCKED: no device has a way out")
    check(e.r_udp() is None, "BLOCKED: nor has the router")


def s_split_teardown_removes_everything(e):
    e.go_split()
    e.tsem("teardown", check_rc=True)
    check("fwmark" not in e.rules(), "no rule may remain: " + e.rules())
    out = e.R.run(["iptables", "-w", "5", "-t", "mangle", "-S"], env=e.env, check_rc=False).stdout
    check("TSEM_MARK" not in out, "the mark chain must be gone: " + out)
    check(e.client() in ("WAN", "TUN") and e.d() in ("WAN", "TUN"), "after teardown nothing is held back")


# ---- 1.7.0: devices without Internet (TSEM_DENY_MACS)
def _go_exit(e, maxticks=14):
    e.tsem("set", "exit", "--no-wait", "--source", "test")
    for _ in range(maxticks):
        if e.status()["state"] in ("PRIMARY_ACTIVE", "SECONDARY_ACTIVE"):
            return
        e.tick()
    raise Fail("did not become active: " + str(e.status()))


def s_deny_stops_the_listed_device_in_direct_mode_and_leaves_the_others(e):
    e.tsem("device", "remove", M_C, check_rc=True)
    e.tsem("set", "direct", "--no-wait", check_rc=True)
    check(e.d("udp") == "WAN" and e.client("udp") == "WAN", "precondition: both direct")
    e.tsem("deny", "add", M_D, check_rc=True)
    check(e.d("udp") is None and e.d("tcp") is None, "the denied device must have no Internet")
    check(e.client("udp") == "WAN" and e.client("tcp") == "WAN", "the other device is unaffected")
    check(e.d("udp", "10.20.0.1", 9001) == "ROUTER", "the denied device still reaches the router")
    check(e.status()["leak_risk"] == "false", str(e.status()))
    e.tsem("deny", "remove", M_D, check_rc=True)
    check(e.d("udp") == "WAN" and e.d("tcp") == "WAN", "removed from the list: direct again")


def s_deny_stops_the_listed_device_in_exit_mode_also_through_the_tunnel(e):
    e.tsem("device", "remove", M_C, check_rc=True)
    _go_exit(e)
    check(e.d("udp") == "TUN" and e.client("udp") == "TUN", "precondition: both use the tunnel")
    e.tsem("deny", "add", M_D, check_rc=True)
    check(e.d("udp") is None and e.d("tcp") is None, "the denied device must not reach the Internet through the exit node either")
    check(e.client("udp") == "TUN" and e.client("tcp") == "TUN", "the other device keeps the tunnel")
    st = e.status()
    check(st["state"] == "PRIMARY_ACTIVE" and st["guard"] == "exit" and st["leak_risk"] == "false", str(st))


def s_deny_cuts_an_established_connection(e):
    e.tsem("device", "remove", M_C, check_rc=True)
    e.tsem("set", "direct", "--no-wait", check_rc=True)
    ctl_r, ctl_w = os.pipe()
    res_r, res_w = os.pipe()
    e.D.spawn(held_tcp, INTERNET, ctl_r, res_w)
    kind, first = pickle.loads(os.read(res_r, 4096))
    check(first == "WAN", "the flow must start on the WAN path, got %r" % (first,))
    e.tsem("deny", "add", M_D, check_rc=True)
    os.write(ctl_w, b"g")
    kind, second = pickle.loads(os.read(res_r, 4096))
    check(second is None, "an ESTABLISHED flow of the denied device kept working: %r" % (second,))


def s_deny_survives_a_firewall_flush_with_the_guard_reasserted(e):
    e.tsem("device", "remove", M_C, check_rc=True)
    e.tsem("set", "direct", "--no-wait", check_rc=True)
    e.tsem("deny", "add", M_D, check_rc=True)
    e.R.run("iptables -F FORWARD")
    for _ in range(4):
        e.tick()
    check(e.d("udp") is None, "after the firewall was flushed the tick must restore the deny rules")
    check(e.status()["guard"] == "open", str(e.status()))


SCENARIOS = [v for k, v in sorted(globals().items()) if k.startswith("s_")]


def main():
    if os.geteuid() != 0:
        print("SKIPPED: netns tests need root")
        return 77
    if not REAL_IP:
        print("SKIPPED: the real `ip` (iproute2) is needed to build the bridge")
        return 77
    pid = os.fork()
    if pid == 0:
        try:
            os.unshare(NET)
            os._exit(0)
        except Exception:
            os._exit(1)
    if os.waitpid(pid, 0)[1] != 0:
        print("SKIPPED: cannot create network namespaces (need CAP_SYS_ADMIN)")
        return 77
    sel = sys.argv[1:]
    fails = passed = 0
    for fn in SCENARIOS:
        if sel and fn.__name__ not in sel:
            continue
        e = None
        try:
            e = SplitEnv()
            fn(e)
            print("  ok   %s" % fn.__name__)
            passed += 1
        except Fail as x:
            print("  FAIL %s: %s" % (fn.__name__, x))
            fails += 1
        except Exception:
            print("  ERROR %s:\n%s" % (fn.__name__, traceback.format_exc()))
            fails += 1
        finally:
            if e:
                e.close()
    print("%d passed, %d failed (netns, split mode, IPv4)" % (passed, fails))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())

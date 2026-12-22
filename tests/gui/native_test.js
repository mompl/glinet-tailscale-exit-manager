'use strict';
// Native GL.iNet view: loads the GENERATED bundle exactly like the GL.iNet loader does (component = eval(text)) and drives
// it with a minimal Vue-2-like harness. fetch() is wired to the REAL rpcd plugin and through it to the REAL controller
// (mock backend). Not covered here (UNVERIFIED): real Vue, real browser, real oui-httpd, the Lua bridge.
const fs = require('fs'), path = require('path'), cp = require('child_process'), assert = require('assert');
const ROOT = process.env.ROOT, SH = process.env.SH || 'sh';
const PLUGIN = path.join(ROOT, 'src/usr/libexec/rpcd/tsem');
const bundle = fs.readFileSync(path.join(ROOT, 'src/www/views/gl-sdk4-ui-tsem.common.js'), 'utf8');
const P1 = process.env.P1, P2 = process.env.P2, mock = process.env.TSEM_MOCK_DIR;

function plugin(method, params) {
	const r = cp.spawnSync(SH, [PLUGIN, 'call', method], { input: JSON.stringify(params || {}), encoding: 'utf8', env: process.env });
	return JSON.parse(r.stdout);
}
function ctl(...a) { return cp.spawnSync(SH, [path.join(ROOT, 'src/usr/sbin/tsem'), ...a], { encoding: 'utf8', env: process.env }); }
const tick = n => { for (let i = 0; i < n; i++) { ctl('tick'); process.env.TSEM_NOW = String(Number(process.env.TSEM_NOW) + 5); } };
const down = ip => { fs.mkdirSync(mock + '/down', { recursive: true }); fs.writeFileSync(mock + '/down/' + ip, ''); };
const up = ip => { try { fs.unlinkSync(mock + '/down/' + ip); } catch (e) {} };

// ---- environment of the page
const requests = [];
let confirmAnswer = true, httpOk = true;
global.document = { cookie: 'foo=bar; Admin-Token=sid-abc%3D123; x=y', documentElement: { lang: 'en' } };
global.window = {
	confirm: () => confirmAnswer,
	fetch: (url, opts) => {
		requests.push({ url, opts });
		const body = JSON.parse(opts.body);
		const call = body.params[3];
		const res = httpOk ? { ok: true, status: 200, json: async () => ({ jsonrpc: '2.0', id: body.id, result: plugin(call.m, call.p) }) } : { ok: false, status: 403, json: async () => ({}) };
		return Promise.resolve(res);
	}
};

// ---- minimal Vue-2-like harness
function h(tag, data, children) {
	if (Array.isArray(data) || typeof data === 'string') { children = data; data = {}; }
	const kids = [].concat(children == null ? [] : children).flat();
	return { tag, data: data || {}, children: kids };
}
const text = n => n == null ? '' : typeof n !== 'object' ? String(n) : n.children.map(text).join(' ');
const find = (n, id) => { if (!n || typeof n !== 'object') return null; if (n.data && n.data.attrs && n.data.attrs.id === id) return n; for (const c of n.children || []) { const r = find(c, id); if (r) return r; } return null; };
function mount(comp) {
	const vm = Object.assign({}, comp.data.call({}), { $forceUpdate() {} });
	for (const k of Object.keys(comp.methods)) vm[k] = comp.methods[k].bind(vm);
	comp.created.call(vm);
	return { vm, tree: () => comp.render.call(vm, h), stop: () => comp.beforeDestroy.call(vm) };
}
const click = (tree, id) => find(tree(), id).data.on.click();
const settle = () => new Promise(r => setTimeout(r, 30));

async function main() {
	const heroOf = tree => (tree.children || []).find(c => /tsem-hero/.test((c.data && c.data.class) || ''));
	const heroCls = tree => ((heroOf(tree) || { data: {} }).data.class || '');
	const hasBolt = n => !!(n && ((n.data && n.data.class === 'tsem-bolt') || (n.children || []).some(hasBolt)));
	// ---------- eval contract
	const comp = eval(bundle);
	assert.strictEqual(typeof comp, 'object'); assert.strictEqual(comp.name, 'tsem');
	assert.strictEqual(typeof comp.render, 'function'); assert.ok(!('template' in comp), 'runtime-only Vue: no template');
	assert.ok(!/\bmodule\.exports\b|\brequire\(/.test(bundle), 'bundle must not depend on CommonJS');
	assert.ok(!/innerHTML|document\.write/.test(bundle), 'no HTML injection primitives');
	assert.ok(!/[^\x00-\x7f]/.test(bundle), 'bundle must be pure ASCII (umlauts as escapes): the web server may send no charset');
	assert.ok(!/\\ufffd/i.test(bundle), 'no U+FFFD replacement characters (broken umlauts) in the texts');
	assert.ok(bundle.includes('R\\u00fcckkehr'), 'umlaut texts are present as escapes');

	// ---------- transport shape: session id in the body (not a cookie-only credential), custom header, JSON content type
	fs.writeFileSync(mock + '/peers', `alpha|${P1}|true|true|alpha\nbeta|${P2}|true|true|beta\nlaptop|100.64.0.99|true|false|laptop\n`);
	let m = mount(comp);
	await settle();
	assert.ok(requests.length >= 3, 'initial load calls the API');
	for (const r of requests) {
		assert.strictEqual(r.url, '/rpc');
		assert.strictEqual(r.opts.method, 'POST');
		assert.strictEqual(r.opts.headers['Content-Type'], 'application/json');
		assert.strictEqual(r.opts.headers.glinet, '1');
		const b = JSON.parse(r.opts.body);
		assert.deepStrictEqual(b.params.slice(0, 3), ['sid-abc=123', 'tsem', 'call']);
		assert.ok(['status', 'events', 'config_get', 'nodes', 'subnets', 'notify_get', 'profile_list', 'devices'].includes(b.params[3].m), 'only read methods at load: ' + b.params[3].m);
		assert.ok(!JSON.stringify(b).includes('http'), 'no URLs/secrets in the request');
	}
	let t = text(m.tree());
	assert.ok(/Messages \(ntfy\)/.test(t), 'the message settings card is shown');
	assert.ok(find(m.tree(), 'tsem-btn-nsave') && find(m.tree(), 'tsem-btn-ntest'), 'save and test buttons exist');
	assert.ok(!find(m.tree(), 'tsem-btn-nclear'), 'no backup server yet: no remove button');
	assert.ok(find(m.tree(), 'tsem-direct-for'), 'DIRECT duration choice exists');
	assert.ok(find(m.tree(), 'tsem-btn-leak'), 'leak test button exists');
	assert.ok(find(m.tree(), 'tsem-btn-report'), 'statistics button exists');
	// ---------- profiles: nothing saved yet, then two saved lists; switching asks the router by name only
	assert.ok(/No profile saved yet/.test(text(m.tree())), 'no profile: a hint instead of a selection');
	assert.ok(!find(m.tree(), 'tsem-btn-profile'), 'no profile: no switch button');
	assert.strictEqual(ctl('profile', 'save', 'home').status, 0, 'profile saved by the CLI');
	fs.appendFileSync(path.join(path.dirname(process.env.TSEM_CONF), 'profiles.conf'), ['PROFILE_2_NAME=travel', 'PROFILE_2_NODES=100.64.0.20', 'PROFILE_2_NODE_NAMES=', 'PROFILE_2_LABEL=Indonesia', ''].join(String.fromCharCode(10)));
	await m.vm.loadAll(); await settle();
	const psel = find(m.tree(), 'tsem-profile-sel');
	assert.ok(psel, 'two profiles: a selection exists');
	assert.deepStrictEqual(psel.children.map(o => text(o).trim().replace(' (active)', '')), ['home', 'travel'], 'both profiles are offered');
	assert.ok(text(psel).includes('home (active)'), 'the profile that equals the live list is marked active');
	m.vm.psel = 'travel'; requests.length = 0;
	await click(m.tree, 'tsem-btn-profile'); await settle();
	const pu = requests.map(r => JSON.parse(r.opts.body).params[3]).filter(p => p.m === 'profile_use');
	assert.strictEqual(pu.length, 1, 'one profile_use request');
	assert.deepStrictEqual(pu[0].p, { name: 'travel' }, 'only the name is sent, never node addresses');
	assert.strictEqual(ctl('profile', 'use', 'home').status, 0, 'the first list is back for the steps below');
	assert.ok(!find(m.tree(), 'tsem-btn-keepdirect'), 'no timer running: no keep-DIRECT button');
	assert.ok(/saved mode is missing|BLOCKED/.test(t), 'fresh controller shows BLOCKED/missing intent: ' + t);
	assert.ok(/Reached\s+no \(/.test(t.replace(/\s+/g, ' ').replace('Actually reached', 'Reached')), 'reached must be "no"');

	// ---------- GERMAN while both nodes are down: requested != reached, no invented success
	down(P1); down(P2);
	requests.length = 0;
	await click(m.tree, 'tsem-btn-exit'); await settle();
	let b = JSON.parse(requests[0].opts.body).params[3];
	assert.deepStrictEqual(b, { m: 'set_mode', p: { mode: 'exit', source: 'gui' } });
	t = text(m.tree());
	assert.ok(/Requested: exit/.test(t), t);
	assert.ok(!/EXIT is active/.test(t), 'no invented success: ' + t);
	tick(8); await m.vm.refresh();
	assert.ok(/BLOCKED/.test(text(find(m.tree(), 'tsem-headline'))));
	assert.ok(!/tsem-on/.test(find(m.tree(), 'tsem-btn-blocked').data.class || ''), 'EXIT while the nodes are down: the BLOCKED tile does not glow, BLOCKED was not chosen');
	assert.ok(!/tsem-neon/.test(heroCls(m.tree())), 'no glowing banner while the chosen mode is not in force');

	// ---------- primary returns: only now "reached"
	up(P1); tick(8); await m.vm.refresh();
	assert.ok(/EXIT is active via the primary/.test(text(find(m.tree(), 'tsem-headline'))), text(find(m.tree(), 'tsem-headline')));
	t = text(m.tree());
	assert.ok(/Internet through this node works \(verified\)/.test(t), t);
	assert.ok(/tsem-neon/.test(heroCls(m.tree())) && /tsem-h-exit/.test(heroCls(m.tree())) && !hasBolt(heroOf(m.tree())), 'EXIT: green banner, no bolt: ' + heroCls(m.tree()));
	assert.ok(/ALL VIA EXIT/.test(text(heroOf(m.tree()))), 'the EXIT banner carries its label');
	assert.ok(/IPv6 protection\s+active \(checked\)/.test(t.replace(/\s+/g, ' ').replace(/ +/g, ' ')) || /active \(checked\)/.test(t));

	// ---------- DIRECT: declined confirmation sends NOTHING; accepted one sends confirm=true
	confirmAnswer = false; requests.length = 0;
	await m.vm.toDirect();
	assert.strictEqual(requests.length, 0, 'declined confirmation must not call the API');
	assert.strictEqual(plugin('status').status.mode, 'exit');
	confirmAnswer = true;
	await click(m.tree, 'tsem-btn-direct'); await settle();
	b = JSON.parse(requests[0].opts.body).params[3];
	assert.deepStrictEqual(b, { m: 'set_mode', p: { mode: 'direct', source: 'gui', confirm: true } });
	assert.strictEqual(plugin('status').status.mode, 'direct');
	assert.ok(/DIRECT is active/.test(text(find(m.tree(), 'tsem-headline'))));
	// the server side refuses DIRECT without the confirmation, whatever the view sends
	const refused = plugin('set_mode', { mode: 'direct', source: 'gui' });
	assert.strictEqual(refused.ok, false); assert.strictEqual(refused.code, 'confirmation_required');

	// ---------- back to GERMAN, then save the configuration
	await click(m.tree, 'tsem-btn-exit'); await settle(); tick(8);
	await m.vm.loadAll();
	const tr = JSON.stringify(m.tree());
	assert.ok(!tr.includes('100.64.0.99'), 'non-exit peer must not be offered');
	m.vm.sel.primary = P2; m.vm.sel.secondary = P1; m.vm.sel.auto_return = false; m.vm.sel.failover = false;
	await click(m.tree, 'tsem-btn-save'); await settle();
	const cfg = plugin('config_get').config;
	assert.strictEqual(cfg.primary, P2); assert.strictEqual(cfg.secondary, P1); assert.strictEqual(cfg.auto_return, false); assert.strictEqual(cfg.failover, 'off');
	assert.strictEqual(cfg.hw_at_boot, 'switch', 'default policy for the boot replay of the hardware switch');
	m.vm.sel.hw_at_boot = 'last';
	await click(m.tree, 'tsem-btn-save'); await settle();
	assert.strictEqual(plugin('config_get').config.hw_at_boot, 'last', 'the policy can be chosen in the GUI');

	// ---------- public address: nothing is asked at load, only the button asks (stub curl, never the real service)
	// the only automatic request is the one after a mode change that settled (a settled change asks once; the check follows the change at once): never from the periodic refresh or the load
	{ const n = m => requests.filter(r => JSON.parse(r.opts.body).params[3].m === m).length; assert.ok(n('egress') <= n('set_mode'), 'egress must not be requested without the button or a settled mode change (at most one per mode change)'); }
	fs.writeFileSync(mock + '/curl', '#!/bin/sh\necho \'{ "YourFuckingIPAddress": "203.0.113.7", "YourFuckingLocation": "Bonn, Germany", "YourFuckingISP": "Example ISP" }\'\n', { mode: 0o755 });
	process.env.TSEM_CURL = mock + '/curl';
	requests.length = 0;
	await click(m.tree, 'tsem-btn-egress'); await settle();
	assert.deepStrictEqual(JSON.parse(requests[0].opts.body).params[3], { m: 'egress', p: {} });
	assert.ok(/203\.0\.113\.7/.test(text(find(m.tree(), 'tsem-eg-ip'))), 'public address is shown');
	assert.ok(/Bonn, Germany/.test(text(m.tree())) && /Example ISP/.test(text(m.tree())), 'location and provider are shown');

	// ---------- 1.7.1: a second card measures the exit path (through the tunnel), the first one stays the router's direct path
	assert.ok(find(m.tree(), 'tsem-btn-egress-exit'), 'the exit-path card has its own button');
	assert.ok(!find(m.tree(), 'tsem-eg-ip-exit'), 'nothing is shown on the exit-path card before it is asked');
	fs.rmSync(mock + '/exit', { force: true });
	requests.length = 0;
	await click(m.tree, 'tsem-btn-egress-exit'); await settle();
	assert.deepStrictEqual(JSON.parse(requests[0].opts.body).params[3], { m: 'egress', p: { path: 'exit' } });
	assert.ok(!find(m.tree(), 'tsem-eg-ip-exit'), 'no exit node in use: no address on the exit-path card');
	assert.ok(/no exit node is in use/i.test(text(m.tree())), 'and it says why');
	fs.writeFileSync(mock + '/exit', '100.64.0.9\n');
	await click(m.tree, 'tsem-btn-egress-exit'); await settle();
	assert.ok(/203\.0\.113\.7/.test(text(find(m.tree(), 'tsem-eg-ip-exit'))), 'with an exit node the exit-path card shows its address');
	assert.ok(/203\.0\.113\.7/.test(text(find(m.tree(), 'tsem-eg-ip'))), 'the direct-path card is untouched');
	fs.rmSync(mock + '/exit', { force: true });

	// ---------- diagnostics + report: no secrets
	await click(m.tree, 'tsem-btn-diag'); await settle();
	const diag = text(find(m.tree(), 'tsem-diag'));
	assert.ok(diag.length > 0, 'diagnostics loaded');
	assert.ok(!/tskey-|authkey\s*[=:]|password\s*[=:]|\btoken\s*[=:]|Bearer /i.test(diag), 'no secrets in diagnostics');
	m.stop();

	// ---------- a mode change asks for the public address by itself (about 5 s later, when the new path is reached)
	m.vm.egress = null; m.vm.egressExit = null; requests.length = 0;
	await click(m.tree, 'tsem-btn-direct'); await settle();
	await new Promise(r => setTimeout(r, 5600));
	assert.ok(requests.some(r => JSON.parse(r.opts.body).params[3].m === 'egress'), 'the public address is requested after a mode change');
	assert.ok(m.vm.egress && m.vm.egress.ok, 'and shown');
	m.stop();

	// ---------- profiles can be saved and deleted from the GUI; the serve card asks the router with a confirmation flag
	const reqs = name => requests.map(r => JSON.parse(r.opts.body).params[3]).filter(p => p.m === name);
	m.vm.pname = 'bad name'; requests.length = 0;
	await click(m.tree, 'tsem-btn-profile-save'); await settle();
	assert.strictEqual(reqs('profile_save').length, 0, 'an invalid name never reaches the router');
	m.vm.pname = 'extra';
	await click(m.tree, 'tsem-btn-profile-save'); await settle();
	assert.deepStrictEqual(reqs('profile_save').map(p => p.p), [{ name: 'extra' }], 'only the name is sent');
	assert.ok(text(find(m.tree(), 'tsem-profile-sel')).includes('extra'), 'the saved profile is offered at once');
	m.vm.psel = 'extra'; requests.length = 0;
	await click(m.tree, 'tsem-btn-profile-delete'); await settle();
	assert.deepStrictEqual(reqs('profile_delete').map(p => p.p), [{ name: 'extra' }], 'delete sends the name');
	assert.ok(!text(find(m.tree(), 'tsem-profile-sel')).includes('extra'), 'the deleted profile is gone');
	m.stop(); m = mount(comp); await settle();
	assert.ok(/Not offered/.test(text(find(m.tree(), 'tsem-serve-state'))), 'serve: not offered by default');
	requests.length = 0;
	await click(m.tree, 'tsem-btn-serve'); await settle();
	assert.deepStrictEqual(reqs('serve_set').map(p => p.p), [{ enable: true, confirm: true }], 'serve on is sent with the confirmation');
	assert.ok(/offers itself/.test(text(find(m.tree(), 'tsem-serve-state'))), 'the card shows that the router offers itself');
	requests.length = 0;
	await click(m.tree, 'tsem-btn-serve'); await settle();
	assert.deepStrictEqual(reqs('serve_set').map(p => p.p), [{ enable: false }], 'serve off is sent without a confirmation flag');
	assert.ok(/Not offered/.test(text(find(m.tree(), 'tsem-serve-state'))), 'not offered again');
	m.stop();

	// ---------- split mode: the tile and the list of devices
	m = mount(comp); await settle();
	assert.ok(find(m.tree(), 'tsem-btn-split'), 'the split tile exists');
	process.env.TSEM_DHCP_LEASES = mock + '/leases-gui'; process.env.TSEM_ARP_FILE = mock + '/arp-gui';
	fs.writeFileSync(mock + '/leases-gui', '1790000000 aa:bb:cc:00:00:01 10.20.0.50 phone-chris 01\n');
	fs.writeFileSync(mock + '/arp-gui', 'IP address HW type Flags HW address Mask Device\n');
	await m.vm.loadDevices(); await settle();
	const findData = (n, k, v) => { if (!n || typeof n !== 'object') return null; if (n.data && n.data.attrs && n.data.attrs[k] === v) return n; for (const c of n.children || []) { const r = findData(c, k, v); if (r) return r; } return null; };
	let dcb = findData(m.tree(), 'data-mac', 'aa:bb:cc:00:00:01');
	assert.ok(dcb, 'the device from the lease list is shown with a switch');
	assert.ok(/phone-chris/.test(text(m.tree())), 'the name from the lease is shown');
	assert.strictEqual(dcb.data.domProps.checked, false, 'not on the list yet');
	m.vm.dmac = 'zz:zz'; requests.length = 0;
	await click(m.tree, 'tsem-btn-dev-add'); await settle();
	assert.strictEqual(reqs('device_set').length, 0, 'an invalid address never reaches the router');
	requests.length = 0;
	dcb.data.on.change({ target: { checked: true } }); await settle();
	assert.deepStrictEqual(reqs('device_set').map(p => p.p), [{ mac: 'aa:bb:cc:00:00:01', enable: true }], 'switching a device on sends the address');
	assert.ok(ctl('device', 'list').stdout.includes('aa:bb:cc:00:00:01'), 'the router has the device on its list');
	dcb = findData(m.tree(), 'data-mac', 'aa:bb:cc:00:00:01');
	assert.strictEqual(dcb.data.domProps.checked, true, 'the switch shows the device as listed');
	m.vm.dmac = 'AA-BB-CC-00-00-09';
	await click(m.tree, 'tsem-btn-dev-add'); await settle();
	assert.ok(ctl('device', 'list').stdout.includes('aa:bb:cc:00:00:09'), 'a device can be added by its address');
	requests.length = 0;
	await click(m.tree, 'tsem-btn-split'); await settle();
	assert.deepStrictEqual(reqs('set_mode').map(p => p.p), [{ mode: 'split', source: 'gui' }], 'the split tile asks for the mode split');
	assert.strictEqual(m.vm.status.mode, 'split', 'the status shows the split mode');
	assert.strictEqual(m.vm.status.scope, 'split');
	assert.ok(!/only takes effect in the Split mode/.test(text(m.tree())), 'no "split only" note while in split mode');
	assert.strictEqual(ctl('set', 'direct', '--no-wait').status, 0, 'direct again for the steps below');
	ctl('device', 'remove', 'aa:bb:cc:00:00:01'); ctl('device', 'remove', 'aa:bb:cc:00:00:09');
	m.stop();

	// ---------- devices without Internet (1.7.0): the second card, built from the same tiles as the SPLIT list
	{
		const md = mount(comp); await settle();
		const findX = (n, k, v) => { if (!n || typeof n !== 'object') return null; if (n.data && n.data.attrs && n.data.attrs[k] === v) return n; for (const c of n.children || []) { const r = findX(c, k, v); if (r) return r; } return null; };
		const mac = 'aa:bb:cc:00:00:01';
		fs.writeFileSync(mock + '/leases-gui', '1790000000 ' + mac + ' 10.20.0.50 cam-garden 01\n');
		await md.vm.loadDevices(); await settle();
		assert.ok(/Devices without Internet/.test(text(md.tree())), 'the card for devices without Internet is shown');
		let sw = findX(md.tree(), 'data-deny-mac', mac);
		assert.ok(sw, 'the device has its own switch in that card');
		assert.strictEqual(sw.data.domProps.checked, false, 'not on the list yet');
		requests.length = 0;
		sw.data.on.change({ target: { checked: true } }); await settle();
		assert.deepStrictEqual(reqs('deny_set').map(p => p.p), [{ mac, enable: true }], 'switching it on sends the address');
		assert.strictEqual(reqs('device_set').length, 0, 'the SPLIT list is not touched');
		assert.ok(ctl('deny', 'list').stdout.includes(mac), 'the router has the device on the deny list');
		assert.ok(!ctl('device', 'list').stdout.includes(mac), 'and not on the SPLIT list');
		sw = findX(md.tree(), 'data-deny-mac', mac);
		assert.strictEqual(sw.data.domProps.checked, true, 'the switch shows the device as denied');
		assert.strictEqual(findX(md.tree(), 'data-mac', mac).data.domProps.checked, false, 'the SPLIT switch of the same device stays off');
		md.vm.denymac = 'zz:zz'; requests.length = 0;
		await click(md.tree, 'tsem-btn-deny-add'); await settle();
		assert.strictEqual(reqs('deny_set').length, 0, 'an invalid address never reaches the router');
		md.vm.denymac = 'AA-BB-CC-00-00-07';
		await click(md.tree, 'tsem-btn-deny-add'); await settle();
		assert.ok(ctl('deny', 'list').stdout.includes('aa:bb:cc:00:00:07'), 'a device can be added by its address');
		findX(md.tree(), 'data-rename-deny', mac).data.on.click();
		assert.ok(findX(md.tree(), 'data-mac', mac) && findX(md.tree(), 'data-mac', mac).tag === 'input', 'renaming opens in the card where it was started');
		assert.ok(findX(md.tree(), 'data-rename', mac), 'the same device in the SPLIT card is not in rename mode');
		md.vm.cancelRename();
		requests.length = 0;
		findX(md.tree(), 'data-deny-mac', mac).data.on.change({ target: { checked: false } }); await settle();
		assert.deepStrictEqual(reqs('deny_set').map(p => p.p), [{ mac, enable: false }], 'switching it off sends the address');
		assert.ok(!ctl('deny', 'list').stdout.includes(mac), 'the device is off the deny list');
		ctl('deny', 'remove', 'aa:bb:cc:00:00:07');
		fs.writeFileSync(mock + '/leases-gui', '1790000000 aa:bb:cc:00:00:01 10.20.0.50 phone-chris 01\n');
		md.stop();
	}

	// ---------- loading state: the first answer is still on its way, that is not an error
	{
		const ml = mount(comp);
		assert.ok(/Loading the status/.test(text(find(ml.tree(), 'tsem-headline'))), 'before the first answer: loading, not an error: ' + text(find(ml.tree(), 'tsem-headline')));
		assert.ok(!/cannot be reached/.test(text(ml.tree())), 'no "cannot be reached" while loading');
		await settle();
		assert.ok(!/Loading the status/.test(text(find(ml.tree(), 'tsem-headline'))), 'after the answer the status is shown');
		ml.stop();
	}

	// ---------- the mode selection comes right after the status banner
	{
		const mo = mount(comp); await settle();
		const kidsText = mo.tree().children.map(c => text(c));
		const iMode = kidsText.findIndex(x => /Change mode/.test(x)), iPath = kidsText.findIndex(x => /Traffic path/.test(x)), iHero = kidsText.findIndex(x => /Tailscale Exit Manager/.test(x));
		assert.ok(iHero >= 0 && iMode > iHero && iMode <= iHero + 2, 'the mode selection is the next card after the banner (and its alerts): ' + [iHero, iMode]);
		assert.ok(iPath > iMode, 'the traffic path comes after the mode selection');
		{ const hc = heroCls(mo.tree()), km = /tsem-h-(exit|split|direct|blocked)/.exec(hc); assert.ok(/tsem-neon/.test(hc) && km, 'every active mode makes the banner glow: ' + hc); assert.strictEqual(hasBolt(heroOf(mo.tree())), km[1] === 'direct' || km[1] === 'blocked', 'the bolt belongs to DIRECT and BLOCKED only: ' + hc); }
		mo.stop();
	}

	// ---------- explanations: hidden behind the (i) button, remembered on this device, the tile texts are always there
	{
		const store = {};
		global.window.localStorage = { getItem: k => (k in store ? store[k] : null), setItem: (k, v) => { store[k] = String(v); } };
		const findD = (n, k, v) => { if (!n || typeof n !== 'object') return null; if (n.data && n.data.attrs && n.data.attrs[k] === v) return n; for (const c of n.children || []) { const r = findD(c, k, v); if (r) return r; } return null; };
		let mh = mount(comp); await settle();
		assert.ok(!/SPLIT sends only the devices ticked here/.test(text(mh.tree())), 'the long explanation is hidden by default');
		assert.ok(/Only the devices on the list use the exit node\. All others go direct\./.test(text(mh.tree())), 'the tile texts are always readable');
		assert.ok(/No Internet at all for every device\./.test(text(mh.tree())), 'also the BLOCKED tile text');
		const ib = findD(mh.tree(), 'data-hint', 'devices');
		assert.ok(ib && ib.data.attrs['aria-expanded'] === 'false', 'the (i) button of the devices card exists, closed');
		ib.data.on.click();
		assert.ok(/SPLIT sends only the devices ticked here/.test(text(mh.tree())), 'one tap shows the explanation');
		assert.strictEqual(findD(mh.tree(), 'data-hint', 'devices').data.attrs['aria-expanded'], 'true');
		assert.ok(JSON.parse(store['tsem-hints']).devices === true, 'the choice is stored');
		mh.stop(); mh = mount(comp); await settle();
		assert.ok(/SPLIT sends only the devices ticked here/.test(text(mh.tree())), 'remembered after a reload');
		findD(mh.tree(), 'data-hint', 'devices').data.on.click();
		assert.ok(!/SPLIT sends only the devices ticked here/.test(text(mh.tree())), 'a second tap hides it again');
		mh.stop();
		delete global.window.localStorage;
		mh = mount(comp); await settle(); assert.ok(find(mh.tree(), 'tsem-btn-exit'), 'works without any storage'); mh.stop();
	}

	// ---------- DIRECT keeps the listed devices closed, and the tiles say so
	{
		process.env.TSEM_DHCP_LEASES = mock + '/leases-gui'; process.env.TSEM_ARP_FILE = mock + '/arp-gui';
		ctl('device', 'add', 'aa:bb:cc:00:00:01');
		const md = mount(comp); await settle();
		const tileCls = id => { const n = find(md.tree(), id); return (n.data.class || ''); };
		await click(md.tree, 'tsem-btn-direct'); await settle();
		assert.strictEqual(md.vm.status.mode, 'direct'); assert.strictEqual(md.vm.status.scope, 'split'); assert.strictEqual(md.vm.status.guard, 'blocked');
		assert.ok(/DIRECT is active: all devices go out directly\. The devices on the list stay BLOCKED/.test(text(find(md.tree(), 'tsem-headline'))), text(find(md.tree(), 'tsem-headline')));
		assert.ok(/tsem-on/.test(tileCls('tsem-btn-direct')), 'the DIRECT tile is lit');
		assert.ok(/tsem-neon/.test(heroCls(md.tree())) && /tsem-h-direct/.test(heroCls(md.tree())), 'the status banner glows like the DIRECT tile: ' + heroCls(md.tree()));
		assert.ok(hasBolt(heroOf(md.tree())) && hasBolt(find(md.tree(), 'tsem-btn-direct')), 'DIRECT: bolt in the banner and in the tile');
		assert.ok(/PROTECTION OFF/.test(text(heroOf(md.tree()))), 'the banner carries the label');
		assert.ok(/PROTECTION OFF/.test(text(find(md.tree(), 'tsem-btn-direct'))), 'with its label');
		assert.ok(/ALL BLOCKED/.test(text(find(md.tree(), 'tsem-btn-blocked'))), 'the BLOCKED tile carries its label too');
		assert.ok(!/takes effect in SPLIT/.test(text(md.tree())), 'no "list not used" note in DIRECT');
		await click(md.tree, 'tsem-btn-blocked'); await settle();
		assert.strictEqual(md.vm.status.mode, 'blocked');
		assert.ok(/tsem-on/.test(tileCls('tsem-btn-blocked')) && !/tsem-on/.test(tileCls('tsem-btn-direct')), 'now only the BLOCKED tile is lit');
		assert.ok(/tsem-h-blocked/.test(heroCls(md.tree())) && hasBolt(heroOf(md.tree())), 'BLOCKED: yellow banner with a bolt');
		assert.ok(/BLOCKED is active: no Internet at all for every device/.test(text(find(md.tree(), 'tsem-headline'))), 'a chosen BLOCKED says what it is, not "NOT reached": ' + text(find(md.tree(), 'tsem-headline')));
		assert.strictEqual(ctl('set', 'direct', '--no-wait').status, 0);
		ctl('device', 'remove', 'aa:bb:cc:00:00:01');
		md.stop();
	}

	// ---------- own names for devices
	{
		const mr = mount(comp); await settle();
		const findD = (n, k, v) => { if (!n || typeof n !== 'object') return null; if (n.data && n.data.attrs && n.data.attrs[k] === v) return n; for (const c of n.children || []) { const r = findD(c, k, v); if (r) return r; } return null; };
		await mr.vm.loadDevices(); await settle();
		const mac = 'aa:bb:cc:00:00:01';
		findD(mr.tree(), 'data-rename', mac).data.on.click();
		const inp = findD(mr.tree(), 'data-mac', mac);
		assert.ok(inp && inp.tag === 'input' && inp.data.domProps.value === 'phone-chris', 'the field starts with the current name');
		inp.data.on.input({ target: { value: 'bad=name' } }); requests.length = 0;
		await click(mr.tree, 'tsem-btn-dev-save'); await settle();
		assert.strictEqual(reqs('device_name').length, 0, 'an invalid name never reaches the router');
		findD(mr.tree(), 'data-mac', mac).data.on.input({ target: { value: 'B\u00fcro Notebook' } });
		await click(mr.tree, 'tsem-btn-dev-save'); await settle();
		assert.deepStrictEqual(reqs('device_name').map(p => p.p), [{ mac, name: 'B\u00fcro Notebook' }], 'only address and name are sent');
		assert.ok(/B\u00fcro Notebook/.test(text(mr.tree())), 'the own name is shown');
		assert.strictEqual(mr.vm.editMac, '', 'the field is closed again');
		assert.ok(fs.readFileSync(path.join(path.dirname(process.env.TSEM_CONF), 'devices.conf'), 'utf8').includes('DEV_AABBCC000001='), 'stored on the router');
		findD(mr.tree(), 'data-rename', mac).data.on.click();
		findD(mr.tree(), 'data-mac', mac).data.on.input({ target: { value: '' } });
		await click(mr.tree, 'tsem-btn-dev-save'); await settle();
		assert.ok(/phone-chris/.test(text(mr.tree())), 'an empty name removes the own name: the DHCP name is back');
		mr.stop();
	}

	// ---------- a mode change shows progress from the click until the chosen mode is really in force
	{
		up(P1); up(P2); tick(4);
		const mp = mount(comp); await settle();
		// a reactive framework may hand back a copy of what was assigned: the progress must not depend on object identity
		{ let store = null; Object.defineProperty(mp.vm, 'change', { get() { return store; }, set(v) { store = v && JSON.parse(JSON.stringify(v)); }, configurable: true }); }
		const cl = id => (find(mp.tree(), id).data.class || '');
		const from = (heroCls(mp.tree()).match(/tsem-h-(\w+)/) || [])[1] || '';
		const target = from === 'split' ? 'exit' : 'split';
		const pr = click(mp.tree, 'tsem-btn-' + target);
		// synchronously after the click, before the controller has answered
		assert.ok(/tsem-changing/.test(heroCls(mp.tree())) && /tsem-h-/.test(heroCls(mp.tree())), 'the banner shows the change at once: ' + heroCls(mp.tree()));
		assert.ok(!/tsem-neon/.test(heroCls(mp.tree())), 'the old mode does not glow while the change runs');
		assert.ok(/Switching to/.test(text(find(mp.tree(), 'tsem-headline'))), 'headline says what happens: ' + text(find(mp.tree(), 'tsem-headline')));
		assert.ok(/tsem-prog/.test(JSON.stringify(heroOf(mp.tree()))), 'the banner has the moving bar');
		assert.ok(/tsem-going/.test(cl('tsem-btn-' + target)) && /being set/.test(text(find(mp.tree(), 'tsem-btn-' + target))), 'the target tile pulses and says it is being set');
		// the controller needs its ticks to settle: drive them while the page follows the change
		const tk = setInterval(() => tick(1), 300);
		await pr;
		for (let i = 0; i < 100 && mp.vm.change; i++) await settle();
		clearInterval(tk);
		assert.strictEqual(mp.vm.change, null, 'the progress ends when the chosen mode is in force');
		assert.ok(!/tsem-changing/.test(heroCls(mp.tree())) && /tsem-neon/.test(heroCls(mp.tree())), 'the chosen mode glows afterwards: ' + heroCls(mp.tree()) + ' ' + JSON.stringify({ mode: mp.vm.status && mp.vm.status.mode, state: mp.vm.status && mp.vm.status.state, want: target }));
		// no answer for 30 s: the banner says so and still shows the real situation underneath
		mp.vm.change = { want: 'direct', since: Date.now() - 31000, slow: true };
		assert.ok(/longer than expected/.test(text(find(mp.tree(), 'tsem-headline'))), 'slow change is named');
		mp.vm.change = null;
		mp.stop();
	}

	// ---------- failure modes never look like success
	httpOk = false;
	m = mount(comp); await settle();
	t = text(m.tree());
	assert.ok(/Connection to the router interrupted.*HTTP 403/.test(t), t);
	assert.ok(/cannot be reached/.test(text(find(m.tree(), 'tsem-headline'))), 'unreachable controller is shown as such');
	m.stop();
	httpOk = true;
	global.document.cookie = 'foo=bar';
	requests.length = 0;
	m = mount(comp); await settle();
	assert.strictEqual(requests.length, 0, 'without a GL.iNet session nothing is sent');
	assert.ok(/no GL\.iNet session/.test(text(m.tree())), text(m.tree()));
	m.stop();

	// ---------- German texts
	global.document = { cookie: 'Admin-Token=x', documentElement: { lang: 'de' } };
	m = mount(comp); await settle();
	assert.ok(/Gewünschter Modus|Controller-Zustand/.test(text(m.tree())), 'German UI');
	m.stop();
	console.log('native ok');
	process.exit(0);
}
main().catch(e => { console.error(e); process.exit(1); });

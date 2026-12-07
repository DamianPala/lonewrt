'use strict';
'require baseclass';
'require rpc';

/* What the page Network > Backup Wi-Fi and Status > Internet share (SPEC R118 to R118e, R131 to R131d, R109a,
   R109c, R109d, D401). Everything goes through the rpcd plugin `lw-wifi-backup` (B1), called with rpc.declare:
   `read` (read) and `add`, `remove`, `move`, `scan`, `now` (write). The page never gets a saved password and
   sends one only in `add` (R118, R120), as hex. The block of R131, the button `Use backup Wi-Fi now` with its
   states, is drawn here once for both views. English only (R91d). Every value from the router is shown as
   literal text (R89a): children are arrays, never a lone string.

   Whether the session may write is asked of the router once, with the page's load: `session access` for the
   write part of the group `lw-wifi-backup`; an error or `false` means read only (R131d). */

var GROUP = 'lw-wifi-backup';
var FAST_S = 5;
/* R118c: a scan that gives no answer within 30 s failed */
var SCAN_S = 32;
/* R131: the page promises a result within 3 min; after that it says so */
var LIMIT_MS = 180000;

var TXT = {
	useNow: 'Use backup Wi-Fi now',
	refLte: '4G works now. Backup Wi-Fi is used only while 4G is down.',
	refBusy: 'Already trying backup Wi-Fi.',
	/* the words of the worker that R131 gives no sentence for */
	refActive: 'Backup Wi-Fi is in use already.',
	failed: 'Backup Wi-Fi could not be started. Try again in a minute.',
	cutOff: 'Trying backup Wi-Fi did not finish. Try again in a minute.',
	checking: 'Checking 4G…',
	trying: 'Trying backup networks. This can take up to 3 minutes. This page updates by itself.',
	stale: 'The router does not answer right now. If this device uses the router\'s 2.4 GHz Wi-Fi, it may be reconnecting; the router keeps trying.',
	timeout: 'No result yet. Reload this page in a minute.',
	allfail: 'None of the saved networks works right now. See Last try for each network.',
	allfailList: 'None of the saved networks works right now:'
};

/* the block's styles: the layout of the page and of Status > Internet differ, this block is the same */
var CSS = [
	'.lwbk { display: flex; flex-direction: column; gap: 8px; max-width: 760px }',
	'.lwbk p { margin: 0 }',
	'.lwbk .lwbk-btns { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 10px }',
	'.lwbk .lwbk-status { overflow-wrap: anywhere }',
	'.lwbk .lwbk-hint { font-size: 12px; opacity: .85; overflow-wrap: anywhere }',
	'.lwbk .lwbk-out { list-style: none; margin: 0; padding: 0; display: grid; gap: 2px }',
	'.lwbk .lwbk-out:empty { display: none }',
	/* cascade.css greys every li (--text-color-medium, 3.95:1); the reasons are the page's answer, so they keep body text */
	'.lwbk .lwbk-out li { color: inherit }',
	'.lwbk .lwbk-name { font-weight: 600; overflow-wrap: anywhere; unicode-bidi: isolate }',
	'@media (max-width: 600px) {',
	'.lwbk .lwbk-btns .btn { flex: 1 1 100%; min-height: 44px; padding: 0 16px; display: inline-flex; align-items: center; justify-content: center }',
	'}'
].join('\n');

/* R122a: the colour backs the words of an outcome and never stands alone */
var OUTCOME_CLASS = {
	'In use': 'lwi-ok',
	'Wrong password': 'lwi-bad',
	'Could not connect': 'lwi-bad',
	'Same address range as this router': 'lwi-bad',
	'No internet': 'lwi-bad',
	'Needs a sign-in page': 'lwi-bad',
	'Not in range': 'lwi-muted',
	'Too weak': 'lwi-muted',
	'Not tried yet': 'lwi-muted',
	'Worked last time': 'lwi-muted'
};

function str(v) { return (typeof v === 'string') ? v : ''; }

var rpcRead = rpc.declare({ object: GROUP, method: 'read', expect: { '': {} }, reject: true });
var rpcAdd = rpc.declare({ object: GROUP, method: 'add', params: [ 'ssid_hex', 'security', 'password_hex' ], expect: { '': {} }, reject: true });
var rpcRemove = rpc.declare({ object: GROUP, method: 'remove', params: [ 'ssid_hex' ], expect: { '': {} }, reject: true });
var rpcMove = rpc.declare({ object: GROUP, method: 'move', params: [ 'ssid_hex', 'direction' ], expect: { '': {} }, reject: true });
var rpcScan = rpc.declare({ object: GROUP, method: 'scan', expect: { '': {} }, reject: true });
var rpcNow = rpc.declare({ object: GROUP, method: 'now', expect: { '': {} }, reject: true });
var sessionAccess = rpc.declare({
	object: 'session',
	method: 'access',
	params: [ 'scope', 'object', 'function' ],
	expect: { access: false }
});

/* does this session hold the write part of the group? Anything but a plain `true` is no */
function canWrite() {
	return Promise.resolve().then(function() {
		return sessionAccess('access-group', GROUP, 'write');
	}).then(function(v) { return v === true; }, function() { return false; });
}

var NO_CLICK = { state: 'none', result: '', at: 0 };

function normClick(c) {
	if (!c || typeof c !== 'object' || (c.state !== 'running' && c.state !== 'done'))
		return NO_CLICK;
	return { state: c.state, result: (c.result === 'in_use' || c.result === 'none' || c.result === 'error') ? c.result : '', at: +c.at || 0 };
}

function normNetwork(n) {
	if (!n || typeof n !== 'object' || !/^([0-9a-f]{2}){1,32}$/.test(str(n.ssid_hex)))
		return null;
	return { name: str(n.name), ssid_hex: n.ssid_hex, security: str(n.security),
		password: n.password === 'none' ? 'none' : 'saved', outcome: str(n.outcome) || 'Not tried yet' };
}

/* the one read of the list. It never rejects: `state` is `ok`, `unreadable` (the router said the list cannot be
   read, R118e) or `failed` (no answer, or an answer that is not the list; the page then says the same) */
function readList() {
	return Promise.resolve().then(function() {
		return rpcRead();
	}).then(function(r) {
		if (r && r.ok === true && Array.isArray(r.networks))
			return { state: 'ok', trying: r.trying === true, click: normClick(r.click),
				networks: r.networks.map(normNetwork).filter(function(n) { return n !== null; }) };
		if (r && r.ok === false && r.error === 'list-unreadable')
			return { state: 'unreadable', trying: false, click: NO_CLICK, networks: [] };
		return { state: 'failed', trying: false, click: NO_CLICK, networks: [] };
	}, function() {
		return { state: 'failed', trying: false, click: NO_CLICK, networks: [] };
	});
}

/* a write: `{ok: true}` or `{ok: false, error: <word of the plugin>}`; a call that fails or answers with
   something else is `{ok: false, error: 'write-failed'}`, which the page says as a failed save (R118e) */
function write(fn, args) {
	return Promise.resolve().then(function() {
		return fn.apply(null, args);
	}).then(function(r) {
		if (r && r.ok === true)
			return r;
		return { ok: false, error: (r && typeof r.error === 'string' && r.error) ? r.error : 'write-failed' };
	}, function() {
		return { ok: false, error: 'write-failed' };
	});
}

/* R118c: the scan's networks, or `{ok: false}`. The router answers within 29 s; LuCI's own limit for a call is 20 s,
   so the page raises it for the scan and puts it back */
function scan() {
	var env = (typeof L !== 'undefined' && L.env && typeof L.env === 'object') ? L.env : null, was = env ? env.rpctimeout : undefined;
	if (env)
		env.rpctimeout = SCAN_S;
	return write(rpcScan, []).then(function(r) {
		if (env)
			env.rpctimeout = was;
		if (!r.ok || !Array.isArray(r.networks))
			return { ok: false, error: r.error || 'scan-failed', networks: [] };
		var list = r.networks.filter(function(n) {
			return n && typeof n === 'object' && /^([0-9a-f]{2}){1,32}$/.test(str(n.ssid_hex)) && typeof n.name === 'string' &&
				(n.signal === 'Good' || n.signal === 'Fair' || n.signal === 'Weak');
		}).map(function(n) {
			return { ssid_hex: n.ssid_hex, name: n.name, signal: n.signal, security: str(n.security), saved: n.saved === true };
		});
		return { ok: true, networks: list };
	});
}

function fill(n, parts) {
	while (n.firstChild)
		n.removeChild(n.firstChild);
	parts.forEach(function(p) { n.appendChild(p); });
}

/* hex of a text's bytes, for names (UTF-8) and passwords (ASCII, R118a) */
function hexOf(text) {
	var b = new TextEncoder().encode(text), out = '';
	for (var i = 0; i < b.length; i++)
		out += (b[i] < 16 ? '0' : '') + b[i].toString(16);
	return out;
}

/* the nodes of the block of R131: the button, its status region, the reasons of a failed try and the hint */
function blockNodes(env, inet) {
	var btn = E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-action important', 'data-lw': 'usenow' }, [TXT.useNow]);
	var status = E('span', { 'class': 'lwbk-status', 'role': 'status', 'aria-live': 'polite', 'data-lw': 'usenow-status' });
	var out = E('ul', { 'class': 'lwbk-out', 'data-lw': 'usenow-out' });
	var hint = E('p', { 'class': 'lwbk-hint', 'data-lw': 'usenow-hint' }, inet ?
		['Tries the saved networks of ', E('a', { 'href': env.href, 'data-lw': 'manage' }, ['Network › Backup Wi-Fi']),
			' now, instead of waiting up to 10 minutes. Devices on this router\'s 2.4 GHz Wi-Fi may briefly disconnect.'] :
		['Tries the saved networks now, in the order below, instead of waiting up to 10 minutes. Devices on this router\'s 2.4 GHz Wi-Fi may briefly disconnect.']);
	var node = E('div', { 'class': 'lwbk', 'data-lw': 'usenow-block' }, [E('div', { 'class': 'lwbk-btns' }, [btn, status]), out, hint]);
	return { btn: btn, status: status, out: out, node: node };
}

function statusText(a, inet) {
	switch (a.state) {
	case 'busy': return TXT.checking;
	case 'trying': return TXT.trying;
	case 'stale': return TXT.stale;
	case 'timeout': return TXT.timeout;
	case 'allfail': return inet ? TXT.allfailList : TXT.allfail;
	case 'refused': return a.msg;
	}
	return '';
}

/* R131: on Status > Internet the reason of each network follows a failed try */
function reasonLines(networks) {
	return networks.map(function(n) {
		return E('li', {}, [E('span', { 'class': 'lwbk-name' }, [n.name]), ': ',
			E('span', { 'class': OUTCOME_CLASS[n.outcome] || '' }, [n.outcome])]);
	});
}

/* R131: where a wait goes after a read of the view: the click's outcome from the router (`click`); a page that lost
   the router says so and ends the wait after 3 min. Any other state stays */
function nextAct(a, v, k, late) {
	if (v.active === true)
		return { state: 'idle', msg: '' };
	if (a.state !== 'trying' && a.state !== 'stale' && a.state !== 'timeout')
		return a;
	if (!v.reach)
		return { state: late ? 'timeout' : 'stale', msg: '' };
	if (k.state !== 'done')
		return { state: late ? 'timeout' : 'trying', msg: '' };
	return (k.result === 'none') ? { state: 'allfail', msg: '' } :
		(k.result === 'in_use') ? { state: 'idle', msg: '' } : { state: 'refused', msg: TXT.cutOff };
}

return baseclass.extend({
	css: CSS,
	txt: TXT,
	hexOf: hexOf,
	read: readList,
	canWrite: canWrite,
	scan: scan,
	add: function(ssidHex, security, password) { return write(rpcAdd, [ssidHex, security, hexOf(password)]); },
	remove: function(ssidHex) { return write(rpcRemove, [ssidHex]); },
	move: function(ssidHex, direction) { return write(rpcMove, [ssidHex, direction]); },

	outcomeClass: function(outcome) {
		return OUTCOME_CLASS[outcome] || '';
	},

	/* R131: the block of the button, for the page (where = 'page') and for Status > Internet (where = 'internet').
	   env: poll (LuCI's), alive() while the view is there, refresh() the view's own read, which ends in update(),
	   href the address of the page (for the hint on Status > Internet). One node for the life of the view: the
	   view puts it in its place when visible() says so. */
	create: function(env, where) {
		var c = { v: null, act: { state: 'idle', msg: '' }, t0: 0, fast: null };
		var inet = (where === 'internet'), nodes = blockNodes(env, inet), btn = nodes.btn;

		function waiting() {
			return c.act.state === 'busy' || c.act.state === 'trying' || c.act.state === 'stale';
		}

		function late() {
			return Date.now() - c.t0 >= LIMIT_MS;
		}

		/* R131: the button shows while the list holds a network and none is in use; R131d: only with write access */
		c.visible = function() {
			var v = c.v, a = c.act.state;
			if (!v || v.write !== true || v.active === true)
				return false;
			/* a wait that lost the router keeps its words and its end (R122b, R131c) */
			if (a === 'busy' || a === 'trying' || a === 'stale' || a === 'timeout')
				return true;
			return v.readable === true && v.networks.length > 0;
		};

		function paint() {
			var a = c.act, spin = (a.state === 'busy' || a.state === 'trying' || a.state === 'stale'), text = statusText(a, inet);
			btn.disabled = spin;
			btn.classList.toggle('spinning', spin);
			fill(nodes.status, text ? [document.createTextNode(text)] : []);
			fill(nodes.out, (inet && a.state === 'allfail' && c.v) ? reasonLines(c.v.networks) : []);
		}

		/* while the tries run, read again every FAST_S seconds; the view's own poll does the rest */
		function loop() {
			if ((c.act.state === 'trying' || c.act.state === 'stale') && !c.fast) {
				c.fast = function() { return c.tick(); };
				env.poll.add(c.fast, FAST_S);
			} else if (c.act.state !== 'trying' && c.act.state !== 'stale' && c.fast) {
				env.poll.remove(c.fast);
				c.fast = null;
			}
		}

		c.tick = function() {
			if (!env.alive()) {
				if (c.fast) { env.poll.remove(c.fast); c.fast = null; }
				return Promise.resolve();
			}
			return env.refresh();
		};

		/* v: {reach, readable, networks, write, active, click}, from the view's read */
		c.update = function(v) {
			c.v = v;
			var k = v.click || NO_CLICK;
			c.act = nextAct(c.act, v, k, late());
			if (c.act.state === 'idle' && v.active !== true && v.reach && k.state === 'running' && c.visible()) {
				/* a page opened while a click's tries run keeps waiting for the rest */
				c.act = { state: 'trying', msg: '' };
				c.t0 = Date.now();
			}
			loop();
			paint();
		};

		/* R131: the click checks 4G and starts the tries in the background; the router may refuse (R131a) */
		c.click = function() {
			if (waiting() || !c.visible())
				return Promise.resolve();
			c.act = { state: 'busy', msg: '' };
			paint();
			return write(rpcNow, []).then(function(r) {
				if (!env.alive())
					return;
				if (r.ok) {
					c.act = { state: 'trying', msg: '' };
					c.t0 = Date.now();
				} else {
					var msg = r.error === 'lte' ? TXT.refLte : r.error === 'busy' ? TXT.refBusy :
						r.error === 'active' ? TXT.refActive : TXT.failed;
					c.act = { state: 'refused', msg: msg };
				}
				loop();
				paint();
				return env.refresh();
			});
		};

		btn.addEventListener('click', function() { return c.click(); });
		c.node = nodes.node;
		c.button = btn;
		paint();
		return c;
	}
});

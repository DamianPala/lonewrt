'use strict';
'require baseclass';
'require rpc';
'require ui';

/* What the page Network > Backup Wi-Fi and Status > Internet share (SPEC R118 to R118e, R131 to R131k, R109a,
   R109c, R109d, D401, D422, D423). Everything goes through the rpcd plugin `lw-wifi-backup` (B1, B6), called
   with rpc.declare: `read` (read) and `add`, `remove`, `move`, `edit`, `scan`, `now`, `back`, `test` (write). The page
   never gets a saved password and sends one only in `add` and `edit` (R118, R118f, R120), as hex. The block of R131 and R131g,
   the button `Use backup Wi-Fi now` (with the question of R131e) or, while a network is in manual use, the
   button `Back to 4G`, is drawn here once for both views, and so is the dialog both views ask with. English
   only (R91d). Every value from the router is shown as literal text (R89a): children are arrays, never a lone
   string.

   Whether the session may write is asked of the router once, with the page's load: `session access` for the
   write part of the group `lw-wifi-backup`; an error or `false` means read only (R131d). */

var GROUP = 'lw-wifi-backup';
var FAST_S = 5;
/* R118c: a scan that gives no answer within 30 s failed */
var SCAN_S = 32;
/* R131g: `back` waits up to 28 s on the router, longer than LuCI's 20 s for a call */
var BACK_S = 32;
/* R131: the page promises a result within 3 min; after that it says so */
var LIMIT_MS = 180000;
/* R131g: a leave takes up to 30 s; after 90 s the page stops waiting for it */
var LEAVE_LIMIT_MS = 90000;

var TXT = {
	useNow: 'Use backup Wi-Fi now',
	back: 'Back to 4G',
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
	allfailList: 'None of the saved networks works right now:',
	/* R131g */
	leaving: 'Leaving backup Wi-Fi…',
	backOn: 'Back on 4G.',
	leaveFail: 'Leaving backup Wi-Fi failed. The router tries again within 5 minutes.',
	backDown: '4G is down now. Back to 4G works once 4G is back.',
	/* R131e: the question; its title is static (a dialog title holds no value from the router, R89a) */
	askTitle: 'Use backup Wi-Fi anyway?',
	askBody: '4G works now. The router uses the first saved network that works and stays on it until you click Back to 4G, the router restarts or that network stops working. Devices on its 2.4 GHz Wi-Fi reconnect.',
	askOk: 'Use backup Wi-Fi',
	cancel: 'Cancel',
	/* the hints under the buttons (mockup v2: they follow whether 4G works) */
	hintLte: '4G works, so this asks first. It moves the router to the first saved network that works, in the order below, until you click Back to 4G. Devices on this router\'s 2.4 GHz Wi-Fi may briefly disconnect.',
	hintLteInet: ' that works, until you click Back to 4G. Devices on this router\'s 2.4 GHz Wi-Fi may briefly disconnect.',
	hintBack: 'Leaves the backup network now; the internet goes through 4G again. Devices on this router\'s 2.4 GHz Wi-Fi may briefly disconnect.'
};

/* the block's styles: the layout of the page and of Status > Internet differ, this block is the same */
var CSS = [
	'.lwbk { display: flex; flex-direction: column; gap: 8px; max-width: 760px }',
	'.lwbk p { margin: 0 }',
	'.lwbk .lwbk-btns { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 10px }',
	'.lwbk .lwbk-status, .lwbk .lwbk-note { overflow-wrap: anywhere }',
	/* an empty live region still takes one flex gap and would push the note 10 px further right; pulling it left
	   (not the note) keeps it inside a 360 px screen when the button fills the line */
	'.lwbk .lwbk-status:empty { margin-left: -10px }',
	'.lwbk .lwbk-hint { font-size: 12px; opacity: .85; overflow-wrap: anywhere }',
	'.lwbk .lwbk-out { list-style: none; margin: 0; padding: 0; display: grid; gap: 2px }',
	'.lwbk .lwbk-out:empty { display: none }',
	/* cascade.css greys every li (--text-color-medium, 3.95:1); the reasons are the page's answer, so they keep body text */
	'.lwbk .lwbk-out li { color: inherit }',
	'.lwbk .lwbk-name { font-weight: 600; overflow-wrap: anywhere; unicode-bidi: isolate }',
	'@media (max-width: 600px) {',
	'.lwbk .lwbk-btns .btn { flex: 1 1 100%; min-height: 44px; padding: 0 16px; display: inline-flex; align-items: center; justify-content: center }',
	'.lwbk-modal > .right { display: flex; gap: 8px }',
	'.lwbk-modal > .right .btn { flex: 1 1 0; min-height: 44px }',
	'}'
].join('\n');

/* R122a: the colour backs the words of an outcome and never stands alone */
var OUTCOME_CLASS = {
	'In use': 'lwi-ok',
	'Connection lost': 'lwi-warn',
	'Test passed': 'lwi-ok',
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
var rpcEdit = rpc.declare({ object: GROUP, method: 'edit', params: [ 'ssid_hex', 'password_hex' ], expect: { '': {} }, reject: true });
var rpcRemove = rpc.declare({ object: GROUP, method: 'remove', params: [ 'ssid_hex' ], expect: { '': {} }, reject: true });
var rpcMove = rpc.declare({ object: GROUP, method: 'move', params: [ 'ssid_hex', 'direction' ], expect: { '': {} }, reject: true });
var rpcScan = rpc.declare({ object: GROUP, method: 'scan', expect: { '': {} }, reject: true });
var rpcNow = rpc.declare({ object: GROUP, method: 'now', params: [ 'confirm' ], expect: { '': {} }, reject: true });
var rpcBack = rpc.declare({ object: GROUP, method: 'back', expect: { '': {} }, reject: true });
var rpcTest = rpc.declare({ object: GROUP, method: 'test', params: [ 'ssid_hex' ], expect: { '': {} }, reject: true });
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
var NO_JOB = { state: 'none', result: '', ssid_hex: '', at: 0 };
var HEX = /^([0-9a-f]{2}){1,32}$/;

function normClick(c) {
	if (!c || typeof c !== 'object' || (c.state !== 'running' && c.state !== 'done'))
		return NO_CLICK;
	return { state: c.state, result: (c.result === 'in_use' || c.result === 'none' || c.result === 'error') ? c.result : '', at: +c.at || 0 };
}

/* R131g, R131j: the router's record of a leave or a test: `read.back` and `read.test` */
function normJob(j, results) {
	if (!j || typeof j !== 'object' || (j.state !== 'running' && j.state !== 'done'))
		return NO_JOB;
	return { state: j.state, result: results.indexOf(j.result) >= 0 ? j.result : '', ssid_hex: HEX.test(str(j.ssid_hex)) ? j.ssid_hex : '', at: +j.at || 0 };
}

function normNetwork(n) {
	if (!n || typeof n !== 'object' || !HEX.test(str(n.ssid_hex)))
		return null;
	return { name: str(n.name), ssid_hex: n.ssid_hex, security: str(n.security),
		password: n.password === 'none' ? 'none' : 'saved', outcome: str(n.outcome) || 'Not tried yet' };
}

function failedList(state) {
	return { state: state, trying: false, click: NO_CLICK, networks: [], manual: false, leaving: false, back: NO_JOB, test: NO_JOB };
}

/* the one read of the list. It never rejects: `state` is `ok`, `unreadable` (the router said the list cannot be
   read, R118e) or `failed` (no answer, or an answer that is not the list; the page then says the same) */
function readList() {
	return Promise.resolve().then(function() {
		return rpcRead();
	}).then(function(r) {
		if (r && r.ok === true && Array.isArray(r.networks))
			return { state: 'ok', trying: r.trying === true, click: normClick(r.click), manual: r.manual === true, leaving: r.leaving === true,
				back: normJob(r.back, ['ok', 'failed', 'busy']), test: normJob(r.test, ['passed', 'failed', 'error']),
				networks: r.networks.map(normNetwork).filter(function(n) { return n !== null; }) };
		if (r && r.ok === false && r.error === 'list-unreadable')
			return failedList('unreadable');
		return failedList('failed');
	}, function() {
		return failedList('failed');
	});
}

/* a write: `{ok: true, result?}` or `{ok: false, error: <word of the plugin>}`; a call that fails or answers with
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

/* LuCI's limit for a call is 20 s; the scan and the leave wait longer on the router. rpc.js takes L.env.rpctimeout
   when a call is made, so the page raises it around that one call and puts it back at once: no other call gets it */
function longWrite(seconds, fn, args) {
	return write(function() {
		var env = (typeof L !== 'undefined' && L.env && typeof L.env === 'object') ? L.env : null, was;
		if (!env)
			return fn.apply(null, arguments);
		was = env.rpctimeout;
		env.rpctimeout = Math.max(was || 0, seconds);
		try {
			return fn.apply(null, arguments);
		} finally {
			env.rpctimeout = was;
		}
	}, args);
}

/* R118c: the scan's networks, or `{ok: false}`. The router gives each network's `dbm` and its `quality`, iwinfo's
   dBm + 110 held between 0 and 70 (B6); the icon of the page follows the quality, the text the dBm */
function scan() {
	return longWrite(SCAN_S, rpcScan, []).then(function(r) {
		if (!r.ok || !Array.isArray(r.networks))
			return { ok: false, error: r.error || 'scan-failed', networks: [] };
		var list = r.networks.filter(function(n) {
			return n && typeof n === 'object' && HEX.test(str(n.ssid_hex)) && typeof n.name === 'string' && Number.isInteger(n.dbm);
		}).map(function(n) {
			var q = (Number.isInteger(n.quality) && n.quality >= 0 && n.quality <= 70) ? n.quality : Math.max(0, Math.min(70, n.dbm + 110));
			return { ssid_hex: n.ssid_hex, name: n.name, dbm: n.dbm, quality: q, security: str(n.security), saved: n.saved === true };
		});
		return { ok: true, networks: list };
	});
}

/* the icon file of Network > Wireless's render_signal_badge for a quality of 0 to 70: its percent is
   Math.floor(100 / 70 * quality), with the steps at 25, 50 and 75 % (R118c, D424) */
function signalIcon(quality) {
	var pct = quality > 0 ? Math.floor(100 / 70 * quality) : 0;
	return pct === 0 ? '000-000' : pct < 25 ? '000-025' : pct < 50 ? '025-050' : pct < 75 ? '050-075' : '075-100';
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

/* runbook 8: Tab stays inside the dialog */
function trap(ev) {
	if (ev.key !== 'Tab')
		return;
	var f = [].filter.call(ev.currentTarget.querySelectorAll('input, button'), function(x) { return !x.disabled; });
	if (!f.length)
		return;
	var i = f.indexOf(document.activeElement);
	if (ev.shiftKey && i <= 0) {
		ev.preventDefault();
		f[f.length - 1].focus();
	} else if (!ev.shiftKey && i === f.length - 1) {
		ev.preventDefault();
		f[0].focus();
	}
}

/* A question with `Cancel` and one button more (runbook 8): a static title, the dialog named by it, `Cancel` first
   and focused, Escape cancels (ui.js clicks the first `.right > button`), Tab stays inside, the focus goes back to
   o.back() on every close but the confirmation, and a dialog that goes some other way than by its buttons counts
   as cancelled. o: title, children (nodes above the buttons), okLabel, back() (the node to focus), onOk(), onCancel(),
   cls (one class name for the dialog) */
function dialog(o) {
	var closed = false, obs = null, dlg;
	function close(how) {
		if (closed)
			return;
		closed = true;
		if (obs)
			obs.disconnect();
		if (how !== 'other')
			ui.hideModal();
		/* ui.hideModal() leaves the last dialog's content in the page, hidden */
		while (dlg.firstChild)
			dlg.removeChild(dlg.firstChild);
		if (how === 'ok') {
			if (o.onOk)
				o.onOk();
			return;
		}
		/* onCancel first: it makes the button usable again, and a disabled button takes no focus */
		if (o.onCancel)
			o.onCancel();
		var el = o.back ? o.back() : null;
		if (el && !el.disabled)
			el.focus();
	}
	var cancel = E('button', { 'type': 'button', 'class': 'btn', 'data-lw': 'mcancel', 'data-k': 'mcancel', 'click': function() { close('cancel'); } }, [TXT.cancel]);
	var ok = E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-action important', 'data-lw': 'mok', 'data-k': 'mok',
		'click': function() { close('ok'); } }, [o.okLabel]);
	dlg = ui.showModal(o.title, (o.children || []).concat([E('div', { 'class': 'right' }, [cancel, ' ', ok])]), o.cls || 'lwbk-modal');
	var h4 = dlg.querySelector('h4');
	if (h4)
		h4.setAttribute('id', 'lwbk-mt');
	dlg.setAttribute('aria-labelledby', 'lwbk-mt');
	if (!dlg.lwbkTrap) {
		dlg.lwbkTrap = true;
		dlg.addEventListener('keydown', trap);
	}
	if (window.MutationObserver) {
		obs = new window.MutationObserver(function() {
			if (!document.body.classList.contains('modal-overlay-active'))
				close('other');
		});
		obs.observe(document.body, { attributes: true, attributeFilter: ['class'] });
	}
	cancel.focus();
	return { close: close };
}

/* the nodes of the block of R131: the button row, the reasons of a failed try and the hint */
function blockNodes() {
	var use = E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-action important', 'data-lw': 'usenow', 'data-k': 'usenow' }, [TXT.useNow]);
	var back = E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-action important', 'data-lw': 'back4g', 'data-k': 'back4g' }, [TXT.back]);
	var status = E('span', { 'class': 'lwbk-status', 'role': 'status', 'aria-live': 'polite', 'data-lw': 'usenow-status' });
	var note = E('span', { 'class': 'lwbk-note', 'data-lw': 'back4g-note' });
	var btns = E('div', { 'class': 'lwbk-btns' }, [use, status]);
	var out = E('ul', { 'class': 'lwbk-out', 'data-lw': 'usenow-out' });
	var hint = E('p', { 'class': 'lwbk-hint', 'data-lw': 'usenow-hint' });
	var node = E('div', { 'class': 'lwbk', 'data-lw': 'usenow-block' }, [btns, out, hint]);
	return { use: use, back: back, status: status, note: note, btns: btns, out: out, hint: hint, node: node };
}

/* R131, R131e, R131g: the words under the button */
function hintParts(mode, lte, env, inet) {
	var link = inet ? E('a', { 'href': env.href, 'data-lw': 'manage' }, ['Network › Backup Wi-Fi']) : null;
	if (mode === 'back')
		return lte ? [TXT.hintBack] : [];
	if (lte)
		return inet ? ['4G works, so this asks first. It moves the router to the first network of ', link, TXT.hintLteInet] : [TXT.hintLte];
	return inet ? ['Tries the saved networks of ', link, ' now, instead of waiting up to 10 minutes. Devices on this router\'s 2.4 GHz Wi-Fi may briefly disconnect.'] :
		['Tries the saved networks now, in the order below, instead of waiting up to 10 minutes. Devices on this router\'s 2.4 GHz Wi-Fi may briefly disconnect.'];
}

function statusText(a, inet) {
	switch (a.state) {
	case 'busy': return a.confirm ? TXT.trying : TXT.checking;
	case 'trying': return TXT.trying;
	case 'stale': return TXT.stale;
	case 'timeout': return TXT.timeout;
	case 'allfail': return inet ? TXT.allfailList : TXT.allfail;
	case 'refused': return a.msg;
	case 'leaving': return a.stale ? TXT.stale : TXT.leaving;
	case 'leavefail': return TXT.leaveFail;
	case 'backon': return TXT.backOn;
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

/* R131g: where a leave goes after a read of the view. While the call is out it decides; afterwards the router's own
   record does (`back`), and a network that is no longer in use and no longer being left is a leave that worked. A page
   that lost the router says so, and a leave that gives no outcome ends after 90 s */
function nextLeaving(a, v, late) {
	if (a.call)
		return a;
	if (v.back && v.back.state === 'done' && v.back.result === 'busy')
		return { state: 'refused', msg: TXT.refBusy, leave: true };
	if (v.reach && v.active !== true && v.leaving !== true)
		return { state: 'backon', fresh: true };
	if (v.back && v.back.state === 'done' && v.back.result === 'failed' && v.active === true)
		return { state: 'leavefail' };
	if (late)
		return { state: 'timeout', msg: '', leave: true };
	return { state: 'leaving', call: false, stale: !v.reach };
}

/* R131: where a wait goes after a read of the view: the click's outcome from the router (`click`); a page that lost
   the router says so and ends the wait after 3 min. Any other state stays */
function nextAct(a, v, k, late) {
	if (a.state === 'leaving')
		return nextLeaving(a, v, late);
	/* a leave that gave no outcome in time stays said until the router shows the network gone */
	if (a.state === 'refused' && a.leave === true)
		return (v.reach && v.active !== true) ? { state: 'idle', msg: '' } : a;
	if (a.state === 'timeout' && a.leave === true)
		return (v.reach && v.active !== true && v.leaving !== true) ? { state: 'backon', fresh: true } : a;
	/* `fresh` is set once a read after the leave came in: before it, the view's data may still show the network in use */
	if (a.state === 'backon')
		return (v.active === true && a.fresh === true) ? { state: 'idle', msg: '' } : a;
	if (a.state === 'leavefail')
		return (v.active === true && v.manual === true) ? a : { state: 'idle', msg: '' };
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
	trap: trap,
	dialog: dialog,
	signalIcon: signalIcon,
	add: function(ssidHex, security, password) { return write(rpcAdd, [ssidHex, security, hexOf(password)]); },
	edit: function(ssidHex, password) { return write(rpcEdit, [ssidHex, hexOf(password)]); },
	remove: function(ssidHex) { return write(rpcRemove, [ssidHex]); },
	move: function(ssidHex, direction) { return write(rpcMove, [ssidHex, direction]); },
	/* R131j: `started`, or a refusal word (`busy`, `active`, `down`, `none`); a call that fails is `write-failed` */
	test: function(ssidHex) { return write(rpcTest, [ssidHex]); },

	outcomeClass: function(outcome) {
		return OUTCOME_CLASS[outcome] || '';
	},

	/* R131, R131g: the block of the button, for the page (where = 'page') and for Status > Internet (where = 'internet').
	   env: poll (LuCI's), alive() while the view is there, refresh() the view's own read, which ends in update(),
	   href the address of the page (for the hint on Status > Internet). One node for the life of the view: the
	   view puts it in its place when visible() says so. */
	create: function(env, where) {
		var c = { v: null, act: { state: 'idle', msg: '' }, t0: 0, fast: null, shown: '', hintKey: '', wasWaiting: false };
		var inet = (where === 'internet'), nodes = blockNodes(env);

		/* the button that shows: `Back to 4G` while a network is in manual use or a leave is on, else `Use backup Wi-Fi now` */
		function backMode() {
			var a = c.act.state;
			return a === 'leaving' || a === 'leavefail' || (!!c.v && c.v.active === true && c.v.manual === true);
		}

		function waiting() {
			var a = c.act.state;
			return a === 'busy' || a === 'trying' || a === 'stale' || a === 'leaving' || a === 'ask';
		}

		function late() {
			return Date.now() - c.t0 >= (c.act.state === 'leaving' ? LEAVE_LIMIT_MS : LIMIT_MS);
		}

		/* R131: the button shows while the list holds a network and none is in use; R131g: `Back to 4G` while one is in
		   manual use; R131d: only with write access */
		c.visible = function() {
			var v = c.v, a = c.act.state;
			if (!v || v.write !== true)
				return false;
			if (backMode())
				return true;
			if (v.active === true)
				return false;
			/* a wait that lost the router keeps its words and its end (R122b, R131c) */
			if (a === 'busy' || a === 'trying' || a === 'stale' || a === 'timeout' || a === 'ask')
				return true;
			return v.readable === true && v.networks.length > 0;
		};

		/* the page's own buttons (Test) wait while this block does */
		c.busy = waiting;

		function paint() {
			var a = c.act, v = c.v || {}, mode = backMode() ? 'back' : 'use', lte = v.lte === true;
			var spin = (a.state === 'busy' || a.state === 'trying' || a.state === 'stale' || a.state === 'leaving');
			var down = (mode === 'back' && !lte && !spin), text = statusText(a, inet);
			var btn = (mode === 'back') ? nodes.back : nodes.use;
			btn.disabled = spin || a.state === 'ask' || down || (mode === 'use' && v.testing === true);
			btn.classList.toggle('spinning', spin);
			if (c.shown !== mode) {
				c.shown = mode;
				fill(nodes.btns, [btn, nodes.status, nodes.note]);
			}
			fill(nodes.note, down ? [document.createTextNode(TXT.backDown)] : []);
			fill(nodes.status, text ? [document.createTextNode(text)] : []);
			fill(nodes.out, (inet && a.state === 'allfail' && v.networks) ? reasonLines(v.networks) : []);
			var key = mode + (lte ? 'l' : '') + (down ? 'd' : '');
			if (c.hintKey !== key) {
				c.hintKey = key;
				fill(nodes.hint, hintParts(mode, lte, env, inet).map(function(p) { return (typeof p === 'string') ? document.createTextNode(p) : p; }));
			}
			nodes.hint.hidden = (nodes.hint.firstChild === null);
			nodes.node.setAttribute('data-mode', mode);
			/* the page's own buttons wait while this block does: tell the view when that changes */
			if (c.wasWaiting !== waiting()) {
				c.wasWaiting = waiting();
				if (env.changed)
					env.changed();
			}
		}

		/* while the tries or a leave run, read again every FAST_S seconds; the view's own poll does the rest */
		function loop() {
			var s = c.act.state, want = (s === 'trying' || s === 'stale' || (s === 'leaving' && !c.act.call));
			if (want && !c.fast) {
				c.fast = function() { return c.tick(); };
				env.poll.add(c.fast, FAST_S);
			} else if (!want && c.fast) {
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

		/* v: {reach, readable, networks, write, active, click, manual, lte, leaving, back, testing}, from the view's read */
		c.update = function(v) {
			c.v = v;
			var k = v.click || NO_CLICK;
			c.act = nextAct(c.act, v, k, late());
			if (c.act.state === 'idle' && v.active !== true && v.reach && k.state === 'running' && c.visible()) {
				/* a page opened while a click's tries run keeps waiting for the rest */
				c.act = { state: 'trying', msg: '' };
				c.t0 = Date.now();
			}
			if (c.act.state === 'idle' && v.reach && v.leaving === true && v.write === true) {
				/* a page opened while a leave runs keeps waiting for it */
				c.act = { state: 'leaving', call: false, msg: '' };
				c.t0 = Date.now();
			}
			loop();
			paint();
		};

		/* R131: the router may refuse the start (R131a), and answers `started` once the tries run in the background */
		function started(r) {
			if (!env.alive())
				return Promise.resolve();
			if (r.ok) {
				c.act = { state: 'trying', msg: '' };
				c.t0 = Date.now();
			} else {
				var msg = r.error === 'busy' ? TXT.refBusy : r.error === 'active' ? TXT.refActive : TXT.failed;
				c.act = { state: 'refused', msg: msg };
			}
			loop();
			paint();
			return env.refresh();
		}

		/* R131e: the owner confirmed; the router does not check 4G again and tries the networks, which then stay in use */
		function confirmed() {
			c.act = { state: 'busy', msg: '', confirm: true };
			paint();
			return write(rpcNow, [true]).then(started);
		}

		function ask() {
			c.act = { state: 'ask', msg: '' };
			paint();
			dialog({ title: TXT.askTitle, children: [E('p', { 'data-lw': 'mbody' }, [TXT.askBody])], okLabel: TXT.askOk,
				back: function() { return nodes.use; },
				onCancel: function() { c.act = { state: 'idle', msg: '' }; paint(); },
				onOk: confirmed });
		}

		/* R131: the click checks 4G and, with 4G offline, starts the tries in the background; with 4G online the router
		   answers `lte` and the page asks first (R131e) */
		c.click = function() {
			if (waiting() || !c.visible() || backMode())
				return Promise.resolve();
			c.act = { state: 'busy', msg: '' };
			paint();
			return write(rpcNow, []).then(function(r) {
				if (env.alive() && !r.ok && r.error === 'lte') {
					ask();
					return Promise.resolve();
				}
				return started(r);
			});
		};

		/* R131g: `Back to 4G`. `back` waits up to 28 s for the leave: `left` is a leave that worked, `started` one that goes
		   on. A call that gets no answer (a timeout, the device lost the 2.4 GHz Wi-Fi) is treated like `started`: the page
		   asks `read.back` and `read.leaving` until the leave settles */
		c.back = function() {
			if (waiting() || !c.visible() || !backMode() || !(c.v && c.v.lte === true))
				return Promise.resolve();
			c.act = { state: 'leaving', call: true, msg: '' };
			c.t0 = Date.now();
			paint();
			return longWrite(BACK_S, rpcBack, []).then(function(r) {
				if (!env.alive())
					return Promise.resolve();
				if (r.ok && r.result === 'left')
					c.act = { state: 'backon' };
				else if (r.error === 'failed')
					c.act = { state: 'leavefail' };
				else if (r.error === 'busy')
					c.act = { state: 'refused', msg: TXT.refBusy, leave: true };
				else if (r.error === 'none' || r.error === 'down')
					c.act = { state: 'idle', msg: '' };
				else
					c.act = { state: 'leaving', call: false, msg: '' };
				loop();
				paint();
				return env.refresh().then(function() {
					if (c.act.state === 'backon')
						c.act.fresh = true;
				});
			});
		};

		nodes.use.addEventListener('click', function() { return c.click(); });
		nodes.back.addEventListener('click', function() { return c.back(); });
		c.node = nodes.node;
		c.button = nodes.use;
		c.backButton = nodes.back;
		paint();
		return c;
	}
});

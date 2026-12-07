'use strict';
'require view';
'require dom';
'require poll';
'require ui';
'require lw.internet as lwi';
'require lw.backup as lwbk';

/* Network > Backup Wi-Fi (SPEC R118 to R118e, R131 to R131d, R122a, R109 to R109e, R89a, D401, D410 to D420).
   The list of up to 5 backup networks, a scan of the 2.4 GHz band, adding by name, the button `Use backup
   Wi-Fi now` (lw/backup.js) and, while a backup network carries the internet, the verdict of the Overview
   widget (lw/internet.js). Every change is saved at once, without a Save button (R118): the page asks the
   router, which saves it, and then reads the list again. The page never receives a password, and sends one
   only in `add` (R118, R120). A session without write access sees the list and the outcomes, no button, no
   scan and no form (R118e, R131d). The page reads again every POLL_S seconds while open; it ends its poll
   with the view. English only (R91d). Every value from the router is shown as literal text (R89a):
   children are arrays or text nodes, never a lone string. Dialogs are ui.showModal(..., 'lwb-modal'), with
   `.right` as a direct child of `.modal` so that LuCI's Escape cancels (runbook 8). */

var POLL_S = 30;
var SAVED_MS = 2500;
var MAX_LIST = 5;
/* an outcome of a change that the page makes after the router left the network in use: one more read */
var LEAVE_MS = 10000;

var CSS = [
	/* light values first; LuCI's dark mode ([data-darkmode="true"]) swaps them further down (R87, R109b) */
	'.lwb .lwb-sec { margin: 0 0 18px; display: flex; flex-direction: column; gap: 10px }',
	'.lwb .lwb-sec h3 { margin: 0 }',
	'.lwb .lwb-hint { font-size: 12px; opacity: .85; overflow-wrap: anywhere }',
	'.lwb .lwb-btns { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 10px }',
	'.lwb .lwb-status { overflow-wrap: anywhere }',
	'.lwb .lwb-lead { margin: 14px 0 18px; display: flex; flex-direction: column; gap: 8px; max-width: 760px }',
	'.lwb .lwb-list.table, .lwb .lwb-scan.table { max-width: 900px; margin-bottom: 0 }',
	'.lwb .lwb-list .th, .lwb .lwb-scan .th { font-weight: 700 }',
	'.lwb .lwb-n { width: 2.5em; font-variant-numeric: tabular-nums }',
	'.lwb .lwb-list .lwb-nm { width: 45% }',
	'.lwb .lwb-scan .lwb-nm { width: 60% }',
	'.lwb .lwb-sig, .lwb .lwb-pwc { white-space: nowrap }',
	'.lwb .lwb-acts { text-align: right; white-space: nowrap; width: 1% }',
	'.lwb .lwb-acts .btn + .btn { margin-left: 4px }',
	'.lwb .lwb-name, .lwb-modal .lwb-name { font-weight: 600; overflow-wrap: anywhere; unicode-bidi: isolate }',
	'.lwb .lwb-open, .lwb-modal .lwb-open { display: block; font-size: 12px; color: #8a5a00; overflow-wrap: anywhere }',
	'.lwb .lwb-note { display: block; font-size: 12px; overflow-wrap: anywhere }',
	'.lwb .lwb-saved { color: #1e7b34 }',
	'.lwb .lwb-err, .lwb-modal .lwb-err { color: #b3261e; overflow-wrap: anywhere }',
	'.lwb .lwb-form { max-width: 760px }',
	'.lwb .lwb-form .cbi-value { margin-bottom: 10px }',
	'.lwb .lwb-show, .lwb-modal .lwb-show { display: inline-flex; align-items: center; gap: 6px; min-height: 24px; padding: 4px 0; cursor: pointer }',
	'.lwb .lwb-offset { margin-left: 200px }',
	'.lwb-modal .cbi-value { margin-bottom: 6px }',
	'.lwb-modal > p { margin-bottom: .6em }',
	'[data-darkmode="true"] .lwb .lwb-open, [data-darkmode="true"] .lwb-modal .lwb-open { color: #f0c36d }',
	'[data-darkmode="true"] .lwb .lwb-saved { color: #6fd08c }',
	'[data-darkmode="true"] .lwb .lwb-err, [data-darkmode="true"] .lwb-modal .lwb-err { color: #ff8a80 }',
	/* narrow screens: our own stacking under a max-width query (runbook 12.1, 12.2, 12.7) */
	'@media (max-width: 600px) {',
	'.lwb .lwb-btns .btn { flex: 1 1 100%; min-height: 44px; padding: 0 16px; display: inline-flex; align-items: center; justify-content: center }',
	'.lwb .lwb-list.table, .lwb .lwb-scan.table, .lwb .lwb-list > tbody, .lwb .lwb-scan > tbody { display: block; width: 100% }',
	'.lwb .lwb-list .tr, .lwb .lwb-scan .tr { display: flex; flex-wrap: wrap; margin: 0; padding: 8px 0; border-top: 1px solid var(--border-color-medium) }',
	'.lwb .lwb-list .tr:last-child, .lwb .lwb-scan .tr:last-child { border-bottom: 1px solid var(--border-color-medium) }',
	'.lwb .lwb-list .tr.table-titles, .lwb .lwb-scan .tr.table-titles { display: none }',
	'.lwb .lwb-sig, .lwb .lwb-pwc { white-space: normal }',
	'.lwb .lwb-list .td, .lwb .lwb-scan .td { display: block; flex: 1 1 100%; width: auto; padding: 2px 10px; border-top: 0; overflow: visible; white-space: normal; text-align: left }',
	'.lwb .lwb-list .td.lwb-n { flex: 0 0 auto; padding-right: 0 }',
	'.lwb .lwb-list .td.lwb-n::after { content: "." }',
	'.lwb .lwb-list .td.lwb-nm { flex: 1 1 0; min-width: 0 }',
	'.lwb .td[data-l]::before { content: attr(data-l) ": "; font-weight: 700 }',
	'.lwb .lwb-acts { display: flex !important; gap: 6px; padding-top: 6px !important; width: auto }',
	'.lwb .lwb-acts:empty { display: none !important }',
	'.lwb .lwb-acts .btn { flex: 1 1 0; min-height: 44px; margin: 0 !important; display: inline-flex; align-items: center; justify-content: center }',
	'.lwb .lwb-offset { margin-left: 0 }',
	'.lwb .lwb-show, .lwb-modal .lwb-show { min-height: 44px }',
	'.lwb .lwb-form .cbi-value, .lwb-modal .cbi-value { display: block }',
	'.lwb .lwb-form .cbi-value-title, .lwb-modal .cbi-value-title { display: block; text-align: left; padding: 0 0 4px; font-weight: 700 }',
	'.lwb .lwb-form .cbi-value-field, .lwb-modal .cbi-value-field { margin-left: 0 }',
	'.lwb .lwb-form input[type="text"], .lwb .lwb-form input[type="password"], .lwb-modal input[type="text"], .lwb-modal input[type="password"] { width: 100% }',
	'.lwb-modal > .right { display: flex; gap: 8px }',
	'.lwb-modal > .right .btn { flex: 1 1 0; min-height: 44px }',
	'}'
].join('\n');

/* the texts of the spec, word for word */
var T = {
	openWarn: 'Open network: anyone nearby can read and change what is sent unencrypted.',
	pwSaved: 'Password saved',
	noPw: 'No password',
	hidden: 'Hidden networks cannot be used.',
	scanFail: 'Scan failed. Try again.',
	scanEmpty: 'No 2.4 GHz networks found.',
	unreadable: 'Saved networks cannot be read.',
	full: 'The list is full: up to 5 networks. Remove one before you add another.',
	readOnly: 'This account can only look at this page. Changing backup Wi-Fi needs write access.'
};

/* ours, where the spec asks for "a sentence that names the reason" (R118a) or leaves a state open; the
   wording was reviewed with the mockup */
var MSG = {
	empty: 'Enter the network\'s name.',
	long: 'This name is too long. Use at most 32 standard letters or digits (accented letters and emoji take more space).',
	badName: 'This name cannot be used.',
	dup: 'This network is already in the list.',
	pwlen: 'The password must have 8 to 63 characters.',
	pwchr: 'The password can use only plain English letters (A-Z, a-z), digits (0-9), spaces and common symbols such as ! @ # $ % (no accented letters, € or emoji).',
	ent: 'This network asks each person for their own login (Enterprise). Backup Wi-Fi can use only open networks and networks with one shared password.',
	wep: 'This network uses old security (WEP or WPA) that backup Wi-Fi does not support.',
	unsup: 'This network uses a kind of security that backup Wi-Fi does not support.',
	weak: 'Too weak right now: the router skips networks this weak until the signal is stronger.',
	write: 'The change could not be saved. The list stays as it was.',
	scanning: 'Scanning… This takes up to 30 seconds.',
	none: 'No backup networks saved yet. Add one below, from a scan or by its name.',
	noneRo: 'No backup networks saved.'
};

/* the words of `add`'s refusals (B1) as sentences */
var ADD_ERROR = {
	'list-full': T.full,
	'empty-name': MSG.empty,
	'long-name': MSG.long,
	'invalid-name': MSG.badName,
	'duplicate-name': MSG.dup,
	'password-length': MSG.pwlen,
	'password-characters': MSG.pwchr,
	'enterprise': MSG.ent,
	'legacy-security': MSG.wep,
	'unsupported-security': MSG.unsup,
	'list-unreadable': T.unreadable
};

/* which field of the form a refusal of `add` belongs to; the others (a full list, a failed save) belong to none */
var FIELD_OF = { 'empty-name': 'name', 'long-name': 'name', 'invalid-name': 'name', 'duplicate-name': 'name',
	'password-length': 'pw', 'password-characters': 'pw' };

var SECURITY = { open: 'Open', psk: 'WPA2', sae: 'WPA3', 'psk-sae': 'WPA2/WPA3', enterprise: 'Enterprise', wep: 'WEP', tkip: 'WPA (old)', unsupported: 'Not supported' };
var ADDABLE = { open: true, psk: true, sae: true, 'psk-sae': true };

function shown(a) { return a.filter(function(x) { return x != null; }); }

/* R118a: a refusal with its field, in the order of the spec, or null. The name is given with its hex (the bytes
   the router saves): a scan may list a name that is not UTF-8. A typed network that has a password is tried as
   WPA2 or WPA3 (R118a: mixed networks count as accepted) */
function validate(ctx, hex, pw) {
	var nets = ctx.list.networks;
	if (nets.length >= MAX_LIST)
		return [null, T.full];
	if (!hex)
		return ['name', MSG.empty];
	if (hex.length > 64)
		return ['name', MSG.long];
	if (nets.some(function(n) { return n.ssid_hex === hex; }))
		return ['name', MSG.dup];
	if (pw && !/^[\x20-\x7e]*$/.test(pw))
		return ['pw', MSG.pwchr];
	if (pw && (pw.length < 8 || pw.length > 63))
		return ['pw', MSG.pwlen];
	return null;
}

function notify(text) {
	ui.addNotification(null, E('p', {}, [text]), 'danger');
}

function btn(cls, key, label, extra) {
	var a = { 'type': 'button', 'class': 'btn ' + cls, 'data-lw': key, 'data-k': key };
	Object.keys(extra || {}).forEach(function(k) { a[k] = extra[k]; });
	return E('button', a, [label]);
}

/* ---------- the list ---------- */

function listSection(ctx) {
	var l = ctx.list, body;
	if (l.state !== 'ok') {
		body = [E('p', { 'data-lw': 'unreadable' }, [T.unreadable]), E('div', { 'class': 'lwb-btns' }, [
			btn('cbi-button cbi-button-action important' + (ctx.rereading ? ' spinning' : ''), 'reread', 'Try again',
				{ 'disabled': ctx.rereading ? '' : null, 'click': function() { return onReread(ctx); } })
		])];
	} else if (!l.networks.length) {
		body = [E('p', { 'data-lw': 'empty' }, [ctx.write ? MSG.none : MSG.noneRo])];
	} else {
		var busy = ctx.pending;
		var rows = l.networks.map(function(n, i) {
			var open = (n.password === 'none') ? [E('span', { 'class': 'lwb-open' }, [T.openWarn])] : [];
			var cells = [
				E('td', { 'class': 'td lwb-n' }, [String(i + 1)]),
				E('td', { 'class': 'td lwb-nm' }, [E('span', { 'class': 'lwb-name', 'data-lw': 'name' }, [n.name])].concat(open)),
				E('td', { 'class': 'td lwb-pwc', 'data-l': 'Password' }, [n.password === 'none' ? T.noPw : T.pwSaved]),
				E('td', { 'class': 'td', 'data-l': 'Last try' }, [E('span', { 'class': lwbk.outcomeClass(n.outcome), 'data-lw': 'outcome' }, [n.outcome])])
			];
			if (ctx.write)
				cells.push(E('td', { 'class': 'td lwb-acts' }, [
					btn('cbi-button cbi-button-action', 'up-' + n.ssid_hex, 'Up', { 'aria-label': 'Move ' + n.name + ' up', 'data-lw': 'up',
						'disabled': (i === 0 || busy) ? '' : null, 'click': function() { return onMove(ctx, n, 'up'); } }),
					btn('cbi-button cbi-button-action', 'down-' + n.ssid_hex, 'Down', { 'aria-label': 'Move ' + n.name + ' down', 'data-lw': 'down',
						'disabled': (i === l.networks.length - 1 || busy) ? '' : null, 'click': function() { return onMove(ctx, n, 'down'); } }),
					btn('cbi-button cbi-button-negative', 'remove-' + n.ssid_hex, 'Remove', { 'aria-label': 'Remove ' + n.name, 'data-lw': 'remove',
						'disabled': busy ? '' : null, 'click': function() { return askRemove(ctx, n); } })
				]));
			return E('tr', { 'class': 'tr', 'data-lw': 'row', 'data-ssid': n.ssid_hex }, cells);
		});
		var head = [E('th', { 'class': 'th' }, ['#']), E('th', { 'class': 'th' }, ['Network']), E('th', { 'class': 'th' }, ['Password']),
			E('th', { 'class': 'th' }, ['Last try'])];
		if (ctx.write)
			head.push(E('th', { 'class': 'th' }, ['']));
		body = [E('div', {}, [E('table', { 'class': 'table lwb-list', 'data-lw': 'list' }, [E('tr', { 'class': 'tr table-titles' }, head)].concat(rows)), ctx.st.list]),
			E('p', { 'class': 'lwb-hint' }, ['The router tries the networks from the top.' +
				(ctx.write ? ' Up to 5 networks. To change a password, remove the network and add it again.' : '')])];
	}
	return E('div', { 'class': 'cbi-section lwb-sec', 'data-lw': 'saved' }, [E('h3', { 'tabindex': '-1', 'data-k': 'h-list' }, ['Saved networks'])].concat(body));
}

/* ---------- the scan ---------- */

function scanRows(ctx) {
	var nets = ctx.list.networks, full = nets.length >= MAX_LIST;
	return ctx.scan.networks.map(function(n) {
		var saved = n.saved || nets.some(function(x) { return x.ssid_hex === n.ssid_hex; });
		var notes = [], act = [];
		if (n.security === 'enterprise')
			notes.push(E('span', { 'class': 'lwb-note' }, [MSG.ent]));
		else if (n.security === 'wep' || n.security === 'tkip')
			notes.push(E('span', { 'class': 'lwb-note' }, [MSG.wep]));
		else if (!ADDABLE[n.security])
			notes.push(E('span', { 'class': 'lwb-note' }, [MSG.unsup]));
		else if (saved)
			act.push(E('span', { 'class': 'lwi-muted' }, ['Saved']));
		else if (!full)
			act.push(btn('cbi-button cbi-button-action', 'scanadd-' + n.ssid_hex, 'Add',
				{ 'aria-label': 'Add ' + n.name, 'data-lw': 'scanadd', 'click': function() { return askScanAdd(ctx, n); } }));
		if (n.security === 'open')
			notes.push(E('span', { 'class': 'lwb-open' }, [T.openWarn]));
		if (n.signal === 'Weak')
			notes.push(E('span', { 'class': 'lwb-open' }, [MSG.weak]));
		return E('tr', { 'class': 'tr', 'data-lw': 'scanrow', 'data-ssid': n.ssid_hex }, [
			E('td', { 'class': 'td lwb-nm' }, [E('span', { 'class': 'lwb-name', 'data-lw': 'name' }, [n.name])].concat(notes)),
			E('td', { 'class': 'td lwb-sig', 'data-l': 'Signal' }, [n.signal]),
			E('td', { 'class': 'td lwb-sig', 'data-l': 'Security' }, [SECURITY[n.security] || SECURITY.unsupported]),
			E('td', { 'class': 'td lwb-acts' }, act)
		]);
	});
}

function scanSection(ctx) {
	var sc = ctx.scan, busy = (sc.state === 'busy'), done = (sc.state === 'done' || sc.state === 'empty');
	var table = [];
	if (sc.state === 'done') {
		if (ctx.list.networks.length >= MAX_LIST)
			table.push(E('p', { 'data-lw': 'full' }, [T.full]));
		table.push(E('table', { 'class': 'table lwb-scan', 'data-lw': 'scan-table' }, [
			E('tr', { 'class': 'tr table-titles' }, [E('th', { 'class': 'th' }, ['Network']), E('th', { 'class': 'th' }, ['Signal']),
				E('th', { 'class': 'th' }, ['Security']), E('th', { 'class': 'th' }, [''])])
		].concat(scanRows(ctx))));
	}
	return E('div', { 'class': 'cbi-section lwb-sec', 'data-lw': 'scansec' }, [
		E('h3', {}, ['Add from a scan']),
		E('p', {}, ['Lists the 2.4 GHz Wi-Fi networks in range now.']),
		E('div', { 'class': 'lwb-btns' }, [
			btn('cbi-button cbi-button-action' + (busy ? ' spinning' : ''), 'scan', done ? 'Scan again' : 'Scan',
				{ 'disabled': busy ? '' : null, 'click': function() { return onScan(ctx); } }),
			ctx.st.scan
		]),
		E('p', { 'class': 'lwb-hint', 'data-lw': 'hidden-note' }, [T.hidden])
	].concat(table));
}

/* ---------- Add by name ---------- */

function addSection(ctx) {
	var f = ctx.form;
	function field(id, key, type, value, fld, extra) {
		var bad = f.err && f.field === fld;
		var a = { 'type': type, 'id': id, 'data-k': key, 'data-lw': key, 'class': (fld === 'pw' ? 'cbi-input-password' : 'cbi-input-text') + (bad ? ' cbi-input-invalid' : ''),
			'autocomplete': fld === 'pw' ? 'new-password' : 'off', 'spellcheck': 'false', 'value': value,
			'input': function(ev) { f[fld === 'pw' ? 'pw' : 'name'] = ev.target.value; },
			'keydown': function(ev) { if (ev.key === 'Enter') { ev.preventDefault(); onAdd(ctx); } } };
		if (bad) {
			a['aria-invalid'] = 'true';
			a['aria-describedby'] = 'lwb-ferr';
		}
		Object.keys(extra || {}).forEach(function(k) { a[k] = extra[k]; });
		return E('input', a);
	}
	return E('div', { 'class': 'cbi-section lwb-sec lwb-form', 'data-lw': 'addsec' }, [
		E('h3', {}, ['Add by name']),
		E('p', {}, ['For a network that is not in range now, such as a phone hotspot that is off. The router looks for it on the 2.4 GHz band only.']),
		E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title', 'for': 'lwb-name' }, ['Network name']),
			E('div', { 'class': 'cbi-value-field' }, [field('lwb-name', 'f-name', 'text', f.name, 'name')])]),
		E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title', 'for': 'lwb-pw' }, ['Password']),
			E('div', { 'class': 'cbi-value-field' }, [
				field('lwb-pw', 'f-pw', f.show ? 'text' : 'password', f.pw, 'pw'),
				E('div', { 'class': 'cbi-value-description' }, ['Leave empty for an open network. 8 to 63 characters.']),
				E('label', { 'class': 'lwb-show' }, [E('input', { 'type': 'checkbox', 'id': 'lwb-showpw', 'data-k': 'f-show', 'checked': f.show ? '' : null,
					'change': function(ev) { f.show = ev.target.checked; ctx.focus = 'f-show'; paint(ctx); } }), ' Show password'])
			])]),
		E('div', { 'class': 'lwb-btns lwb-offset' }, [
			btn('cbi-button cbi-button-action important' + (f.busy ? ' spinning' : ''), 'add', 'Add network',
				{ 'disabled': f.busy ? '' : null, 'click': function() { return onAdd(ctx); } }),
			ctx.st.add
		]),
		E('p', { 'class': 'lwb-err lwb-offset', 'id': 'lwb-ferr', 'role': 'alert', 'data-lw': 'ferr' }, [f.err || ''])
	]);
}

/* ---------- the page ---------- */

function isActive(ctx) {
	return lwi.backupActive(ctx.info) || ctx.list.networks.some(function(n) { return n.outcome === 'In use'; });
}

/* what the block of R131 needs from this page's read */
function blockView(ctx) {
	return { reach: ctx.list.state !== 'failed' && !ctx.list.lost, readable: ctx.list.state === 'ok', networks: ctx.list.networks, write: ctx.write,
		active: isActive(ctx), click: ctx.list.click };
}

/* R131, R128: the verdict while a backup network carries the internet, else the button */
function lead(ctx) {
	if (lwi.backupActive(ctx.info))
		return E('div', { 'data-lw': 'state' }, lwi.verdict(ctx.info, ctx.hrefs));
	return ctx.bk.visible() ? ctx.bk.node : null;
}

function paint(ctx) {
	var active = document.activeElement, prev = ctx.focus || (active && active.getAttribute && ctx.root.contains(active) ? active.getAttribute('data-k') : null);
	var ok = (ctx.list.state === 'ok'), order = (ok && ctx.list.networks.length) ? 'in the order below' : 'in your saved order';
	var top = lead(ctx);
	ctx.focus = null;
	dom.content(ctx.body, shown([
		E('p', { 'class': 'cbi-map-descr', 'data-lw': 'descr' }, ['Wi-Fi networks this router may use for internet while 4G does not work. When 4G stops working, the router tries them ' + order +
			' within about 10 minutes, uses the first that gives internet, and returns to 4G by itself when 4G works again.']),
		ctx.write ? null : E('div', { 'class': 'lwb-lead', 'data-lw': 'readonly' }, [E('p', {}, [T.readOnly])]),
		top ? E('div', { 'class': 'lwb-lead', 'data-lw': 'lead' }, [top]) : null,
		listSection(ctx),
		(ctx.write && ok) ? scanSection(ctx) : null,
		(ctx.write && ok) ? addSection(ctx) : null
	]));
	statuses(ctx);
	if (prev) {
		var el = ctx.root.querySelector('[data-k="' + prev + '"]');
		if (el && !el.disabled) {
			el.focus();
			if (el.setSelectionRange && el.type !== 'checkbox') {
				try { el.setSelectionRange(el.value.length, el.value.length); } catch { /* a field that takes no selection */ }
			}
		}
	}
}

/* the status regions stay in the page between repaints, so that a text put into one is announced (WCAG 4.1.3) */
function statuses(ctx) {
	var sc = ctx.scan.state;
	ctx.st.list.textContent = (ctx.saved === 'list') ? 'Saved' : '';
	ctx.st.add.textContent = (ctx.saved === 'add') ? 'Saved' : '';
	ctx.st.scan.textContent = (sc === 'busy') ? MSG.scanning : (sc === 'failed') ? T.scanFail : (sc === 'empty') ? T.scanEmpty :
		(ctx.saved === 'scan') ? 'Saved' : '';
	ctx.st.scan.className = 'lwb-status' + ((ctx.saved === 'scan' && sc !== 'busy') ? ' lwb-saved' : '');
}

/* a new change clears the old status at once (runbook 9.3) */
function clearSaved(ctx) {
	window.clearTimeout(ctx.savedTimer);
	ctx.saved = null;
	statuses(ctx);
}

/* R118: `Saved` beside the control that made the change for 2.5 s; a new change restarts the one timer */
function showSaved(ctx, where) {
	window.clearTimeout(ctx.savedTimer);
	ctx.saved = where;
	statuses(ctx);
	ctx.savedTimer = window.setTimeout(function() { ctx.saved = null; statuses(ctx); }, SAVED_MS);
}

/* what makes the page look different: a poll that finds the same state repaints nothing (a field being typed in
   and a focused button stay) */
function signature(ctx) {
	var b = ctx.info && ctx.info.backup, l = ctx.list;
	return JSON.stringify({ s: l.state, n: l.networks, w: ctx.write, a: isActive(ctx), v: ctx.bk.visible(),
		b: ctx.info && ctx.info.row !== 1 ? b : null, f: !!(ctx.info && ctx.info.row !== 1), since: ctx.info && ctx.info.since });
}

function apply(ctx, force) {
	ctx.bk.update(blockView(ctx));
	var sig = signature(ctx);
	if (sig === ctx.sig && !force)
		return;
	ctx.sig = sig;
	paint(ctx);
}

function alive(ctx) {
	return document.body.contains(ctx.root);
}

/* ---------- actions ---------- */

function reload(ctx) {
	return lwbk.read().then(function(l) {
		if (!alive(ctx))
			return;
		ctx.list = l;
		apply(ctx, true);
	});
}

function onReread(ctx) {
	if (ctx.rereading)
		return Promise.resolve();
	ctx.rereading = true;
	ctx.focus = 'reread';
	paint(ctx);
	return Promise.all([lwi.read(), lwbk.read()]).then(function(r) {
		ctx.rereading = false;
		if (!alive(ctx))
			return;
		ctx.info = r[0];
		ctx.list = r[1];
		ctx.focus = 'h-list';
		apply(ctx, true);
	});
}

/* Up and Down: one write, then the router's own list (R118) */
function onMove(ctx, n, dir) {
	if (ctx.pending)
		return Promise.resolve();
	ctx.pending = true;
	clearSaved(ctx);
	paint(ctx);
	return lwbk.move(n.ssid_hex, dir).then(function(r) {
		ctx.pending = false;
		if (!r.ok) {
			notify(MSG.write);
			return reload(ctx);
		}
		return lwbk.read().then(function(l) {
			if (!alive(ctx))
				return;
			ctx.list = l;
			var i = l.networks.findIndex(function(x) { return x.ssid_hex === n.ssid_hex; });
			var edge = (dir === 'up') ? (i <= 0) : (i === l.networks.length - 1);
			ctx.focus = (edge ? (dir === 'up' ? 'down-' : 'up-') : (dir === 'up' ? 'up-' : 'down-')) + n.ssid_hex;
			apply(ctx, true);
			showSaved(ctx, 'list');
		});
	});
}

function onScan(ctx) {
	if (ctx.scan.state === 'busy')
		return Promise.resolve();
	ctx.scan = { state: 'busy', networks: [] };
	ctx.focus = 'scan';
	paint(ctx);
	return lwbk.scan().then(function(r) {
		if (!alive(ctx))
			return;
		ctx.scan = r.ok ? { state: r.networks.length ? 'done' : 'empty', networks: r.networks } : { state: 'failed', networks: [] };
		ctx.focus = 'scan';
		paint(ctx);
	});
}

/* R118a: the typed network. With a password it is added at once; without one the person is asked first,
   because an open network is open to everyone nearby (D411) */
function onAdd(ctx) {
	var f = ctx.form;
	if (f.busy)
		return Promise.resolve();
	var err = validate(ctx, lwbk.hexOf(f.name), f.pw);
	f.err = err ? err[1] : null;
	f.field = err ? err[0] : null;
	if (err) {
		ctx.focus = (err[0] === 'pw') ? 'f-pw' : 'f-name';
		paint(ctx);
		return Promise.resolve();
	}
	if (!f.pw) {
		openModal(ctx, { kind: 'add', name: f.name, hex: lwbk.hexOf(f.name), security: 'open', open: true, typed: true, pw: '', back: 'add' });
		return Promise.resolve();
	}
	f.busy = true;
	ctx.focus = 'add';
	clearSaved(ctx);
	paint(ctx);
	return lwbk.add(lwbk.hexOf(f.name), 'psk-sae', f.pw).then(function(r) {
		f.busy = false;
		if (!alive(ctx))
			return;
		if (!r.ok) {
			f.err = ADD_ERROR[r.error] || MSG.write;
			f.field = FIELD_OF[r.error] || null;
			ctx.focus = 'add';
			return reload(ctx);
		}
		ctx.form = { name: '', pw: '', show: false, err: null, field: null, busy: false };
		ctx.focus = 'f-name';
		return reload(ctx).then(function() { showSaved(ctx, 'add'); });
	});
}

/* ---------- dialogs ---------- */

function askRemove(ctx, n) {
	if (ctx.pending)
		return;
	openModal(ctx, { kind: 'remove', name: n.name, hex: n.ssid_hex, pw: n.password !== 'none', inUse: n.outcome === 'In use',
		alone: ctx.list.networks.length === 1, back: 'remove-' + n.ssid_hex, err: null });
}

function askScanAdd(ctx, n) {
	openModal(ctx, { kind: 'add', name: n.name, hex: n.ssid_hex, security: n.security, open: n.security === 'open', pw: '', show: false,
		back: 'scanadd-' + n.ssid_hex, err: null });
}

function modalBody(ctx, m) {
	var err = m.err ? E('p', { 'class': 'lwb-err', 'id': 'lwb-merr', 'role': 'alert', 'data-lw': 'merr' }, [m.err]) : null;
	var busy = m.busy ? ' spinning' : '', dis = m.busy ? '' : null;
	var cancel = btn('', 'mcancel', 'Cancel', { 'click': function() { closeModal(ctx, true); } });
	if (m.kind === 'remove') {
		var tail = [];
		if (m.inUse)
			tail.push(E('p', {}, ['The router uses this network now and leaves it at once. ' + (m.alone ?
				'There are no other saved networks; until 4G is back, there is no internet.' :
				'It tries the other saved networks within 5 minutes; until one works, or 4G is back, there is no internet.')]),
			E('p', {}, ['If you opened this page remotely (not from your home network), you will lose access to this page too.']));
		return {
			title: 'Remove this network?',
			children: shown([E('p', { 'class': 'lwb-name', 'data-lw': 'mname' }, [m.name]),
				E('p', {}, [(m.pw ? 'The router forgets this network and its password.' : 'The router forgets this network.') + ' To use it again, add it again.'])
			].concat(tail, [err, E('div', { 'class': 'right' }, [cancel, ' ',
				btn('cbi-button cbi-button-negative important' + busy, 'mremove', 'Remove', { 'disabled': dis, 'click': function() { return doRemove(ctx); } })])]))
		};
	}
	var head = m.typed ? [E('p', {}, ['You left the password empty.'])] : [];
	var pw = m.open ? E('p', { 'class': 'lwb-open' }, [T.openWarn]) :
		E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title', 'for': 'lwb-mpw' }, ['Password']), E('div', { 'class': 'cbi-value-field' }, [
			E('input', { 'type': m.show ? 'text' : 'password', 'id': 'lwb-mpw', 'data-k': 'm-pw', 'data-lw': 'm-pw', 'autocomplete': 'new-password', 'value': m.pw || '',
				'class': 'cbi-input-password' + (m.errPw ? ' cbi-input-invalid' : ''), 'aria-invalid': m.errPw ? 'true' : null, 'aria-describedby': m.errPw ? 'lwb-merr' : null,
				'input': function(ev) { m.pw = ev.target.value; },
				'keydown': function(ev) { if (ev.key === 'Enter') { ev.preventDefault(); doAdd(ctx); } } }),
			E('div', { 'class': 'cbi-value-description' }, ['8 to 63 characters.']),
			E('label', { 'class': 'lwb-show' }, [E('input', { 'type': 'checkbox', 'id': 'lwb-mshow', 'data-k': 'm-show', 'checked': m.show ? '' : null,
				'change': function(ev) { m.show = ev.target.checked; m.focus = 'm-show'; drawModal(ctx); } }), ' Show password'])
		])]);
	return {
		title: m.typed ? 'Add without a password?' : 'Add a backup network',
		children: shown(head.concat([E('p', {}, ['Network: ', E('span', { 'class': 'lwb-name', 'data-lw': 'mname' }, [m.name])]), pw, err,
			E('div', { 'class': 'right' }, [cancel, ' ',
				btn('cbi-button cbi-button-action important' + busy, 'madd', 'Add network', { 'disabled': dis, 'click': function() { return doAdd(ctx); } })])]))
	};
}

/* runbook 8: the dialog is named, Tab stays inside it, Escape cancels (ui.js clicks the first `.right > button`) */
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

function drawModal(ctx) {
	var m = ctx.modal, body = modalBody(ctx, m), dlg = ui.showModal(body.title, body.children, 'lwb-modal');
	ctx.dlg = dlg;
	var h4 = dlg.querySelector('h4');
	if (h4)
		h4.setAttribute('id', 'lwb-mt');
	dlg.setAttribute('aria-labelledby', 'lwb-mt');
	if (!dlg.lwbTrap) {
		dlg.lwbTrap = true;
		dlg.addEventListener('keydown', trap);
	}
	var want = m.focus || (m.kind === 'remove' ? 'mcancel' : (m.open ? 'mcancel' : 'm-pw'));
	m.focus = null;
	var el = dlg.querySelector('[data-k="' + want + '"]');
	if (el && !el.disabled)
		el.focus();
}

/* ui.hideModal() leaves the last dialog's content in the page, hidden: a typed password must not stay there (R120) */
function hideDialog(ctx) {
	ui.hideModal();
	if (ctx.dlg)
		dom.content(ctx.dlg, []);
}

function openModal(ctx, m) {
	ctx.modal = m;
	drawModal(ctx);
}

/* one routine for Cancel, Escape and a dialog that goes some other way (runbook 8.3); the focus returns to the
   button that opened it, or to what replaces it */
function closeModal(ctx, hide) {
	var m = ctx.modal;
	if (!m || m.busy)
		return;
	ctx.modal = null;
	if (hide)
		ui.hideModal();
	if (ctx.dlg)
		dom.content(ctx.dlg, []);
	var el = ctx.root.querySelector('[data-k="' + m.back + '"]');
	if (el && !el.disabled)
		el.focus();
}

function doRemove(ctx) {
	var m = ctx.modal;
	if (!m || m.busy)
		return Promise.resolve();
	var idx = ctx.list.networks.findIndex(function(n) { return n.ssid_hex === m.hex; });
	m.busy = true;
	m.err = null;
	m.focus = 'mremove';
	clearSaved(ctx);
	drawModal(ctx);
	return lwbk.remove(m.hex).then(function(r) {
		m.busy = false;
		if (!alive(ctx))
			return;
		if (!r.ok) {
			m.err = MSG.write;
			m.focus = 'mcancel';
			drawModal(ctx);
			return;
		}
		ctx.modal = null;
		hideDialog(ctx);
		/* R118e: the router leaves the network in use at once; read again when it has had time to */
		if (m.inUse)
			window.setTimeout(function() { if (alive(ctx)) ctx.refresh(); }, LEAVE_MS);
		return lwbk.read().then(function(l) {
			if (!alive(ctx))
				return;
			ctx.list = l;
			var next = l.networks[Math.min(idx, l.networks.length - 1)];
			ctx.focus = next ? 'remove-' + next.ssid_hex : 'h-list';
			apply(ctx, true);
			showSaved(ctx, 'list');
		});
	});
}

/* R118, R118a: Add from the scan or the typed open network; a failed write keeps the dialog and what was typed (R118e) */
function doAdd(ctx) {
	var m = ctx.modal;
	if (!m || m.busy)
		return Promise.resolve();
	m.err = null;
	m.errPw = false;
	var err = (!m.open && !m.pw) ? ['pw', MSG.pwlen] : validate(ctx, m.hex, m.open ? '' : m.pw);
	if (err) {
		m.err = err[1];
		m.errPw = (err[0] === 'pw');
		m.focus = m.errPw ? 'm-pw' : 'mcancel';
		drawModal(ctx);
		return Promise.resolve();
	}
	m.busy = true;
	m.focus = 'madd';
	clearSaved(ctx);
	drawModal(ctx);
	return lwbk.add(m.hex, m.security, m.open ? '' : m.pw).then(function(r) {
		m.busy = false;
		if (!alive(ctx))
			return;
		if (!r.ok) {
			m.err = ADD_ERROR[r.error] || MSG.write;
			m.errPw = (r.error === 'password-length' || r.error === 'password-characters');
			m.focus = m.errPw ? 'm-pw' : 'madd';
			drawModal(ctx);
			return;
		}
		ctx.modal = null;
		hideDialog(ctx);
		var typed = m.typed;
		if (typed)
			ctx.form = { name: '', pw: '', show: false, err: null, field: null, busy: false };
		return lwbk.read().then(function(l) {
			if (!alive(ctx))
				return;
			ctx.list = l;
			var nx = ctx.scan.networks.filter(function(n) {
				return ADDABLE[n.security] && n.ssid_hex !== m.hex && !n.saved && !l.networks.some(function(x) { return x.ssid_hex === n.ssid_hex; });
			})[0];
			ctx.focus = typed ? 'f-name' : (nx && l.networks.length < MAX_LIST) ? 'scanadd-' + nx.ssid_hex : 'scan';
			apply(ctx, true);
			showSaved(ctx, typed ? 'add' : 'scan');
		});
	});
}

return view.extend({
	/* independent reads, none of which rejects: the list that cannot be read says so, a state that cannot be read
	   leaves out the verdict */
	load: function() {
		return Promise.all([lwi.read(), lwbk.read(), lwbk.canWrite()]).then(function(r) {
			return { info: r[0], list: r[1], write: r[2] };
		});
	},

	render: function(data) {
		var self = this;
		var ctx = { info: data.info, list: data.list, write: data.write === true, scan: { state: 'idle', networks: [] },
			form: { name: '', pw: '', show: false, err: null, field: null, busy: false }, modal: null, saved: null, sig: null,
			pending: false, rereading: false, focus: null, hrefs: { wwan: L.url('admin/network/network') },
			st: { list: E('span', { 'class': 'lwb-status lwb-saved', 'role': 'status', 'aria-live': 'polite', 'data-lw': 'saved-list' }),
				scan: E('span', { 'class': 'lwb-status', 'role': 'status', 'aria-live': 'polite', 'data-lw': 'scan-status' }),
				add: E('span', { 'class': 'lwb-status lwb-saved', 'role': 'status', 'aria-live': 'polite', 'data-lw': 'saved-add' }) } };
		ctx.body = E('div', { 'data-lw': 'body' });
		ctx.root = E('div', { 'class': 'lwi lwb', 'data-lw': 'page' }, [E('style', {}, [lwi.css + '\n' + lwbk.css + '\n' + CSS]), E('h2', {}, ['Backup Wi-Fi']), ctx.body]);
		/* R131: a refresh reads the list, the click's outcome and the verdict again */
		ctx.refresh = function() {
			return Promise.all([lwi.read(), lwbk.read()]).then(function(r) {
				if (!alive(ctx))
					return;
				ctx.info = r[0];
				/* runbook 3.6: a refresh with no answer keeps the last good list; `Saved networks cannot be read.` means
				   the router's own list (R118e), and while a click runs the block says the router does not answer */
				ctx.list = (r[1].state === 'failed' && ctx.list.state === 'ok') ? Object.assign({}, ctx.list, { lost: true }) : r[1];
				apply(ctx, false);
			});
		};
		ctx.bk = lwbk.create({ poll: poll, alive: function() { return alive(ctx); }, refresh: ctx.refresh, href: L.url('admin/network/backup-wifi') }, 'page');
		apply(ctx, true);
		/* a dialog that goes some other way than by its buttons (runbook 8.3) */
		if (window.MutationObserver)
			new window.MutationObserver(function() {
				if (ctx.modal && !ctx.modal.busy && !document.body.classList.contains('modal-overlay-active'))
					closeModal(ctx, false);
			}).observe(document.body, { attributes: true, attributeFilter: ['class'] });
		/* the poll goes with the view; a read that is out is not overtaken */
		ctx.seen = false;
		ctx.tick = function() {
			if (alive(ctx))
				ctx.seen = true;
			else if (ctx.seen) {
				poll.remove(ctx.tick);
				return Promise.resolve();
			}
			if (ctx.pending || ctx.rereading || (ctx.modal && ctx.modal.busy) || ctx.form.busy)
				return Promise.resolve();
			return self.lwRefresh(ctx);
		};
		poll.add(ctx.tick, POLL_S);
		return ctx.root;
	},

	lwRefresh: function(ctx) {
		return ctx.refresh();
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});

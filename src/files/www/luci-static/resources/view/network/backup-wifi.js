'use strict';
'require view';
'require dom';
'require poll';
'require ui';
'require lw.internet as lwi';
'require lw.backup as lwbk';

/* Network > Backup Wi-Fi (SPEC R118 to R118f, R131 to R131k, R122a, R109 to R109e, R89a, D401, D410 to D431).
   The list of up to 5 backup networks with a `Test` (R131j) and, beside a saved password, an `Edit` button (R118f), a scan of the 2.4 GHz band whose
   signal shows as LuCI's own icon and the dBm (R118c), adding by name, the button `Use backup Wi-Fi now` or,
   in manual use, `Back to 4G` (lw/backup.js) and, while a backup network carries the internet, the verdict
   of the Overview widget (lw/internet.js). Every change is saved at once, without a Save button (R118): the page asks the
   router, which saves it, and then reads the list again. The page never receives a password, and sends one
   only in `add` and `edit` (R118, R118f, R120). A session without write access sees the list and the outcomes, no button, no
   scan and no form (R118e, R131d). The page reads again every POLL_S seconds while open; it ends its poll
   with the view. English only (R91d). Every value from the router is shown as literal text (R89a):
   children are arrays or text nodes, never a lone string. Dialogs are ui.showModal(..., 'lwb-modal'), with
   `.right` as a direct child of `.modal` so that LuCI's Escape cancels (runbook 8). */

var POLL_S = 30;
var FAST_S = 5;
var SAVED_MS = 2500;
/* R131j: a test ends within 1 min; the page waits a little longer, then says so */
var TEST_LIMIT_MS = 75000;
/* R118c, R122: the router skips networks weaker than this */
var FLOOR_DBM = -80;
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
	'.lwb .lwb-list.table, .lwb .lwb-scan.table { max-width: 940px; margin-bottom: 0 }',
	'.lwb .lwb-list .th, .lwb .lwb-scan .th { font-weight: 700 }',
	'.lwb .lwb-n { width: 2.5em; font-variant-numeric: tabular-nums }',
	'.lwb .lwb-list .lwb-nm { width: 40% }',
	'.lwb .lwb-scan .lwb-nm { width: 55% }',
	'.lwb .lwb-sig, .lwb .lwb-pwc { white-space: nowrap }',
	'.lwb .lwb-scan .td { vertical-align: middle }',
	/* the badge of Network > Wireless's scan, as LuCI draws it; beside the dBm on every width (R118c) */
	'.lwb .lwb-badge { margin: 0; white-space: nowrap }',
	'.lwb .lwb-tstatus { margin: 0 0 8px; overflow-wrap: anywhere }',
	'.lwb .lwb-tstatus:empty { margin: 0 }',
	'.lwb .lwb-acts { text-align: right; white-space: nowrap; width: 1% }',
	'.lwb .lwb-acts .btn + .btn { margin-left: 4px }',
	/* room for LuCI's spinner, so the row buttons do not shift while a test runs */
	'.lwb .lwb-acts .btn[data-lw="test"] { min-width: 74px }',
	/* R118f: a row with no Edit keeps its place, so Up, Down and Test stand under those of the other rows */
	'.lwb .lwb-acts .btn[data-lw="edit"] { min-width: 54px }',
	'.lwb .lwb-acts .lwb-slot { display: inline-block; width: 54px; margin: 0 4px }',
	/* five row buttons leave the 940 px table too little for Last try: keep its short words on one line */
	'@media (min-width: 1000px) { .lwb .lwb-list [data-lw="outcome"] { display: inline-block; min-width: 8em } .lwb .lwb-list .th { white-space: nowrap } }',
	/* between the stacked cards and a wide table the five buttons would push the table past the screen */
	'@media (min-width: 601px) and (max-width: 700px) { .lwb .lwb-list .lwb-acts { white-space: normal } }',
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
	/* mobile.css stacks .ifacebadge into a column; the scan keeps the icon beside the dBm */
	'.lwb .lwb-scan .td.lwb-sig { display: flex; align-items: center; gap: 6px }',
	'.lwb .lwb-badge { display: inline-flex; flex-direction: row; align-items: center }',
	'.lwb .lwb-badge > img { margin: 0 }',
	'.lwb .lwb-acts { display: flex !important; flex-wrap: wrap; gap: 6px; padding-top: 6px !important; width: auto }',
	'.lwb .lwb-acts:empty { display: none !important }',
	'.lwb .lwb-acts .btn { flex: 1 1 60px; min-height: 44px; margin: 0 !important; padding: 0 8px; display: inline-flex; align-items: center; justify-content: center }',
	'.lwb .lwb-acts .btn[data-lw="test"], .lwb .lwb-acts .btn[data-lw="edit"] { min-width: 0 }',
	'.lwb .lwb-acts .lwb-slot { display: none }',
	'.lwb .lwb-offset { margin-left: 0 }',
	'.lwb .lwb-show, .lwb-modal .lwb-show { min-height: 44px }',
	'.lwb .lwb-form .cbi-value, .lwb-modal .cbi-value { display: block }',
	'.lwb .lwb-form .cbi-value-title, .lwb-modal .cbi-value label.cbi-value-title { display: block; text-align: left; padding: 0 0 4px; font-weight: 700 }',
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
	readOnly: 'This account can only look at this page. Changing backup Wi-Fi needs write access.',
	/* R131j */
	testDown: '4G is down now. Use backup Wi-Fi now tries and keeps a working network.',
	testTitle: 'Test this network?',
	testBody: 'The router\'s 2.4 GHz Wi-Fi goes off for up to 30 s and again briefly when the test ends, and its devices reconnect.',
	testHint: ' Test joins a network once, says whether it works, and leaves it.',
	/* R131g: removing the network in manual use while 4G works */
	removeManual: 'The router uses this network now and leaves it at once; the internet goes back to 4G.',
	/* R118f */
	editTitle: 'Change password',
	editInUse: 'This network is in use or being tried now. Change its password later.',
	editGone: 'This network is no longer in the list.'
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
	testFail: 'The test did not finish. Try again in a minute.',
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

/* the words of `edit`'s refusals (R118f): the password rule of `add`, plus the two states of the network. A word that is
   not here (an open network, a failed save) reads as a failed save */
var EDIT_ERROR = {
	'password-length': MSG.pwlen,
	'password-characters': MSG.pwchr,
	'list-unreadable': T.unreadable,
	'in-use': T.editInUse,
	'not-found': T.editGone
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
	var bad = pw ? pwCheck(pw) : null;
	return bad ? ['pw', bad] : null;
}

/* R118a: the password rule of `add` and `edit`: printable ASCII first, then 8 to 63 characters; a sentence or null */
function pwCheck(pw) {
	if (!/^[\x20-\x7e]*$/.test(pw))
		return MSG.pwchr;
	if (pw.length < 8 || pw.length > 63)
		return MSG.pwlen;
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

/* R131j: the one state the Test buttons and the block of R131 share: 4G online on LTE by the state, null when it cannot be read */
function lteOf(ctx) {
	return (ctx.info && ctx.info.ok !== false) ? ctx.info.lte_online === true : null;
}

/* R131j: a test of this page, or one the router runs (a page opened during it) */
function testBusy(ctx) {
	var s = ctx.test.state;
	return s === 'starting' || s === 'running' || s === 'stale' || ctx.list.test.state === 'running';
}

/* R131j: Test shows while no backup network is in use, with write access, on a list that can be read */
function testsShown(ctx) {
	return ctx.write && ctx.list.state === 'ok' && !isActive(ctx);
}

/* R131j: disabled while 4G is not online on LTE, a test or a click's tries run, or a leave is on */
function testOff(ctx) {
	return lteOf(ctx) !== true || testBusy(ctx) || ctx.bk.busy() || ctx.pending;
}

function rowButtons(ctx, n, i) {
	var l = ctx.list, busy = ctx.pending, out = [
		btn('cbi-button cbi-button-action', 'up-' + n.ssid_hex, 'Up', { 'aria-label': 'Move ' + n.name + ' up', 'data-lw': 'up',
			'disabled': (i === 0 || busy) ? '' : null, 'click': function() { return onMove(ctx, n, 'up'); } }),
		btn('cbi-button cbi-button-action', 'down-' + n.ssid_hex, 'Down', { 'aria-label': 'Move ' + n.name + ' down', 'data-lw': 'down',
			'disabled': (i === l.networks.length - 1 || busy) ? '' : null, 'click': function() { return onMove(ctx, n, 'down'); } })
	];
	if (testsShown(ctx)) {
		var mine = (ctx.test.state === 'starting' || ctx.test.state === 'running' || ctx.test.state === 'stale') && ctx.test.hex === n.ssid_hex;
		out.push(btn('cbi-button cbi-button-action' + (mine ? ' spinning' : ''), 'test-' + n.ssid_hex, 'Test', { 'aria-label': 'Test ' + n.name, 'data-lw': 'test',
			'disabled': testOff(ctx) ? '' : null, 'click': function() { return askTest(ctx, n); } }));
	}
	if (n.password === 'none') {
		out.push(E('span', { 'class': 'lwb-slot', 'aria-hidden': 'true' }));
	} else {
		/* R118f: off while the network is in use or being tried, by the list's outcome or by this page's own test of it */
		var tried = n.outcome === 'In use' || n.outcome === 'Trying now' || (testBusy(ctx) && ctx.test.hex === n.ssid_hex);
		out.push(btn('cbi-button cbi-button-action', 'edit-' + n.ssid_hex, 'Edit', { 'aria-label': 'Edit ' + n.name, 'data-lw': 'edit',
			'disabled': (tried || busy) ? '' : null, 'click': function() { return askEdit(ctx, n); } }));
	}
	out.push(btn('cbi-button cbi-button-negative', 'remove-' + n.ssid_hex, 'Remove', { 'aria-label': 'Remove ' + n.name, 'data-lw': 'remove',
		'disabled': busy ? '' : null, 'click': function() { return askRemove(ctx, n); } }));
	return out;
}

/* R128d, R122a: `In use` reads `Connection lost` while the router's Wi-Fi client has lost its connection to the network (R128c).
   Only the words change: the logic keeps the list's own outcome, so the buttons stay off for a network in use */
function outcomeText(ctx, n) {
	return (n.outcome === 'In use' && lwi.backupActive(ctx.info) && ctx.info.backup.connected === false) ? 'Connection lost' : n.outcome;
}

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
		var tests = testsShown(ctx);
		var rows = l.networks.map(function(n, i) {
			var open = (n.password === 'none') ? [E('span', { 'class': 'lwb-open' }, [T.openWarn])] : [];
			var cells = [
				E('td', { 'class': 'td lwb-n' }, [String(i + 1)]),
				E('td', { 'class': 'td lwb-nm' }, [E('span', { 'class': 'lwb-name', 'data-lw': 'name' }, [n.name])].concat(open)),
				E('td', { 'class': 'td lwb-pwc', 'data-l': 'Password' }, [n.password === 'none' ? T.noPw : T.pwSaved]),
				E('td', { 'class': 'td', 'data-l': 'Last try' }, [E('span', { 'class': lwbk.outcomeClass(outcomeText(ctx, n)), 'data-lw': 'outcome' }, [outcomeText(ctx, n)])])
			];
			if (ctx.write)
				cells.push(E('td', { 'class': 'td lwb-acts' }, rowButtons(ctx, n, i)));
			return E('tr', { 'class': 'tr', 'data-lw': 'row', 'data-ssid': n.ssid_hex }, cells);
		});
		var head = [E('th', { 'class': 'th' }, ['#']), E('th', { 'class': 'th' }, ['Network']), E('th', { 'class': 'th' }, ['Password']),
			E('th', { 'class': 'th' }, ['Last try'])];
		if (ctx.write)
			head.push(E('th', { 'class': 'th' }, ['']));
		/* R131j: the note stands above the list, only while Test buttons show; the progress line stands above the table too,
		   where five rows at 360 px would scroll it away */
		body = shown([(tests && lteOf(ctx) === false) ? E('p', { 'data-lw': 'testnote' }, [T.testDown]) : null,
			E('div', {}, shown([ctx.write ? ctx.st.test : null, E('table', { 'class': 'table lwb-list', 'data-lw': 'list' }, [E('tr', { 'class': 'tr table-titles' }, head)].concat(rows)), ctx.st.list])),
			E('p', { 'class': 'lwb-hint' }, ['The router tries the networks from the top.' +
				(ctx.write ? ' Up to 5 networks. To change a password, click Edit.' + (tests ? T.testHint : '') : '')])]);
	}
	return E('div', { 'class': 'cbi-section lwb-sec', 'data-lw': 'saved' }, [E('h3', { 'tabindex': '-1', 'data-k': 'h-list' }, ['Saved networks'])].concat(body));
}

/* ---------- the scan ---------- */

/* R118c, D424: the markup of LuCI's render_signal_badge (Network > Wireless): the icon of the quality's step and
   the dBm beside it. The image gets no alt text and the badge a title, because the dBm carries the value */
function badge(n) {
	return E('div', { 'class': 'ifacebadge lwb-badge', 'title': 'Signal ' + n.dbm + ' dBm', 'data-lw': 'badge' }, [
		E('img', { 'src': L.resource('icons/signal-' + lwbk.signalIcon(n.quality) + '.svg'), 'alt': '' }),
		E('span', {}, [' ', n.dbm + '\xa0dBm'])
	]);
}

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
		if (n.dbm < FLOOR_DBM)
			notes.push(E('span', { 'class': 'lwb-open' }, [MSG.weak]));
		return E('tr', { 'class': 'tr', 'data-lw': 'scanrow', 'data-ssid': n.ssid_hex }, [
			E('td', { 'class': 'td lwb-nm' }, [E('span', { 'class': 'lwb-name', 'data-lw': 'name' }, [n.name])].concat(notes)),
			E('td', { 'class': 'td lwb-sig', 'data-l': 'Signal' }, [badge(n)]),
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
		active: isActive(ctx), click: ctx.list.click, manual: isManual(ctx), lte: lteOf(ctx) === true, leaving: ctx.list.leaving,
		back: ctx.list.back, testing: testBusy(ctx) };
}

/* R131f: a backup network the owner chose with 4G working, by the state of the router */
function isManual(ctx) {
	return lwi.backupActive(ctx.info) && ctx.info.backup.manual === true;
}

/* R131, R128, R131g: the verdict while a backup network carries the internet, and the button: `Use backup Wi-Fi now`, or
   `Back to 4G` in manual use */
function lead(ctx) {
	var parts = [];
	if (lwi.backupActive(ctx.info))
		parts.push(E('div', { 'data-lw': 'state' }, lwi.verdict(ctx.info, ctx.hrefs)));
	if (ctx.bk.visible())
		parts.push(ctx.bk.node);
	return parts;
}

function paint(ctx) {
	var active = document.activeElement, prev = ctx.focus || (active && active.getAttribute && ctx.root.contains(active) ? active.getAttribute('data-k') : null);
	var ok = (ctx.list.state === 'ok'), order = (ok && ctx.list.networks.length) ? 'in the order below' : 'in your saved order';
	var top = lead(ctx);
	ctx.focus = null;
	dom.content(ctx.body, shown([
		E('p', { 'class': 'cbi-map-descr', 'data-lw': 'descr' }, ['Wi-Fi networks this router may use for internet while 4G does not work. When 4G stops working, the router tries them ' + order +
			' within about 10 minutes, uses the first that gives internet, and returns to 4G by itself when 4G works again. While 4G works, ' +
			lwbk.txt.useNow + ' moves the router to the first saved network that works, until you click ' + lwbk.txt.back + '.']),
		ctx.write ? null : E('div', { 'class': 'lwb-lead', 'data-lw': 'readonly' }, [E('p', {}, [T.readOnly])]),
		top.length ? E('div', { 'class': 'lwb-lead', 'data-lw': 'lead' }, top) : null,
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
	ctx.st.test.textContent = testText(ctx);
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
	var b = ctx.info && ctx.info.backup, l = ctx.list, t = ctx.test;
	return JSON.stringify({ s: l.state, n: l.networks, w: ctx.write, a: isActive(ctx), v: ctx.bk.visible(), m: isManual(ctx), lte: lteOf(ctx),
		b: ctx.info && ctx.info.row !== 1 ? b : null, f: !!(ctx.info && ctx.info.row !== 1), since: ctx.info && ctx.info.since, lost: ctx.info && ctx.info.lost,
		lv: l.leaving, bk: ctx.bk.busy(), tb: testBusy(ctx), t: [t.state, t.hex, t.msg, t.result] });
}

function apply(ctx, force) {
	testNext(ctx);
	ctx.bk.update(blockView(ctx));
	testLoop(ctx);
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

/* ---------- Test (R131j, D423) ---------- */

function netOf(ctx, hex) {
	return ctx.list.networks.filter(function(n) { return n.ssid_hex === hex; })[0] || null;
}

/* the one line above the list: the progress, then the outcome, spoken by a status region (WCAG 4.1.3) */
function testText(ctx) {
	var t = ctx.test, n = netOf(ctx, t.hex);
	switch (t.state) {
	case 'starting':
	case 'running': return 'Testing ' + t.name + '. This takes up to 1 minute. This page updates by itself.';
	case 'stale': return lwbk.txt.stale;
	case 'timeout': return lwbk.txt.timeout;
	case 'refused': return t.msg;
	case 'done': return t.result === 'error' ? MSG.testFail : n ? t.name + ': ' + outcomeText(ctx, n) + '.' : '';
	}
	return '';
}

/* R131j: where a test goes after a read. While the call is out it decides; afterwards the router's record `read.test`
   does. A page opened while a test runs keeps waiting for it. A page that lost the router says so, and a test that
   gives no outcome ends after a little more than its minute */
function testNext(ctx) {
	var t = ctx.test, j = ctx.list.test, late = Date.now() - t.t0 >= TEST_LIMIT_MS;
	if (t.state === 'starting')
		return;
	if (t.state === 'running' || t.state === 'stale' || t.state === 'timeout') {
		if (ctx.list.lost || ctx.list.state === 'failed')
			ctx.test = Object.assign({}, t, { state: late ? 'timeout' : 'stale' });
		/* the record the page held at the click is an older test's, also of the same network */
		else if (j.state === 'done' && j.ssid_hex === t.hex && j.at !== t.at0)
			ctx.test = Object.assign({}, t, { state: 'done', result: j.result });
		else
			ctx.test = Object.assign({}, t, { state: late ? 'timeout' : 'running' });
		return;
	}
	if (j.state === 'running' && j.ssid_hex && netOf(ctx, j.ssid_hex))
		ctx.test = { state: 'running', hex: j.ssid_hex, name: netOf(ctx, j.ssid_hex).name, msg: '', result: '', t0: Date.now() };
}

/* while a test runs, read again every FAST_S seconds; the page's own poll does the rest */
function testLoop(ctx) {
	var want = (ctx.test.state === 'running' || ctx.test.state === 'stale');
	if (want && !ctx.testFast) {
		ctx.testFast = function() {
			if (!alive(ctx)) {
				poll.remove(ctx.testFast);
				ctx.testFast = null;
				return Promise.resolve();
			}
			return ctx.refresh();
		};
		poll.add(ctx.testFast, FAST_S);
	} else if (!want && ctx.testFast) {
		poll.remove(ctx.testFast);
		ctx.testFast = null;
	}
}

/* the words of the router's refusals of `test` (B6): `lte` is never given */
function testRefusal(word) {
	return word === 'busy' ? lwbk.txt.refBusy : word === 'down' ? T.testDown : word === 'active' ? lwbk.txt.refActive : lwbk.txt.failed;
}

function askTest(ctx, n) {
	if (testOff(ctx))
		return;
	lwbk.dialog({ title: T.testTitle, cls: 'lwb-modal', okLabel: 'Test',
		children: [E('p', { 'class': 'lwb-name', 'data-lw': 'mname' }, [n.name]), E('p', { 'data-lw': 'mbody' }, [T.testBody])],
		back: function() { return ctx.root.querySelector('[data-k="test-' + n.ssid_hex + '"]'); },
		onOk: function() { return doTest(ctx, n); } });
}

/* R131j: after the second button the router tries that one network and leaves it; the page shows the outcome when it is there */
function doTest(ctx, n) {
	ctx.test = { state: 'starting', hex: n.ssid_hex, name: n.name, msg: '', result: '', t0: Date.now(), at0: ctx.list.test.at };
	apply(ctx, true);
	return lwbk.test(n.ssid_hex).then(function(r) {
		if (!alive(ctx))
			return;
		if (r.ok)
			ctx.test = Object.assign({}, ctx.test, { state: 'running', t0: Date.now() });
		else
			ctx.test = Object.assign({}, ctx.test, { state: 'refused', msg: testRefusal(r.error) });
		apply(ctx, true);
		return ctx.refresh();
	});
}

/* ---------- dialogs ---------- */

function askRemove(ctx, n) {
	if (ctx.pending)
		return;
	openModal(ctx, { kind: 'remove', name: n.name, hex: n.ssid_hex, pw: n.password !== 'none', inUse: n.outcome === 'In use',
		backTo4g: n.outcome === 'In use' && isManual(ctx) && lteOf(ctx) === true,
		alone: ctx.list.networks.length === 1, back: 'remove-' + n.ssid_hex, err: null });
}

/* R118f: the dialog of `Edit`; the title is static (R89a), the name is text, the password field starts empty */
function askEdit(ctx, n) {
	if (ctx.pending)
		return;
	openModal(ctx, { kind: 'edit', name: n.name, hex: n.ssid_hex, pw: '', show: false, back: 'edit-' + n.ssid_hex, err: null });
}

function askScanAdd(ctx, n) {
	openModal(ctx, { kind: 'add', name: n.name, hex: n.ssid_hex, security: n.security, open: n.security === 'open', pw: '', show: false,
		back: 'scanadd-' + n.ssid_hex, err: null });
}

/* the password field of the dialogs of `Add` and `Edit`, with its rule and `Show password`; Enter does what the primary button does */
function pwRow(ctx, m, submit) {
	return E('div', { 'class': 'cbi-value' }, [E('label', { 'class': 'cbi-value-title', 'for': 'lwb-mpw' }, ['Password']), E('div', { 'class': 'cbi-value-field' }, [
		E('input', { 'type': m.show ? 'text' : 'password', 'id': 'lwb-mpw', 'data-k': 'm-pw', 'data-lw': 'm-pw', 'autocomplete': 'new-password', 'value': m.pw || '',
			'class': 'cbi-input-password' + (m.errPw ? ' cbi-input-invalid' : ''), 'aria-invalid': m.errPw ? 'true' : null, 'aria-describedby': m.errPw ? 'lwb-merr' : null,
			'input': function(ev) { m.pw = ev.target.value; },
			'keydown': function(ev) { if (ev.key === 'Enter') { ev.preventDefault(); submit(ctx); } } }),
		E('div', { 'class': 'cbi-value-description' }, ['8 to 63 characters.']),
		E('label', { 'class': 'lwb-show' }, [E('input', { 'type': 'checkbox', 'id': 'lwb-mshow', 'data-k': 'm-show', 'checked': m.show ? '' : null,
			'change': function(ev) { m.show = ev.target.checked; m.focus = 'm-show'; drawModal(ctx); } }), ' Show password'])
	])]);
}

function modalBody(ctx, m) {
	var err = m.err ? E('p', { 'class': 'lwb-err', 'id': 'lwb-merr', 'role': 'alert', 'data-lw': 'merr' }, [m.err]) : null;
	var busy = m.busy ? ' spinning' : '', dis = m.busy ? '' : null;
	var cancel = btn('', 'mcancel', 'Cancel', { 'click': function() { closeModal(ctx, true); } });
	if (m.kind === 'remove') {
		var tail = [];
		if (m.backTo4g)
			/* R131f: 4G works and carries on, so there is neither a gap nor a remote-access warning */
			tail.push(E('p', {}, [T.removeManual]));
		else if (m.inUse)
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
	if (m.kind === 'edit')
		return {
			title: T.editTitle,
			children: shown([E('p', {}, ['Network: ', E('span', { 'class': 'lwb-name', 'data-lw': 'mname' }, [m.name])]), pwRow(ctx, m, doEdit), err,
				E('div', { 'class': 'right' }, [cancel, ' ',
					btn('cbi-button cbi-button-action important' + busy, 'msave', 'Save', { 'disabled': dis, 'click': function() { return doEdit(ctx); } })])])
		};
	var head = m.typed ? [E('p', {}, ['You left the password empty.'])] : [];
	var pw = m.open ? E('p', { 'class': 'lwb-open' }, [T.openWarn]) : pwRow(ctx, m, doAdd);
	return {
		title: m.typed ? 'Add without a password?' : 'Add a backup network',
		children: shown(head.concat([E('p', {}, ['Network: ', E('span', { 'class': 'lwb-name', 'data-lw': 'mname' }, [m.name])]), pw, err,
			E('div', { 'class': 'right' }, [cancel, ' ',
				btn('cbi-button cbi-button-action important' + busy, 'madd', 'Add network', { 'disabled': dis, 'click': function() { return doAdd(ctx); } })])]))
	};
}

/* runbook 8: the dialog is named, Tab stays inside it (lwbk.trap), Escape cancels (ui.js clicks the first `.right > button`) */
function drawModal(ctx) {
	var m = ctx.modal, body = modalBody(ctx, m), dlg = ui.showModal(body.title, body.children, 'lwb-modal');
	ctx.dlg = dlg;
	var h4 = dlg.querySelector('h4');
	if (h4)
		h4.setAttribute('id', 'lwb-mt');
	dlg.setAttribute('aria-labelledby', 'lwb-mt');
	if (!dlg.lwbTrap) {
		dlg.lwbTrap = true;
		dlg.addEventListener('keydown', lwbk.trap);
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
	/* a network that left the list meanwhile takes its button with it, and a refused Edit disables it:
	   the heading is the next stop */
	var el = ctx.root.querySelector('[data-k="' + m.back + '"]');
	if (!el || el.disabled)
		el = ctx.root.querySelector('[data-k="h-list"]');
	if (el)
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

/* R118f: `Save`. A refusal of the router keeps the dialog, says why in its error line and empties the password field;
   a failed save keeps what was typed (R118e). The typed password is not kept anywhere once the dialog is closed (R120) */
function doEdit(ctx) {
	var m = ctx.modal;
	if (!m || m.busy)
		return Promise.resolve();
	m.err = null;
	m.errPw = false;
	var bad = m.pw ? pwCheck(m.pw) : MSG.pwlen;
	if (bad) {
		m.err = bad;
		m.errPw = true;
		m.focus = 'm-pw';
		drawModal(ctx);
		return Promise.resolve();
	}
	m.busy = true;
	m.focus = 'msave';
	clearSaved(ctx);
	drawModal(ctx);
	return lwbk.edit(m.hex, m.pw).then(function(r) {
		m.busy = false;
		if (!alive(ctx))
			return;
		if (!r.ok) {
			m.err = EDIT_ERROR[r.error] || MSG.write;
			m.errPw = (r.error === 'password-length' || r.error === 'password-characters');
			if (EDIT_ERROR[r.error])
				m.pw = '';
			m.focus = m.errPw ? 'm-pw' : (EDIT_ERROR[r.error] ? 'mcancel' : 'msave');
			drawModal(ctx);
			/* the list behind the dialog is out of date when the network is gone or taken */
			return (r.error === 'in-use' || r.error === 'not-found') ? reload(ctx) : undefined;
		}
		m.pw = '';
		ctx.modal = null;
		hideDialog(ctx);
		return lwbk.read().then(function(l) {
			if (!alive(ctx))
				return;
			ctx.list = l;
			ctx.focus = 'edit-' + m.hex;
			apply(ctx, true);
			showSaved(ctx, 'list');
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
			test: { state: 'idle', hex: '', name: '', msg: '', result: '', t0: 0 }, testFast: null,
			pending: false, rereading: false, focus: null, hrefs: { wwan: L.url('admin/network/network') },
			st: { list: E('span', { 'class': 'lwb-status lwb-saved', 'role': 'status', 'aria-live': 'polite', 'data-lw': 'saved-list' }),
				scan: E('span', { 'class': 'lwb-status', 'role': 'status', 'aria-live': 'polite', 'data-lw': 'scan-status' }),
				add: E('span', { 'class': 'lwb-status lwb-saved', 'role': 'status', 'aria-live': 'polite', 'data-lw': 'saved-add' }),
				test: E('p', { 'class': 'lwb-tstatus', 'role': 'status', 'aria-live': 'polite', 'data-lw': 'teststatus' }) } };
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
		/* the rows' Test buttons wait while the block waits: when that changes, draw the page again (not inside its own update) */
		ctx.bk = lwbk.create({ poll: poll, alive: function() { return alive(ctx); }, refresh: ctx.refresh, href: L.url('admin/network/backup-wifi'),
			changed: function() { Promise.resolve().then(function() { if (alive(ctx)) apply(ctx, false); }); } }, 'page');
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

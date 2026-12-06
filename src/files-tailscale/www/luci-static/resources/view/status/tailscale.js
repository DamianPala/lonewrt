'use strict';
'require view';
'require dom';
'require fs';
'require ui';
'require poll';

/* Status > Tailscale (SPEC R115 to R115f, R109a to R109d, D392, D401, D405). English only (R91d). Everything it
   reads or does goes through /usr/libexec/lw-tailscale-action, called with fs.exec_direct. Every value that
   Tailscale gives is shown as literal text (R89a): children are arrays or textContent, never a lone string. */

var ACTION = '/usr/libexec/lw-tailscale-action';
var POLL_S = 30;
var WARN_S = 14 * 86400;
var ADMIN = 'https://login.tailscale.com/admin/machines';
var MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
var STATES = { added: 1, not_added: 1, unavailable: 1 };

var TXT = {
	unavailable: 'Tailscale is unavailable',
	unavailableMore: 'Check again in a few minutes.',
	connected: 'Connected',
	notConnected: 'Not connected',
	signInMore: 'Sign the router in to reach it from your own devices.',
	getLink: 'Get sign-in link',
	asking: 'Asking Tailscale… up to 30 s',
	openLink: 'Open Tailscale sign-in',
	copyLink: 'Copy link',
	copied: 'Link copied.',
	copyFailed: 'The link could not be copied. Open the sign-in link instead.',
	linkNote: 'Use the same Tailscale account as on your phone or computer. Keep this link private.',
	noLink: 'Tailscale did not give a sign-in link. Try again in a minute.',
	openRouter: 'Open router',
	openRouterNote: 'from any device in your Tailscale account',
	signOutHead: 'Sign out',
	signOutOpen: 'Sign out of Tailscale…',
	viaTailscale: 'You\'re connected through Tailscale. To sign out, open LuCI on the router\'s local network or through WireGuard.',
	signOutTitle: 'Sign out of Tailscale?',
	signOutBody: 'You\'ll lose Tailscale access to this router. To reconnect it, get a new sign-in link from the bot, by SMS, over SSH or on this page.',
	cancel: 'Cancel',
	signOut: 'Sign out',
	signingOut: 'Signing out…',
	signedOut: 'Signed out of Tailscale.',
	signOutFailed: 'The router could not sign out of Tailscale. Try again.',
	unconfirmed: 'The sign-out could not be confirmed.',
	readOnly: 'This account can only look at this page. Getting a link and signing out need write access.'
};

var CSS = [
	/* light values first; LuCI's dark mode ([data-darkmode="true"]) swaps them further down (R87, R109b) */
	'.lwt { font-size: 14px }',
	'.lwt * { box-sizing: border-box }',
	'.lwt p { margin: 0 }',
	'.lwt .lwt-sec { margin: 0 0 18px; display: flex; flex-direction: column; gap: 10px }',
	'.lwt .lwt-sec h3 { margin: 0 }',
	'.lwt .lwt-verdict { font-size: 20px; font-weight: 700 }',
	'.lwt .lwt-ok { color: #1e7b34 }',
	'.lwt .lwt-warn { color: #8a5a00 }',
	'.lwt .lwt-lede { max-width: 760px; overflow-wrap: anywhere }',
	'.lwt .lwt-note { font-size: 12px; opacity: .85; overflow-wrap: anywhere }',
	'.lwt .lwt-alert { padding: 8px 12px; border-radius: 6px; background: #fff4d6; color: #5c3d00; overflow-wrap: anywhere }',
	'.lwt .lwt-live { min-height: 20px; font-weight: 600 }',
	'.lwt .lwt-live:empty { display: none }',
	'.lwt .lwt-btns { display: flex; flex-wrap: wrap; align-items: center; gap: 10px }',
	'.lwt .table { width: 100%; max-width: 760px }',
	'.lwt .lwt-k { font-weight: 600; width: 160px }',
	'.lwt .lwt-v { overflow-wrap: anywhere }',
	'.lwt .lwt-off { position: fixed; left: -9999px; top: 0 }',
	'.lwt a { overflow-wrap: anywhere }',
	'[data-darkmode="true"] .lwt .lwt-ok { color: #6fd08c }',
	'[data-darkmode="true"] .lwt .lwt-warn { color: #f0c36d }',
	'[data-darkmode="true"] .lwt .lwt-alert { background: #4a3a14; color: #ffe2a0 }',
	'@media (max-width: 600px) {',
	'.lwt .table .tr { display: block; padding: 4px 0; border-top: 1px solid var(--border-color-medium) }',
	'.lwt .table .td { display: block; width: auto; padding: 1px 10px; border-top: 0 }',
	'.lwt .lwt-btns .btn { flex: 1 1 100%; min-height: 44px; padding: 0 16px; display: inline-flex; align-items: center; justify-content: center }',
	'}'
].join('\n');

function call(arg) {
	return fs.exec_direct(ACTION, [arg], 'json');
}

/* an answer that is not a JSON object counts as no answer, never as a state */
function reply(p) {
	return p.then(function(r) {
		return (r && typeof r === 'object') ? r : {};
	}).catch(function() {
		return {};
	});
}

/* R115: a read without an answer shows the state of R115c */
function loadState() {
	return reply(call('state')).then(function(d) {
		return (d.ok === true && STATES[d.code] === 1) ? d : { ok: true, code: 'unavailable' };
	});
}

function pad(n) { return (n < 10 ? '0' : '') + n; }
function hhmm(t) { return pad(t.getHours()) + ':' + pad(t.getMinutes()); }
function str(v) { return (typeof v === 'string') ? v : ''; }

/* R109a: a link is built only from the router's Tailscale name, a name that is a host label */
function nameOk(name) {
	return /^[A-Za-z0-9-]{1,63}$/.test(name);
}

/* R115b, D405: the sign-in link is an https address on a host under tailscale.com, nothing else; the program
   checks it too, and a link that reaches the page another way is checked again here, before it is an href */
function linkOk(url) {
	return typeof url === 'string' &&
		/^https:\/\/([a-z0-9-]+\.)*tailscale\.com(\/[A-Za-z0-9._~:\/?#@%=&+,-]*)?$/i.test(url);
}

function dateText(iso, year) {
	var t = new Date(iso);
	if (isNaN(t.getTime()))
		return null;
	return t.getDate() + ' ' + MON[t.getMonth()] + (year ? ' ' + t.getFullYear() : '');
}

/* R115a: from 14 days before the end of the sign-in, when the router's clock is set (the program gives
   `now` as 0 until ntpd has set it) */
function warnOf(d) {
	if (d.code !== 'added' || d.expiry_off === true || typeof d.expiry !== 'string' || !d.expiry || !(d.now > 0))
		return false;
	var end = Date.parse(d.expiry) / 1000;
	return !isNaN(end) && d.now >= end - WARN_S;
}

/* what makes the page look different; the clock figures are left out, so a poll that finds the same state
   only changes "Last checked" and leaves the buttons alone (a focused button stays focused) */
function signature(d) {
	var c = {};
	Object.keys(d).forEach(function(k) { if (k !== 'now') c[k] = d[k]; });
	c.warn = warnOf(d);
	return JSON.stringify(c);
}

function readOnly() {
	return L.hasViewPermission() === false;
}

function notify(msg) {
	ui.addNotification(null, E('p', {}, [msg]), 'danger');
}

function pathText(d) {
	if (d.path === 'tailscale')
		return TXT.viaTailscale;
	var lan = (typeof d.lan_ip === 'string' && /^[0-9.]{7,15}$/.test(d.lan_ip)) ? ' at https://' + d.lan_ip : '';
	return 'The router could not confirm how you are connected. To sign out, open LuCI on the router\'s local network' +
		lan + ' or through WireGuard.';
}

function copyText(text) {
	if (window.navigator && window.navigator.clipboard && window.navigator.clipboard.writeText)
		return window.navigator.clipboard.writeText(text).then(function() { return true; }, function() { return false; });
	var area = E('textarea', { 'class': 'lwt-off', 'aria-hidden': 'true', 'tabindex': '-1', 'readonly': '' }, []);
	area.value = text;
	document.body.appendChild(area);
	area.select();
	var ok = false;
	try { ok = document.execCommand('copy'); } catch (e) { ok = false; }
	document.body.removeChild(area);
	return Promise.resolve(ok);
}

function kv(rows) {
	return E('table', { 'class': 'table' }, rows.map(function(r) {
		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left lwt-k' }, [r[0]]),
			E('td', { 'class': 'td left lwt-v' }, r[1])
		]);
	}));
}

function checkedRow(ctx) {
	return E('span', { 'data-lw': 'checked' }, [hhmm(ctx.checked)]);
}

/* R115c */
function unavailableSection(ctx) {
	return E('div', { 'class': 'cbi-section lwt-sec', 'data-lw': 'state' }, [
		E('p', { 'class': 'lwt-verdict lwt-warn', 'data-lw': 'verdict' }, [TXT.unavailable]),
		E('p', { 'class': 'lwt-lede' }, [TXT.unavailableMore]),
		ctx.live,
		E('p', { 'class': 'lwt-note' }, ['Last checked ', checkedRow(ctx)])
	]);
}

/* R115b */
function notAddedSection(ctx) {
	var ro = readOnly(), body;
	if (ctx.link) {
		body = [
			E('div', { 'class': 'lwt-btns' }, [
				E('a', { 'class': 'btn cbi-button cbi-button-action important', 'data-lw': 'link-open', 'href': ctx.link,
					'target': '_blank', 'rel': 'noopener noreferrer' }, [TXT.openLink]),
				E('button', { 'type': 'button', 'class': 'btn cbi-button', 'data-lw': 'link-copy',
					'click': function() { onCopy(ctx); } }, [TXT.copyLink])
			]),
			E('p', { 'class': 'lwt-note' }, [TXT.linkNote])
		];
	} else {
		body = [E('div', { 'class': 'lwt-btns' }, [
			E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-action important', 'data-lw': 'link-get',
				'disabled': (ro || ctx.busy) ? '' : null, 'click': function() { onLink(ctx); } }, [TXT.getLink])
		])];
		if (ro)
			body.push(E('p', { 'class': 'lwt-note', 'data-lw': 'readonly' }, [TXT.readOnly]));
	}
	return E('div', { 'class': 'cbi-section lwt-sec', 'data-lw': 'state' }, [
		E('p', { 'class': 'lwt-verdict lwt-warn', 'data-lw': 'verdict' }, [TXT.notConnected]),
		E('p', { 'class': 'lwt-lede' }, [TXT.signInMore])
	].concat(body, [ctx.live, E('p', { 'class': 'lwt-note' }, ['Last checked ', checkedRow(ctx)])]));
}

/* R115a: a value Tailscale does not give shows `unknown`; no name, no link and no address built from it */
function addedSection(ctx) {
	var d = ctx.data, name = str(d.name), ip = str(d.ip), acct = str(d.account), nm = name || 'unknown';
	var web = name ? 'https://' + name : 'unknown', ssh = name ? 'ssh root@' + name : 'unknown';
	var ends = 'unknown', parts = [];
	if (d.expiry_off === true)
		ends = 'never (key expiry is off)';
	else if (str(d.expiry) && dateText(d.expiry, true))
		ends = dateText(d.expiry, true);
	var lede = ['As ', E('b', {}, [nm])].concat(acct ? [' in the account ', acct, '.'] : ['.']);
	parts.push(E('p', { 'class': 'lwt-verdict lwt-ok', 'data-lw': 'verdict' }, [TXT.connected]));
	parts.push(E('p', { 'class': 'lwt-lede', 'data-lw': 'lede' }, lede));
	if (warnOf(d))
		parts.push(E('p', { 'class': 'lwt-alert', 'data-lw': 'warn' }, [
			'Tailscale access ends on ' + dateText(d.expiry, false) + '. To keep it, ',
			E('a', { 'href': ADMIN, 'target': '_blank', 'rel': 'noopener noreferrer' }, ['manage this router in Tailscale']),
			' and choose Disable Key Expiry.'
		]));
	if (nameOk(name))
		parts.push(E('div', { 'class': 'lwt-btns' }, [
			E('a', { 'class': 'btn cbi-button cbi-button-action important', 'data-lw': 'open-router', 'href': 'https://' + name,
				'target': '_blank', 'rel': 'noopener noreferrer' }, [TXT.openRouter]),
			E('span', { 'class': 'lwt-note' }, [TXT.openRouterNote])
		]));
	parts.push(kv([
		['Address', [ip || 'unknown']],
		['Web', [web]],
		['SSH', [ssh]],
		['Access ends', [ends]],
		['Last checked', [checkedRow(ctx)]]
	]));
	return E('div', { 'class': 'cbi-section lwt-sec', 'data-lw': 'state' }, parts);
}

/* R115d: enabled only when the router has said the request came over the LAN or WireGuard */
function signOutSection(ctx) {
	var d = ctx.data, way = (d.path === 'lan' || d.path === 'wg'), ro = readOnly();
	var parts = [E('h3', {}, [TXT.signOutHead])];
	if (!way)
		parts.push(E('p', { 'class': 'lwt-note', 'data-lw': 'signout-why' }, [pathText(d)]));
	if (ro)
		parts.push(E('p', { 'class': 'lwt-note', 'data-lw': 'readonly' }, [TXT.readOnly]));
	parts.push(E('div', { 'class': 'lwt-btns' }, [
		E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-negative', 'data-lw': 'signout-open',
			'disabled': (way && !ro && !ctx.busy) ? null : '', 'click': function() { askSignOut(ctx); } }, [TXT.signOutOpen])
	]));
	parts.push(ctx.live);
	return E('div', { 'class': 'cbi-section lwt-sec', 'data-lw': 'signout' }, parts);
}

function paint(ctx) {
	var parts = [];
	if (ctx.data.code === 'added') {
		parts.push(addedSection(ctx));
		parts.push(signOutSection(ctx));
	} else if (ctx.data.code === 'not_added') {
		parts.push(notAddedSection(ctx));
	} else {
		parts.push(unavailableSection(ctx));
	}
	dom.content(ctx.body, parts);
}

function say(ctx, text) {
	ctx.live.textContent = text;
}

/* a read of the state: the page repaints only when something other than the clock changed */
function apply(ctx, d) {
	ctx.checked = new Date();
	var sig = signature(d);
	if (sig === ctx.sig) {
		[].forEach.call(ctx.root.querySelectorAll('[data-lw=checked]'), function(e) { e.textContent = hhmm(ctx.checked); });
		return;
	}
	ctx.sig = sig;
	ctx.data = d;
	if (d.code !== 'not_added')
		ctx.link = null;
	if (d.code === 'added' && ctx.live.textContent === TXT.signedOut)
		say(ctx, '');
	paint(ctx);
}

function refresh(ctx) {
	return loadState().then(function(d) {
		if (document.body.contains(ctx.root))
			apply(ctx, d);
	});
}

/* R115b: the link is in the answer to the click and nowhere else; it stays in this page only */
function onLink(ctx) {
	if (ctx.busy)
		return Promise.resolve();
	ctx.busy = 'link';
	ctx.link = null;
	say(ctx, TXT.asking);
	paint(ctx);
	return reply(call('link')).then(function(r) {
		ctx.busy = null;
		say(ctx, '');
		if (r.ok === true && r.code === 'link' && linkOk(r.url)) {
			ctx.link = r.url;
			paint(ctx);
			return;
		}
		paint(ctx);
		if (r.code === 'added' || r.code === 'unavailable')
			return refresh(ctx);
		notify(TXT.noLink);
	});
}

function onCopy(ctx) {
	return copyText(ctx.link).then(function(ok) {
		if (ok)
			say(ctx, TXT.copied);
		else
			notify(TXT.copyFailed);
	});
}

/* R115e: Cancel first and focused, Escape cancels through LuCI's own handler (it clicks the first button of
   `.right`), Tab stays in the dialog, and focus goes back to the button that opened it */
function askSignOut(ctx) {
	var trigger = ctx.root.querySelector('[data-lw=signout-open]'), host, dlg, wrap;
	if (ctx.modal)
		return;
	var cancel = E('button', { 'type': 'button', 'class': 'btn cbi-button', 'data-lw': 'signout-cancel',
		'click': function() { close(); } }, [TXT.cancel]);
	var confirm = E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-negative important', 'data-lw': 'signout-confirm',
		'click': function() { close(); doSignOut(ctx); } }, [TXT.signOut]);

	function trap(ev) {
		if (ev.key !== 'Tab')
			return;
		var at = document.activeElement;
		if (ev.shiftKey && (at === cancel || at === host)) {
			ev.preventDefault();
			confirm.focus();
		} else if (!ev.shiftKey && at === confirm) {
			ev.preventDefault();
			cancel.focus();
		}
	}
	function close() {
		host.removeEventListener('keydown', trap);
		dlg.removeAttribute('aria-labelledby');
		ctx.modal = false;
		ui.hideModal();
		var back = ctx.root.querySelector('[data-lw=signout-open]') || trigger;
		if (back && back.focus)
			back.focus();
	}

	wrap = E('div', {}, [
		E('p', {}, [TXT.signOutBody]),
		E('div', { 'class': 'right' }, [cancel, ' ', confirm])
	]);
	ctx.modal = true;
	dlg = ui.showModal(TXT.signOutTitle, [wrap]);
	host = dlg.parentNode;
	dlg.firstElementChild.setAttribute('id', 'lwt-modal-title');
	dlg.setAttribute('aria-labelledby', 'lwt-modal-title');
	host.addEventListener('keydown', trap);
	cancel.focus();
}

/* R115e: what the router answers, in the words of the spec */
function doSignOut(ctx) {
	ctx.busy = 'signout';
	say(ctx, TXT.signingOut);
	paint(ctx);
	return reply(call('signout')).then(function(r) {
		var d = ctx.data;
		ctx.busy = null;
		say(ctx, '');
		if (r.ok === true && (r.code === 'signed_out' || r.code === 'already')) {
			ctx.link = null;
			ctx.sig = '';
			apply(ctx, { ok: true, code: 'not_added' });
			say(ctx, TXT.signedOut);
			return refresh(ctx);
		}
		paint(ctx);
		if (r.code === 'unconfirmed') {
			notify(TXT.unconfirmed);
			ctx.sig = '';
			apply(ctx, { ok: true, code: 'unavailable' });
			return;
		}
		notify((r.code === 'path_tailscale' || r.code === 'path_unknown') ?
			pathText({ path: r.code === 'path_tailscale' ? 'tailscale' : 'unknown', lan_ip: d.lan_ip }) : TXT.signOutFailed);
		return refresh(ctx);
	});
}

return view.extend({
	load: function() {
		return loadState();
	},

	render: function(data) {
		var ctx = { data: data, checked: new Date(), sig: signature(data), link: null, busy: null, modal: false, seen: false };
		ctx.live = E('p', { 'class': 'lwt-live', 'role': 'status', 'data-lw': 'live' }, []);
		ctx.body = E('div', { 'data-lw': 'body' });
		ctx.root = E('div', { 'class': 'lwt' }, [E('style', {}, [CSS]), E('h2', {}, ['Tailscale']), ctx.body]);
		paint(ctx);
		/* R115: read again while the page is open; a read or a sign-out that is out is not overtaken */
		ctx.tick = function() {
			if (document.body.contains(ctx.root))
				ctx.seen = true;
			else if (ctx.seen) {
				poll.remove(ctx.tick);
				return Promise.resolve();
			}
			if (ctx.busy)
				return Promise.resolve();
			return refresh(ctx);
		};
		poll.add(ctx.tick, POLL_S);
		return ctx.root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});

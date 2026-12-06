'use strict';
'require view';
'require dom';
'require poll';
'require lw.internet as lwi';
'require lw.balance as lwb';
'require lw.speedtest as lws';

/* Status > Internet (SPEC R111 to R111e, R109 to R109e, R110, R110a, R89a, D391, D401). One read of
   /usr/libexec/lw-internet-action (through lw/internet.js) feeds every section. The page updates by itself
   every POLL_S seconds, has no refresh button, and offers `Try again` only after a failed read, which only
   repeats the read (R111e). Balance and Speed test are the sections of lw/balance.js and lw/speedtest.js
   (R113 to R114b): each keeps its own node and state, which the page puts in their places of R111's order
   and never rebuilds, and reads again with the page's own poll. English only (R91d). Every value from the
   router is shown as literal text (R89a): children are arrays or textContent, never a lone string. */

var POLL_S = 30;
var CELLULAR = 'admin/modem/modemdata';
var SMS = 'admin/modem/luci-app-sms-tool-js';

var CSS = [
	/* light values first; LuCI's dark mode ([data-darkmode="true"]) swaps them further down (R87, R109b) */
	'.lwi .lwi-sec { margin: 0 0 18px; display: flex; flex-direction: column; gap: 10px }',
	'.lwi .lwi-sec h3 { margin: 0 }',
	'.lwi .lwi-hint { font-size: 12px; opacity: .85; overflow-wrap: anywhere }',
	'.lwi .lwi-big { font-size: 15px; font-weight: 600; overflow-wrap: anywhere }',
	'.lwi .lwi-status { overflow-wrap: anywhere }',
	'.lwi .lwi-btns { display: flex; flex-wrap: wrap; align-items: center; gap: 10px }',
	'.lwi .table { width: 100%; max-width: 760px }',
	'.lwi .lwi-k { font-weight: 600; width: 160px }',
	'.lwi .lwi-v { overflow-wrap: anywhere }',
	'.lwi .lwi-copy { margin: 0; max-width: 760px; padding: 8px 12px; border: 1px solid #c8c8c8; border-radius: 6px; background: #f4f4f4; color: #1d1d1d; white-space: pre-wrap; overflow-wrap: anywhere; user-select: all }',
	'[data-darkmode="true"] .lwi .lwi-copy { border-color: #4a4a4a; background: #1f1f1f; color: #ececec }',
	'@media (max-width: 600px) {',
	'.lwi .table .tr { display: block; padding: 4px 0; border-top: 1px solid var(--border-color-medium) }',
	'.lwi .table .td { display: block; width: auto; padding: 1px 10px; border-top: 0 }',
	'.lwi .lwi-btns .btn { flex: 1 1 100%; min-height: 44px; padding: 0 16px; display: inline-flex; align-items: center; justify-content: center }',
	'}'
].join('\n');

function kv(rows) {
	return E('table', { 'class': 'table', 'data-lw': 'rows' }, rows.map(function(r) {
		return E('tr', { 'class': 'tr', 'data-lw-row': r[0] }, [
			E('td', { 'class': 'td left lwi-k' }, [r[0]]),
			E('td', { 'class': 'td left lwi-v' }, [r[1]])
		]);
	}));
}

function section(name, parts) {
	return E('div', { 'class': 'cbi-section lwi-sec', 'data-lw': name }, parts);
}

function orUnknown(v) {
	return (typeof v === 'string' && v) ? v : 'unknown';
}

/* R111a: Network, the type and the bands of the newest signal log line */
function networkText(d) {
	if (!d.net)
		return 'unknown';
	if (d.bands)
		return d.net + ' · bands ' + d.bands;
	return (d.net === '2G') ? d.net : d.net + ' · bands unknown';
}

/* R111a: Signal, `good`, `fair` or `poor` (R39e) with RSRP in dBm and SINR in dB */
function signalText(d) {
	if (!d.rsrp && !d.sinr && (d.signal === 'unknown' || !d.signal))
		return 'unknown';
	return [orUnknown(d.signal),
		'RSRP ' + (d.rsrp ? d.rsrp + ' dBm' : 'unknown'),
		'SINR ' + (d.sinr ? d.sinr + ' dB' : 'unknown')].join(' · ');
}

var CAUSE = {
	hang: 'the modem seems not to respond',
	account: 'the data package seems used up',
	unknown: 'cause unknown'
};

/* R111b: only during a failure */
function repairText(r) {
	if (!r || r.active !== true)
		return null;
	if (r.cause === 'sim')
		return 'stopped: waiting for the SIM';
	if (r.at_limit === true)
		return 'all ' + r.limit + ' restarts used; checks again every 5 min';
	return r.used + ' of ' + r.limit + ' restarts used, ' + (CAUSE[r.cause] || CAUSE.unknown);
}

/* R111b: only while LTE quality has a band left out (R95) */
function slowCellText(s) {
	if (!s || s.active !== true)
		return null;
	var until = lwi.hhmm(s.until);
	return 'band ' + s.band + ' left out' + (until ? ' until ' + until : '');
}

function connection(ctx) {
	var cur = ctx.cur, failed = (cur.row === 1), base = failed ? ctx.good : cur, parts = lwi.verdict(cur, ctx.hrefs);
	if (failed)
		parts.push(E('div', { 'class': 'lwi-btns' }, [
			E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-action important', 'data-lw': 'retry',
				'disabled': ctx.busy ? '' : null, 'click': ctx.retry }, ['Try again'])
		]));
	if (base) {
		parts.push(E('p', { 'class': 'lwi-hint', 'data-lw': 'lastcheck' }, [
			'Last check at ' + (lwi.hhmm(base.check) || 'unknown') +
			'. The router checks every 5 minutes; this page updates by itself.'
		]));
		var rows = [['Network', networkText(base)], ['Signal', signalText(base)],
			['Ping', base.ping ? base.ping + ' ms' : 'unknown']];
		var rep = repairText(base.repair), slow = slowCellText(base.slow_cell);
		if (rep)
			rows.push(['Self-repair', rep]);
		if (slow)
			rows.push(['Slow-cell check', slow]);
		parts.push(kv(rows));
		parts.push(E('p', { 'class': 'lwi-hint', 'data-lw': 'cellular' }, [
			'Signal history and modem details: ',
			E('a', { 'href': L.url(CELLULAR) }, ['Modem › Modemdata Status'])
		]));
	}
	return section('connection', [E('h3', {}, ['Connection'])].concat(parts));
}

/* R111c: the last outage, from the outage record */
function outageText(info) {
	var o = info && info.outage;
	if (!o || typeof o !== 'object')
		return 'unknown';
	if (o.state === 'none')
		return 'None recorded';
	if (o.state === 'open') {
		var now = info.now_local, same = (lwi.hhmm(o.start) !== '' && o.start.local.slice(0, 10) === String(now).slice(0, 10));
		var backup = '';
		if (info.network === 'EDGE')
			backup = info.radio === 'lte' ? ' (on 4G backup)' : info.radio === '3g' ? ' (on 3G)' : ' (on 2G)';
		return 'Now, since ' + (same ? lwi.hhmm(o.start) : lwi.when(o.start, now)) + backup;
	}
	if (o.state !== 'closed')
		return 'unknown';
	var res = (o.restarts === 0) ? 'Recovered automatically' :
		(typeof o.restarts === 'number') ? 'Recovered after ' + o.restarts + (o.restarts === 1 ? ' restart' : ' restarts') :
		'Recovered, restarts needed: unknown';
	return lwi.when(o.start, info.now_local) + ' · ' + (o.dur_approx ? '~' : '') + lwi.span(o.dur) + ' · ' + res;
}

/* R111c, R112a: the current start and its cause, as /status says them (R39c) */
function restartText(info) {
	var r = info && info.restart;
	if (!r || typeof r !== 'object')
		return 'unknown';
	var who = (typeof r.who === 'string' && r.who) ? r.who : '', cause;
	if (r.cause === 'selfrepair')
		cause = 'Router restarted itself to reconnect';
	else if (r.cause === 'tg')
		cause = 'Restarted from Telegram' + (who ? ' (' + who + ')' : '');
	else if (r.cause === 'sms')
		cause = 'Restarted by SMS from ' + (who || 'unknown');
	else if (r.cause === 'power')
		cause = 'Power cut or manual restart';
	else
		return 'unknown';
	var at = lwi.when(r.start, info.now_local);
	if (at === 'unknown')
		at = (r.uptime > 0) ? 'Up ' + lwi.span(r.uptime) : 'unknown';
	return at + ' · ' + cause;
}

function history(ctx) {
	return section('history', [E('h3', {}, ['History']), kv([
		['Last outage', outageText(ctx.info)],
		['Last restart', restartText(ctx.info)]
	])]);
}

/* R111d: a block of text to select and copy, each missing value as `unknown` */
function firmware(ctx) {
	var f = (ctx.info && ctx.info.firmware) || {}, lines = [
		'lonewrt ' + orUnknown(f.version) + ' (profile ' + orUnknown(f.profile) + ', built ' + orUnknown(f.built) + ')',
		'OpenWrt ' + orUnknown(f.openwrt)
	];
	if (f.tailscale_image === true)
		lines.push('Tailscale ' + orUnknown(f.tailscale));
	return section('firmware', [
		E('h3', {}, ['Firmware information']),
		E('pre', { 'class': 'lwi-copy', 'data-lw': 'copy' }, [lines.join('\n')]),
		E('p', { 'class': 'lwi-hint' }, ['Include these details when reporting a problem.'])
	]);
}

/* what makes the page look different: the clock figures are left out, so a poll that finds the same state
   repaints nothing (a selection in the firmware block, a focused button stay) */
function signature(d) {
	var c = {};
	Object.keys(d).forEach(function(k) { if (k !== 'now' && k !== 'now_local' && k !== 'uptime') c[k] = d[k]; });
	if (d.restart && typeof d.restart === 'object' && !(d.restart.start && d.restart.start.at > 0)) {
		var r = {};
		Object.keys(d.restart).forEach(function(k) { if (k !== 'uptime') r[k] = d.restart[k]; });
		r.minutes = Math.floor((d.restart.uptime || 0) / 60);
		c.restart = r;
	}
	c.today = String(d.now_local || '').slice(0, 10);
	return JSON.stringify(c);
}

return view.extend({
	/* independent reads, none of which rejects (the access ones answer false instead): a section that cannot be read says so */
	load: function() {
		return Promise.all([lwi.read(), lwb.read(), lwb.canWrite(), lws.read(), lws.canWrite()]).then(function(r) {
			return { info: r[0], bal: r[1], balWrite: r[2], spd: r[3], spdWrite: r[4] };
		});
	},

	/* R111: Balance stands after History (R113 to R113d) */
	renderBalance: function(ctx) {
		return ctx.bal.node;
	},

	/* R111: Speed test stands after Balance (R114 to R114b) */
	renderSpeedtest: function(ctx) {
		return ctx.spd.node;
	},

	lwPaint: function(ctx) {
		dom.content(ctx.body, [
			connection(ctx),
			history(ctx),
			this.renderBalance(ctx),
			this.renderSpeedtest(ctx),
			firmware(ctx)
		].filter(function(p) { return p != null; }));
	},

	/* a finished read: keep the last good values and repaint when something but the clock changed */
	lwApply: function(ctx, d, force) {
		ctx.cur = d;
		if (d.ok === true) {
			ctx.info = d;
			if (d.row !== 1)
				ctx.good = d;
		}
		var sig = signature(d);
		if (sig === ctx.sig && !force)
			return;
		ctx.sig = sig;
		this.lwPaint(ctx);
		/* "today at" and "yesterday at" of the balance follow the router's day */
		if (ctx.bal)
			ctx.bal.paint();
	},

	lwRefresh: function(ctx) {
		var self = this;
		return Promise.all([lwi.read().then(function(d) {
			if (document.body.contains(ctx.root))
				self.lwApply(ctx, d, false);
		}), ctx.bal.refresh(), ctx.spd.refresh()]);
	},

	render: function(data) {
		var self = this, ctx = { cur: data.info, info: null, good: null, busy: false, seen: false, sig: null,
			hrefs: { wwan: L.url('admin/network/network') } };
		ctx.body = E('div', { 'data-lw': 'body' });
		ctx.root = E('div', { 'class': 'lwi', 'data-lw': 'page' }, [E('style', {}, [lwi.css + '\n' + CSS]), E('h2', {}, ['Internet']), ctx.body]);
		var env = {
			poll: poll,
			alive: function() { return document.body.contains(ctx.root); },
			nowLocal: function() { return (ctx.info && typeof ctx.info.now_local === 'string') ? ctx.info.now_local : ''; },
			smsHref: L.url(SMS)
		};
		if (data.info && data.info.ok === true)
			ctx.info = data.info;
		ctx.bal = lwb.create(data.bal, env, data.balWrite);
		ctx.spd = lws.create(data.spd, env, data.spdWrite);
		/* R111e: Try again only repeats the read */
		ctx.retry = function() {
			if (ctx.busy)
				return Promise.resolve();
			ctx.busy = true;
			self.lwPaint(ctx);
			return lwi.read().then(function(d) {
				ctx.busy = false;
				if (document.body.contains(ctx.root))
					self.lwApply(ctx, d, true);
			});
		};
		self.lwApply(ctx, data.info, true);
		/* R111: read again while the page is open; a read that is out is not overtaken */
		ctx.tick = function() {
			if (document.body.contains(ctx.root))
				ctx.seen = true;
			else if (ctx.seen) {
				poll.remove(ctx.tick);
				return Promise.resolve();
			}
			if (ctx.busy)
				return Promise.resolve();
			return self.lwRefresh(ctx);
		};
		poll.add(ctx.tick, POLL_S);
		return ctx.root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});

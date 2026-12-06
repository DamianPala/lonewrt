'use strict';
'require view';
'require dom';
'require fs';

/* Status > System Log > Log History (SPEC R116 to R116c, R109a to R109c, D396, D401). English only (R91d). Everything it
   reads or downloads goes through /usr/libexec/lw-loghistory-action, called with fs.exec_direct. Every value that
   comes from the router is shown as literal text (R89a): children are arrays, never a lone string. */

var ACTION = '/usr/libexec/lw-loghistory-action';
var MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
var KINDS = {
	logs: { part: 'logs', ext: '.log.gz' },
	bundle: { part: 'support', ext: '.tar.gz' },
	sms: { part: 'sms', ext: '.tar.gz' }
};
/* a piece of the stream is enough to see a tar header; a stream this long never ends before it */
var TAR_PEEK = 65536;

var TXT = {
	lede: 'Download system logs, a support bundle or an SMS archive.',
	unavailable: 'Log History is unavailable. Reload this page in a minute.',
	logsHead: 'System logs',
	logsWarn: 'May contain device names and network addresses. Don\'t post this file publicly.',
	oldest: 'Oldest saved entry',
	noOlder: 'No older logs yet. You can download the current log.',
	logsCurrent: 'Download current log',
	bundleHead: 'Support bundle',
	bundleWhat: 'Firmware version, connection history and logs, for whoever helps you with a problem.',
	bundleWarn: 'Includes system logs that may identify devices. Share privately with support.',
	bundleButton: 'Download support bundle',
	smsHead: 'SMS archive',
	smsLast: 'Last saved',
	smsWarn: 'Contains private messages and sender numbers. Don\'t post this file publicly.',
	smsButton: 'Download SMS archive',
	noSms: 'No SMS archive yet.',
	preparing: 'Preparing…',
	started: 'Download started',
	failed: 'The download failed. Try again.',
	readOnly: 'This account can only look at this page. Downloads need write access.'
};

var CSS = [
	/* light values first; LuCI's dark mode ([data-darkmode="true"]) swaps them further down (R87, R109b) */
	'.lwh { font-size: 14px }',
	'.lwh * { box-sizing: border-box }',
	'.lwh p { margin: 0 }',
	'.lwh .lwh-lede { max-width: 760px; margin: 0 0 14px }',
	'.lwh .lwh-sec { margin: 0 0 18px; display: flex; flex-direction: column; gap: 10px }',
	'.lwh .lwh-sec h3 { margin: 0 }',
	'.lwh .lwh-sec .lwh-lede, .lwh .lwh-sec .table { margin: 0 }',
	'.lwh .lwh-note { font-size: 12px; opacity: .85; overflow-wrap: anywhere }',
	'.lwh .lwh-btns { display: flex; flex-wrap: wrap; align-items: center; gap: 10px }',
	'.lwh .lwh-status { font-weight: 600; min-height: 20px }',
	'.lwh .lwh-status:empty { display: none }',
	'.lwh .lwh-ok { color: #1e7b34 }',
	'.lwh .lwh-bad { color: #8a1c1c }',
	'.lwh .table { width: 100%; max-width: 760px }',
	'.lwh .lwh-k { font-weight: 600; width: 160px }',
	'.lwh .lwh-v { overflow-wrap: anywhere }',
	'[data-darkmode="true"] .lwh .lwh-ok { color: #6fd08c }',
	'[data-darkmode="true"] .lwh .lwh-bad { color: #ffb4ab }',
	'@media (max-width: 600px) {',
	'.lwh .table .tr { display: block; padding: 4px 0; border-top: 1px solid var(--border-color-medium) }',
	'.lwh .table .td { display: block; width: auto; padding: 1px 10px; border-top: 0 }',
	'.lwh .lwh-btns .btn { flex: 1 1 100%; min-height: 44px; padding: 0 16px; display: inline-flex; align-items: center; justify-content: center }',
	'}'
].join('\n');

function call(arg, type) {
	return fs.exec_direct(ACTION, [arg], type || 'json');
}

function num(v) {
	return (typeof v === 'number' && isFinite(v) && v >= 0) ? v : 0;
}

function str(v) {
	return (typeof v === 'string') ? v : '';
}

/* an answer that is not the object the page needs counts as no answer, never as a state */
function shapeOk(d) {
	return !!d && typeof d === 'object' && d.ok === true && !!d.logs && typeof d.logs === 'object' &&
		!!d.sms && typeof d.sms === 'object' && !!d.last && typeof d.last === 'object';
}

function loadInfo() {
	return call('info').then(function(d) {
		return shapeOk(d) ? d : null;
	}).catch(function() {
		return null;
	});
}

/* R116: the name of the download is built from the router's HOSTNAME, but only a name made of the characters the
   router lets through is used, and the date only as eight digits */
function fileName(kind, info) {
	var host = str(info.host), date = str(info.date);
	if (!/^[A-Za-z0-9][A-Za-z0-9._-]{0,62}$/.test(host))
		host = 'router';
	if (!/^[0-9]{8}$/.test(date))
		date = '00000000';
	return host + '-' + KINDS[kind].part + '-' + date + KINDS[kind].ext;
}

function sizeText(n) {
	if (n < 1024)
		return n + ' B';
	if (n < 1024 * 1024)
		return Math.round(n / 1024) + ' KB';
	return (n / (1024 * 1024)).toFixed(1) + ' MB';
}

function pad(n) { return (n < 10 ? '0' : '') + n; }

/* `YYYY-MM-DD HH:MM` of the router's clock as "today at 04:10", "yesterday at 04:10" or "3 Nov at 08:10"; a time
   in an older year carries the year. A text of another shape is shown as it is: it is literal text anyway. */
function whenText(s, today) {
	var m = /^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})$/.exec(s), y, mo, d, t, base, prev;
	if (!m)
		return s;
	y = +m[1]; mo = +m[2]; d = +m[3];
	if (mo < 1 || mo > 12)
		return s;
	t = m[4] + ':' + m[5];
	base = m[1] + m[2] + m[3];
	if (/^[0-9]{8}$/.test(today)) {
		prev = new Date(Date.UTC(+today.slice(0, 4), +today.slice(4, 6) - 1, +today.slice(6, 8) - 1));
		if (base === today)
			return 'today at ' + t;
		if (base === '' + prev.getUTCFullYear() + pad(prev.getUTCMonth() + 1) + pad(prev.getUTCDate()))
			return 'yesterday at ' + t;
		if (y !== +today.slice(0, 4))
			return d + ' ' + MON[mo - 1] + ' ' + y + ' at ' + t;
	}
	return d + ' ' + MON[mo - 1] + ' at ' + t;
}

function readOnly() {
	return L.hasViewPermission() === false;
}

/* R116: gzip magic for every file; for the tar.gz files also the tar header of the first entry, where the browser can
   decode a gzip stream (DecompressionStream) */
function gzipMagic(blob) {
	return blob.slice(0, 2).arrayBuffer().then(function(buf) {
		var a = new Uint8Array(buf);
		return a.length === 2 && a[0] === 0x1f && a[1] === 0x8b;
	});
}

function tarHeader(blob) {
	var rd, got = new Uint8Array(0);
	if (typeof DecompressionStream !== 'function' || typeof blob.stream !== 'function')
		return Promise.resolve(true);
	rd = blob.slice(0, TAR_PEEK).stream().pipeThrough(new DecompressionStream('gzip')).getReader();
	function more() {
		if (got.length >= 262)
			return Promise.resolve();
		return rd.read().then(function(r) {
			var next;
			if (r.done)
				return;
			next = new Uint8Array(got.length + r.value.length);
			next.set(got);
			next.set(r.value, got.length);
			got = next;
			return more();
		});
	}
	return more().catch(function() {}).then(function() {
		rd.cancel().catch(function() {});
		return got.length >= 262 && String.fromCharCode.apply(null, got.slice(257, 262)) === 'ustar';
	});
}

function formatOk(kind, blob) {
	return gzipMagic(blob).then(function(ok) {
		return (ok && kind !== 'logs') ? tarHeader(blob) : ok;
	});
}

/* the hand-off to the browser: a hidden link that is clicked once (R116, runbook section 11) */
function hand(blob, name) {
	var url = window.URL.createObjectURL(blob.slice(0, blob.size, 'application/gzip'));
	var link = E('a', { 'href': url, 'download': name, 'hidden': '' }, []);
	document.body.appendChild(link);
	link.click();
	document.body.removeChild(link);
	window.URL.revokeObjectURL(url);
}

function kv(rows) {
	return E('table', { 'class': 'table' }, rows.map(function(r) {
		return E('tr', { 'class': 'tr' }, [
			E('td', { 'class': 'td left lwh-k' }, [r[0]]),
			E('td', { 'class': 'td left lwh-v' }, [r[1]])
		]);
	}));
}

function button(ctx, kind, text) {
	return E('div', { 'class': 'lwh-btns' }, [
		E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-neutral', 'data-lw': 'dl-' + kind,
			'disabled': (readOnly() || ctx.busy) ? '' : null, 'click': function() { return onDownload(ctx, kind); } }, [text])
	]);
}

function statusLine(ctx, kind) {
	var s = ctx.status[kind] || { text: '', cls: '' };
	return E('p', { 'class': 'lwh-status' + (s.cls ? ' lwh-' + s.cls : ''), 'role': 'status', 'data-lw': 'status-' + kind }, [s.text]);
}

function roNote() {
	return readOnly() ? [E('p', { 'class': 'lwh-note', 'data-lw': 'readonly' }, [TXT.readOnly])] : [];
}

/* R116a */
function logsSection(ctx) {
	var l = ctx.info.logs, pieces = num(l.pieces), dm = num(ctx.damaged.logs), parts = [E('h3', {}, [TXT.logsHead])];
	/* the order of all three sections: heading, what the file holds, the warning, the button */
	if (pieces > 0 && str(l.oldest))
		parts.push(kv([[TXT.oldest, whenText(str(l.oldest), str(ctx.info.date))]]));
	else if (pieces <= 0)
		parts.push(E('p', { 'class': 'lwh-lede', 'data-lw': 'no-older' }, [TXT.noOlder]));
	parts.push(E('p', { 'class': 'lwh-note', 'data-lw': 'logs-warn' }, [TXT.logsWarn]));
	parts.push(pieces > 0 ? button(ctx, 'logs', 'Download log history (' + sizeText(num(l.bytes)) + ')') : button(ctx, 'logs', TXT.logsCurrent));
	if (dm > 0)
		parts.push(E('p', { 'class': 'lwh-note', 'data-lw': 'damaged' }, [dm + (dm === 1 ? ' damaged piece' : ' damaged pieces') + ' left out.']));
	parts.push(statusLine(ctx, 'logs'));
	return E('div', { 'class': 'cbi-section lwh-sec', 'data-lw': 'logs' }, parts.concat(roNote()));
}

/* R116b */
function bundleSection(ctx) {
	return E('div', { 'class': 'cbi-section lwh-sec', 'data-lw': 'bundle' }, [
		E('h3', {}, [TXT.bundleHead]),
		E('p', { 'class': 'lwh-lede' }, [TXT.bundleWhat]),
		E('p', { 'class': 'lwh-note', 'data-lw': 'bundle-warn' }, [TXT.bundleWarn]),
		button(ctx, 'bundle', TXT.bundleButton),
		statusLine(ctx, 'bundle')
	].concat(roNote()));
}

/* R116c */
function smsSection(ctx) {
	var s = ctx.info.sms, parts = [E('h3', {}, [TXT.smsHead])];
	if (num(s.files) > 0) {
		if (str(s.last))
			parts.push(kv([[TXT.smsLast, whenText(str(s.last), str(ctx.info.date))]]));
		parts.push(E('p', { 'class': 'lwh-note', 'data-lw': 'sms-warn' }, [TXT.smsWarn]));
		parts.push(button(ctx, 'sms', TXT.smsButton));
		parts.push(statusLine(ctx, 'sms'));
		parts = parts.concat(roNote());
	} else {
		parts.push(E('p', { 'class': 'lwh-lede', 'data-lw': 'no-sms' }, [TXT.noSms]));
	}
	return E('div', { 'class': 'cbi-section lwh-sec', 'data-lw': 'sms' }, parts);
}

function paint(ctx) {
	if (!ctx.info) {
		dom.content(ctx.body, [E('p', { 'class': 'lwh-lede', 'data-lw': 'unavailable' }, [TXT.unavailable])]);
		return;
	}
	dom.content(ctx.body, [logsSection(ctx), bundleSection(ctx), smsSection(ctx)]);
}

function setStatus(ctx, kind, text, cls) {
	ctx.status[kind] = { text: text, cls: cls };
	var el = ctx.root.querySelector('[data-lw=status-' + kind + ']');
	if (el) {
		el.textContent = text;
		el.className = 'lwh-status' + (cls ? ' lwh-' + cls : '');
	}
}

/* R116: "Download started" only for a non-empty file of the size the router announced, in the format of its name;
   the announcement is read with `info` after the file came, from what the router wrote before it sent a byte */
function check(ctx, kind, blob) {
	if (!blob || !blob.size)
		return Promise.reject(new Error('empty'));
	return formatOk(kind, blob).then(function(ok) {
		if (!ok)
			throw new Error('format');
		return loadInfo();
	}).then(function(info) {
		var last = info ? info.last : null;
		if (!last || last.kind !== kind || str(last.error) !== '' || last.bytes !== blob.size)
			throw new Error('size');
		return info;
	});
}

function onDownload(ctx, kind) {
	if (ctx.busy)
		return Promise.resolve();
	ctx.busy = kind;
	setStatus(ctx, kind, TXT.preparing, '');
	paint(ctx);
	return call(kind, 'blob').then(function(blob) {
		return check(ctx, kind, blob).then(function(info) {
			hand(blob, fileName(kind, info));
			ctx.info = info;
			if (kind === 'logs')
				ctx.damaged.logs = num(info.last.damaged);
			setStatus(ctx, kind, TXT.started, 'ok');
		});
	}).catch(function() {
		setStatus(ctx, kind, TXT.failed, 'bad');
	}).then(function() {
		ctx.busy = null;
		if (document.body.contains(ctx.root))
			paint(ctx);
	});
}

return view.extend({
	load: function() {
		return loadInfo();
	},

	render: function(info) {
		var ctx = { info: info, busy: null, status: {}, damaged: { logs: info ? num(info.logs.damaged) : 0 } };
		ctx.body = E('div', { 'data-lw': 'body' });
		ctx.root = E('div', { 'class': 'lwh' }, [
			E('style', {}, [CSS]),
			E('h2', {}, ['Log History']),
			E('p', { 'class': 'lwh-lede', 'data-lw': 'lede' }, [TXT.lede]),
			ctx.body
		]);
		paint(ctx);
		return ctx.root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});

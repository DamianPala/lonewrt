'use strict';
'require baseclass';
'require fs';
'require rpc';
'require lw.internet as lwi';

/* The Speed test section of Status > Internet (SPEC R114 to R114b, R41 to R41d, R109c to R109e, R89a, D395,
   D401). Everything it reads or does goes through /usr/libexec/lw-speedtest-action, called with
   fs.exec_direct: `state` (read) and `start` (write). While a backup network is in use the test is not refused: it
   measures that network and says so (R129, D425). English only (R91d). Every value from the router is
   shown as literal text (R89a): children are arrays, never a lone string.

   The start returns at once and the test runs on the router to its end, also when this page is closed; the
   page reads `state` every FAST_S seconds while a test runs, so the result shows within the 120 s of R114. The
   router makes the refusals of R114a again at the start, and the section then shows that case's text. A
   result shows when the test ran today, or when this page saw it run (a router without a synced clock has no
   today). A session without write access sees the state and the result and no button. Whether the session may
   write is asked of the router once, with the page's load: `session access` for the write part of the group
   `lw-speedtest`; an error or `false` means read only (D401). The page never decides it from the menu's groups. */

var ACTION = '/usr/libexec/lw-speedtest-action';
var GROUP = 'lw-speedtest';
var FAST_S = 5;

var TXT = {
	unreadable: 'Speed test unavailable right now.',
	running: 'A speed test is already running.',
	testing: 'Testing… This takes about 1 minute.',
	edge: 'Speed test unavailable on 2G.',
	edge_3g: 'Speed test unavailable on 3G.',
	failure: 'Reconnect to the internet to run a speed test.',
	noSignal: 'Available once the first check is done.',
	cost: 'The test uses about 330 MB of mobile data and takes about 1 minute.',
	/* R129: in place of the note of R114, with the network between the two parts */
	overHead: 'The test runs over backup Wi-Fi ',
	overTail: ', uses about 330 MB of its data and takes about 1 minute.',
	through: 'Through',
	run: 'Run speed test',
	readOnly: 'This account can only look at this page. Running a speed test needs write access.',
	failTime: 'Speed test failed: it did not finish in time.',
	failServer: 'Speed test failed: no speedtest.net server answered.',
	later: 'Try again later.',
	pingDown: 'The internet itself does not work either (no answer to ping), try again later.',
	pingUp: 'The internet itself works, try again later.'
};

var REFUSAL = {
	unreadable: TXT.unreadable,
	running: TXT.running,
	/* R148b: data off by SMS with no backup network in use (owner, 2026-12-11) */
	data_off: 'Mobile data is off.',
	edge: TXT.edge,
	edge_3g: TXT.edge_3g,
	failure: TXT.failure,
	no_signal: TXT.noSignal
};

function str(v) { return (typeof v === 'string') ? v : ''; }
function whole(v) { return (typeof v === 'number' && isFinite(v) && v >= 0) ? Math.floor(v) : null; }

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

/* a state the program gave: the flags the page decides by must be there */
function validState(d) {
	return !!d && typeof d === 'object' && d.ok === true && d.code === 'state' && typeof d.available === 'boolean' &&
		typeof d.running === 'boolean' && typeof d.reason === 'string';
}

function call(name) {
	return Promise.resolve().then(function() {
		if (name === 'start')
			return fs.exec_direct(ACTION, ['start'], 'json');
		return fs.exec_direct(ACTION, ['state'], 'json');
	}).catch(function() {
		return null;
	});
}

function readState() {
	return call('state').then(function(d) { return validState(d) ? d : null; });
}

function fill(n, parts) {
	while (n.firstChild)
		n.removeChild(n.firstChild);
	parts.forEach(function(p) { n.appendChild(p); });
}

/* R41a: the verdict on the rounded download */
function verdict(mbit) {
	return (mbit >= 50) ? 'fast' : (mbit >= 10) ? 'OK' : (mbit >= 2) ? 'slow' : 'very slow';
}

/* R129: the network a test went through, or one in use now, from the hex the router gives; empty for none */
function networkOf(hex) {
	return (typeof hex === 'string' && hex !== '') ? lwi.ssid(hex) : '';
}

function row(k, v) {
	return E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left lwi-k' }, [k]), E('td', { 'class': 'td left lwi-v' }, [v])]);
}

/* R114: the result of a good test */
function okBlock(r) {
	var dl = whole(r.download), ul = whole(r.upload), ping = whole(r.ping), jit = whole(r.jitter);
	var km = whole(r.distance), mb = whole(r.used_mb), server = str(r.server);
	var line = 'Ping ' + (ping !== null ? ping + ' ms' : 'unknown');
	var out = [];
	if (jit !== null)
		line += ' · jitter ' + jit + ' ms';
	line += ' · server ' + (server || 'unknown') + (server && km !== null ? ', ' + km + ' km' : '');
	if (mb !== null)
		line += ' · used about ' + mb + ' MB';
	var through = networkOf(r.through_hex), rows = [
		row('Download', dl !== null ? dl + ' Mbit/s · ' + verdict(dl) : 'unknown'),
		row('Upload', ul !== null ? ul + ' Mbit/s' : 'unknown')
	];
	/* R129: the first row names the backup Wi-Fi the test went through; no data used then (not wwan0's) */
	if (through)
		rows.unshift(row(TXT.through, E('span', { 'data-lw': 'through' }, ['backup Wi-Fi ', E('bdi', {}, [through])])));
	out.push(E('table', { 'class': 'table', 'data-lw': 'result' }, rows));
	out.push(E('p', { 'class': 'lwi-hint', 'data-lw': 'detail' }, [line]));
	if (r.prev && typeof r.prev === 'object' && /^\d\d:\d\d$/.test(str(r.prev.at)) && whole(r.prev.download) !== null &&
		whole(r.prev.upload) !== null)
		out.push(E('p', { 'class': 'lwi-hint', 'data-lw': 'previous' }, ['Previous today at ' + r.prev.at + ': download ' +
			r.prev.download + ' Mbit/s · upload ' + r.prev.upload + ' Mbit/s']));
	return out;
}

/* R114, R41c: what failed and the ping verdict of that test's own run */
function failBlock(r) {
	var what = (r.reason === 'timeout' || r.reason === 'gone') ? TXT.failTime : TXT.failServer;
	var np = str(r.net_ping), verdictText = TXT.later;
	if (np === 'down')
		verdictText = TXT.pingDown;
	else if (np === 'up')
		verdictText = TXT.pingUp;
	else if (/^\d{1,5}$/.test(np))
		verdictText = 'The internet itself works (ping ' + np + ' ms), try again later.';
	return [E('p', { 'class': 'lwi-bad', 'data-lw': 'failure' }, [what]), E('p', { 'class': 'lwi-descr', 'data-lw': 'failure-ping' }, [verdictText])];
}

return baseclass.extend({
	read: readState,
	canWrite: canWrite,

	/* create(first, env): the section for the first read. env: poll (LuCI's) and alive() while the page is there */
	create: function(first, env, write) {
		var c = { st: first, write: write === true, busy: false, here: false, watched: !!first && first.running === true, fast: null };
		var node = E('div', { 'class': 'cbi-section lwi-sec', 'data-lw': 'speedtest' });

		function running() {
			return !!c.st && c.st.running === true;
		}

		function shown() {
			var r = c.st && c.st.result;
			if (!r || typeof r !== 'object' || (r.status !== 'ok' && r.status !== 'fail'))
				return null;
			return (r.today === true || c.watched) ? r : null;
		}

		function paint() {
			var s = c.st, ro = !c.write, parts = [E('h3', {}, ['Speed test'])], r = shown();
			if (!s) {
				parts.push(E('p', { 'class': 'lwi-descr', 'data-lw': 'refusal', 'data-reason': 'unreadable' }, [TXT.unreadable]));
			} else if (running()) {
				parts.push(E('p', { 'class': 'lwi-descr', 'data-lw': c.here ? 'testing' : 'refusal', 'data-reason': 'running', 'role': 'status' },
					[c.here ? TXT.testing : TXT.running]));
			} else {
				if (r)
					parts = parts.concat(r.status === 'ok' ? okBlock(r) : failBlock(r));
				if (!s.available) {
					parts.push(E('p', { 'class': 'lwi-descr', 'data-lw': 'refusal', 'data-reason': s.reason },
						[REFUSAL[s.reason] || TXT.unreadable]));
				} else if (ro) {
					parts.push(E('p', { 'class': 'lwi-hint', 'data-lw': 'readonly' }, [TXT.readOnly]));
				} else {
					var over = networkOf(s.backup_hex);
					parts.push(E('p', { 'class': 'lwi-descr', 'data-lw': 'cost' },
						over ? [TXT.overHead, E('bdi', {}, [over]), TXT.overTail] : [TXT.cost]));
					parts.push(E('div', { 'class': 'lwi-btns' }, [
						E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-action important', 'data-lw': 'run',
							'disabled': c.busy ? '' : null, 'click': c.click }, [TXT.run])
					]));
				}
			}
			fill(node, parts);
		}

		/* while a test runs, read the state every FAST_S seconds; the page's own 30 s read does the rest */
		function loop() {
			if (running() && !c.fast) {
				c.fast = function() { return c.refresh(); };
				env.poll.add(c.fast, FAST_S);
			} else if (!running() && c.fast) {
				env.poll.remove(c.fast);
				c.fast = null;
			}
		}

		c.apply = function(d) {
			if (validState(d)) {
				if (d.running === true)
					c.watched = true;
				else
					c.here = false;
				c.st = d;
			}
			loop();
			paint();
		};

		/* a state that cannot be read keeps the last good one, but a section that never had one says so */
		c.refresh = function() {
			if (!env.alive()) {
				if (c.fast) { env.poll.remove(c.fast); c.fast = null; }
				return Promise.resolve();
			}
			return readState().then(function(d) {
				if (!env.alive())
					return;
				if (d)
					c.apply(d);
				else if (!c.st)
					paint();
			});
		};

		/* R114: the click starts the test; R114b: the router may refuse it, whatever the page showed */
		c.click = function() {
			if (c.busy || !c.write || running())
				return Promise.resolve();
			c.busy = true;
			paint();
			return call('start').then(function(r) {
				var code = r && typeof r.code === 'string' ? r.code : '';
				c.busy = false;
				if (!env.alive())
					return;
				if (r && r.ok === true && code === 'started') {
					c.here = true;
					c.watched = true;
					c.st = Object.assign({}, c.st || {}, { ok: true, code: 'state', available: false, reason: 'running', running: true });
					loop();
					paint();
					return c.refresh();
				}
				c.here = false;
				var reason = REFUSAL[code] ? code : 'unreadable';
				c.st = Object.assign({}, c.st || {}, { ok: true, code: 'state', available: false, reason: reason, running: reason === 'running' });
				loop();
				paint();
				return c.refresh();
			});
		};

		c.node = node;
		loop();
		paint();
		return c;
	}
});

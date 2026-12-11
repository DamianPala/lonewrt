'use strict';
'require baseclass';
'require fs';

/* What the Overview widget Internet and Status > Internet share (SPEC R109 to R111e, R89a, D391): the one
   read of /usr/libexec/lw-internet-action, the rows of the table of R110 in words, and the formats of times.
   English only (R91d). Every value that comes from the router is shown as literal text (R89a): children are
   arrays, never a lone string. */

var ACTION = '/usr/libexec/lw-internet-action';
var MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/* the colours of the verdicts live in classes; the words carry the meaning, the colour only backs them (R110) */
var CSS = [
	'.lwi { font-size: 14px }',
	'.lwi * { box-sizing: border-box }',
	'.lwi p { margin: 0 }',
	'.lwi .lwi-verdict { font-size: 18px; line-height: 1.3; font-weight: 700; overflow-wrap: anywhere }',
	'.lwi .lwi-descr { margin-top: 4px; overflow-wrap: anywhere }',
	'.lwi .lwi-ok { color: #1e7b34 }',
	'.lwi .lwi-warn { color: #8a5a00 }',
	'.lwi .lwi-bad { color: #b3261e }',
	'.lwi .lwi-muted { opacity: .8 }',
	'.lwi a { overflow-wrap: anywhere }',
	'[data-darkmode="true"] .lwi .lwi-ok { color: #6fd08c }',
	'[data-darkmode="true"] .lwi .lwi-warn { color: #f0c36d }',
	'[data-darkmode="true"] .lwi .lwi-bad { color: #ff8a80 }'
].join('\n');

function str(v) { return (typeof v === 'string') ? v : ''; }
function pad(n) { return (n < 10 ? '0' : '') + n; }

/* a time of the reply: {at, local: "YYYY-MM-DD HH:MM", approx}; no time is at 0 */
function known(t) {
	return !!t && typeof t === 'object' && t.at > 0 && /^\d{4}-\d\d-\d\d \d\d:\d\d$/.test(str(t.local));
}

/* R109a, R128: a network name arrives as hex of its bytes (R128a) and is shown as text. Bytes that are not
   UTF-8 show as `[SSID <hex>]`, as the list of the router (B1) does, so the name is never a guess. */
function ssidText(hex) {
	if (typeof hex !== 'string' || !/^([0-9a-f]{2}){1,32}$/.test(hex))
		return '';
	var b = new Uint8Array(hex.length / 2);
	for (var i = 0; i < b.length; i++)
		b[i] = parseInt(hex.substr(i * 2, 2), 16);
	try {
		return new TextDecoder('utf-8', { fatal: true }).decode(b);
	} catch {
		return '[SSID ' + hex + ']';
	}
}

return baseclass.extend({
	css: CSS,

	ssid: ssidText,

	/* R128: a backup network is in use and the status could be read (row 1 stands above it, R128 and R110) */
	backupActive: function(d) {
		return !!d && d.ok !== false && d.row !== 1 && !!d.backup && d.backup.active === true && ssidText(d.backup.ssid_hex) !== '';
	},

	/* R110, R110a, R148: data is off by SMS and the program could read its files; it needs no status of the repair */
	dataOff: function(d) {
		return !!d && d.ok !== false && d.data_off === true;
	},

	/* R128: 4G down since, from the repair's first offline cycle, else from the click's own check (B3, R131b) */
	downSince: function(d) {
		var t = known(d.since) ? d.since : (d.backup && known(d.backup.down) ? d.backup.down : null);
		return t ? this.hhmm(t) : '';
	},

	/* the one read. It never rejects: an answer that is not the state, or no answer at all, is `failed`, which
	   shows row 1 (R110, R110a, R111e) */
	read: function() {
		return Promise.resolve().then(function() {
			return fs.exec_direct(ACTION, ['state'], 'json');
		}).then(function(r) {
			if (r && typeof r === 'object' && r.ok === true && r.code === 'state' &&
				typeof r.row === 'number' && r.row >= 1 && r.row <= 7 && Math.floor(r.row) === r.row)
				return r;
			return { ok: false, row: 1, failed: true };
		}).catch(function() {
			return { ok: false, row: 1, failed: true };
		});
	},

	/* "14:02", with "~" before it while the clock was not set (R40b); empty for no time */
	hhmm: function(t) {
		return known(t) ? (t.approx ? '~' : '') + t.local.slice(11, 16) : '';
	},

	/* "today at 11:05", "yesterday at 18:40", "5 Nov at 09:12" (R113's way), "~" before it when approximate */
	when: function(t, nowLocal) {
		if (!known(t))
			return 'unknown';
		var day = t.local.slice(0, 10), hm = t.local.slice(11, 16), now = str(nowLocal).slice(0, 10), text;
		var m = /^(\d{4})-(\d\d)-(\d\d)$/.exec(now), yday = '';
		if (m)
			yday = new Date(Date.UTC(+m[1], +m[2] - 1, +m[3] - 1)).toISOString().slice(0, 10);
		if (day === now)
			text = 'today at ' + hm;
		else if (day === yday)
			text = 'yesterday at ' + hm;
		else
			text = (+day.slice(8, 10)) + ' ' + MON[(+day.slice(5, 7)) - 1] + ' at ' + hm;
		return (t.approx ? '~' : '') + text;
	},

	/* "32 min", "1 h 05 min", "2 d 4 h", as the bot says a span (R39c) */
	span: function(s) {
		var m = Math.max(1, Math.round(s / 60));
		if (m < 60)
			return m + ' min';
		if (m < 1440)
			return Math.floor(m / 60) + ' h ' + pad(m % 60) + ' min';
		return Math.floor(m / 1440) + ' d ' + Math.floor(m % 1440 / 60) + ' h';
	},

	/* the verdict and the sentence under it for the row of R110, as an array of nodes. opts.hushed leaves out
	   `Nothing to do yet.` of row 6 while the button `Use backup Wi-Fi now` stands beside it (R131) */
	verdict: function(d, hrefs, opts) {
		var row = d.row, since = this.hhmm(d.since), pre = since ? 'Since ' + since + '. ' : '';
		var cls = 'lwi-muted', head, more = null;
		if (this.backupActive(d)) {
			/* R128: above the SIM row, the EDGE row and the start-up row, so a SIM fault or the first 10 min
			   after a start do not hide that the internet works */
			var down = this.downSince(d), tail, name = ssidText(d.backup.ssid_hex);
			if (d.backup.connected === false)
				/* R128c: the router's Wi-Fi client lost its connection to the network, also in manual use; shown at
				   once, where the cycle would find it within 5 minutes */
				return [
					E('p', { 'class': 'lwi-verdict lwi-warn', 'data-lw': 'verdict', 'data-row': 'backup-lost' }, ['Backup Wi-Fi connection lost']),
					E('p', { 'class': 'lwi-descr', 'data-lw': 'descr' }, [
						'The connection to ', E('bdi', { 'data-lw': 'backup-name' }, [name]), ' was lost. The router checks again within 5 minutes.'
					])
				];
			var off = this.dataOff(d);
			if (d.backup.manual === true) {
				/* R131i, R110e: chosen by hand; 4G works too, or is down since a time (no time known, no guess); the
				   watcher's own time wins while its loss is newer than the newest cycle. R148f: `4G off by SMS` while data is off */
				if (d.lost && d.lost.newer === true && known(d.lost.since))
					down = this.hhmm(d.lost.since);
				tail = off ? 'Chosen in LuCI. 4G off by SMS.' : d.lte_online === true ? 'Chosen in LuCI. 4G works too.' :
					'Chosen in LuCI. ' + (down ? '4G down since ' + down + '.' : '4G is down now.');
			} else if (off)
				/* R148f: said in place of `4G down since <time>`; 4G stays off until `data on`, so no return by itself */
				tail = '4G off by SMS. Send data on from an admin number to turn it back on.';
			else
				tail = (down ? '4G down since ' + down + '. ' : '') + 'The router returns to 4G by itself.';
			return [
				E('p', { 'class': 'lwi-verdict lwi-warn', 'data-lw': 'verdict', 'data-row': 'backup' }, ['Internet works (backup Wi-Fi)']),
				E('p', { 'class': 'lwi-descr', 'data-lw': 'descr' }, [
					'Through ', E('bdi', { 'data-lw': 'backup-name' }, [name]), '. ' + tail
				])
			];
		}
		if (this.dataOff(d))
			/* R110: after the backup rows, before the row of R110d and rows 2 to 7; muted like rows 1 and 2, and shown also
			   with no status of the repair in this boot or one older than 15 min (R110a) */
			return [
				E('p', { 'class': 'lwi-verdict lwi-muted', 'data-lw': 'verdict', 'data-row': 'data-off' }, ['Mobile data is off']),
				E('p', { 'class': 'lwi-descr', 'data-lw': 'descr' }, ['It was turned off by SMS. Send data on from an admin number to turn it back on.'])
			];
		if (row !== 1 && d.lost && d.lost.active === true) {
			/* R110d: the session watcher lost the 4G data session; above rows 2 to 7, below the backup rows */
			var at = this.hhmm(d.lost.since);
			return [
				E('p', { 'class': 'lwi-verdict lwi-warn', 'data-lw': 'verdict', 'data-row': 'lost' }, ['4G connection lost, reconnecting']),
				E('p', { 'class': 'lwi-descr', 'data-lw': 'descr' }, ['The router lost the 4G data connection' + (at ? ' at ' + at : '') + ' and is reconnecting.'])
			];
		}
		switch (row) {
		case 2:
			head = 'Checking the connection after startup';
			more = ['This can take up to 10 minutes.'];
			break;
		case 3:
			cls = 'lwi-bad';
			head = 'Internet does not work';
			more = (d.sim_pin === true) ?
				['SIM PIN required. ', E('a', { 'href': hrefs.wwan, 'data-lw': 'wwan' }, ['Open WWAN settings']), ' to enter it.'] :
				['The SIM card is not ready. Check the card.'];
			break;
		case 4:
			cls = 'lwi-warn';
			if (d.radio === 'lte') {
				head = 'Internet works (4G in 2G backup mode)';
				more = ['The router returns to its normal 4G mode by itself.'];
			} else {
				head = d.radio === '3g' ? 'Internet works, but slower (3G backup)' : 'Internet works, but slow (2G backup)';
				more = ['The router switches back to 4G by itself when it can.'];
			}
			break;
		case 5:
			cls = 'lwi-bad';
			head = 'Internet does not work';
			more = [pre + 'The router could not reconnect by itself. If you are near it, unplug it for 10 seconds, then plug it back in.'];
			break;
		case 6:
			cls = 'lwi-bad';
			head = 'Internet does not work';
			more = [pre + 'The router is trying to reconnect.' + (opts && opts.hushed ? '' : ' Nothing to do yet.')];
			break;
		case 7:
			cls = 'lwi-ok';
			head = 'Internet works';
			break;
		default:
			head = 'Internet status unavailable';
			more = ['The router\'s status cannot be read right now.'];
		}
		var out = [E('p', { 'class': 'lwi-verdict ' + cls, 'data-lw': 'verdict', 'data-row': String(row) }, [head])];
		if (more)
			out.push(E('p', { 'class': 'lwi-descr', 'data-lw': 'descr' }, more));
		return out;
	}
});

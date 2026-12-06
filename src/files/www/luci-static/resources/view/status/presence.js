'use strict';
'require view';
'require dom';
'require fs';
'require ui';

/* Status > Presence (SPEC R87 to R87i, R84c, R117, D228, D255, D324 to D326, D397, D404). English only (R91d). Everything it reads or
   changes goes through /usr/libexec/lw-presence-action, called with fs.exec_direct. */

var ACTION = '/usr/libexec/lw-presence-action';
var RETRY_MS = 10000;
var RETRY_MAX = 6;
var SAVED_MS = 2500;
/* a cap on what the field takes, far above the 24 characters the router keeps (a character outside the BMP is two
   units here and one there, R117), so a pasted page does not travel as an argument */
var NAME_MAX_INPUT = 200;
var MON = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
var MONTHS = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
/* colours live in CSS (lwp-c-*), never inline, so LuCI's dark mode can swap them (R87, D324) */
var LEVEL = { n: 'no data', e: 'empty', q: 'quiet', '-': '' };
var DAY = { stay: 1, visit: 1, empty: 1, nodata: 1, future: 1 };

var CSS = [
	/* light values first; LuCI's dark mode ([data-darkmode="true"]) swaps them further down (R87, D324) */
	'.lwp { font-size: 14px }',
	'.lwp * { box-sizing: border-box }',
	'.lwp p { margin: 0 }',
	'.lwp h3 { margin: 0; font-size: 17px; font-weight: 700; color: #1c2630; border: 0; padding: 0 }',
	'.lwp .lwp-note { color: #4a5866; font-size: 12px }',
	'.lwp [data-lw=body] > .lwp-note { color: inherit; opacity: .8 }',
	'.lwp .lwp-lede { color: inherit; opacity: .8; max-width: 760px; margin: 0 0 14px }',
	'.lwp .lwp-error { color: #8a1c1c; background: #fdecea; border-radius: 6px; padding: 6px 10px; font-weight: 600; margin: 0 0 10px }',
	'.lwp .lwp-switch { display: flex; align-items: center; gap: 10px; font-size: 15px; font-weight: 600; margin-bottom: 8px }',
	'.lwp input[type=checkbox] { margin: 0 }',
	'.lwp .lwp-cards { display: grid; grid-template-columns: repeat(auto-fit, minmax(240px, 1fr)); gap: 12px; margin: 0 0 18px }',
	'.lwp .lwp-card, .lwp .lwp-sec { color: #1c2630; background: #fff; border: 1px solid #dde3e9; border-radius: 8px; padding: 16px; display: flex; flex-direction: column; gap: 8px }',
	'.lwp .lwp-sec { margin: 0 0 18px; padding: 18px; gap: 12px }',
	'.lwp .lwp-k { font-size: 12px; color: #4a5866 }',
	'.lwp .lwp-v { font-size: 22px; font-weight: 700; overflow-wrap: anywhere }',
	'.lwp .lwp-v.lwp-on { color: #1a5a92 }',
	'.lwp .lwp-s { font-size: 13px; color: #4a5866 }',
	'.lwp .lwp-head { display: flex; flex-wrap: wrap; justify-content: space-between; align-items: baseline; gap: 8px }',
	'.lwp .lwp-legend { display: flex; flex-wrap: wrap; align-items: center; gap: 6px 14px; font-size: 12px; color: #33414e }',
	'.lwp .lwp-legend > span { display: flex; align-items: center; gap: 4px }',
	'.lwp .lwp-sw { width: 13px; height: 13px; border-radius: 3px; border: 1px solid #c9d2db; display: inline-block }',
	'.lwp .lwp-sw.lwp-hr { width: 18px; height: 11px; border-radius: 2px }',
	'.lwp table { width: 100%; border-collapse: collapse; font-size: 14px; background: #fff }',
	'.lwp th { text-align: left; color: #4a5866; font-size: 12px; font-weight: 600; padding: 6px 10px; border-bottom: 1px solid #dde3e9; background: #fff }',
	'.lwp td { padding: 8px 10px; border-bottom: 1px solid #eef1f4; background: #fff; color: #1c2630 }',
	'.lwp .lwp-months { display: grid; grid-template-columns: repeat(auto-fill, minmax(170px, 1fr)); gap: 18px 22px }',
	'.lwp .lwp-month { display: flex; flex-direction: column; gap: 6px }',
	'.lwp .lwp-month .lwp-head { align-items: baseline; flex-wrap: nowrap }',
	'.lwp .lwp-mname { font-size: 13px; font-weight: 600 }',
	'.lwp .lwp-msum { font-size: 11px; color: #4a5866 }',
	'.lwp .lwp-wd, .lwp .lwp-days { display: grid; grid-template-columns: repeat(7, minmax(0, 1fr)); gap: 3px }',
	'.lwp .lwp-wd { font-size: 9px; color: #4a5866; text-align: center }',
	'.lwp .lwp-day { height: 20px; border-radius: 3px; border: 1px solid #dde3e9 }',
	'.lwp .lwp-day.lwp-today { border: 2px solid #1c2630 }',
	'.lwp .lwp-day.lwp-blank { border: 0; background: transparent }',
	'.lwp .lwp-scroll { overflow-x: auto; max-width: 100% }',
	'.lwp .lwp-grid { display: flex; gap: 6px; width: max-content }',
	'.lwp .lwp-hlab { position: sticky; left: 0; z-index: 2; background: #fff; display: flex; flex-direction: column; gap: 1px; padding: 15px 2px 0 0; font: 10px monospace; color: #4a5866 }',
	'.lwp .lwp-hlab span { height: 11px; line-height: 11px; width: 22px; text-align: right }',
	'.lwp .lwp-col { display: flex; flex-direction: column; gap: 1px; align-items: center }',
	'.lwp .lwp-dlab { height: 14px; font-size: 10px; color: #4a5866 }',
	'.lwp .lwp-cell { width: 30px; height: 11px; border-radius: 1px; border: 1px solid transparent }',
	'.lwp .lwp-opt { display: flex; align-items: center; gap: 10px; min-height: 40px; font-size: 14px }',
	'.lwp .lwp-dev { display: grid; grid-template-columns: minmax(0, 2fr) minmax(0, 2fr) minmax(0, 1fr); gap: 4px 12px; align-items: center; padding: 8px 10px; border-bottom: 1px solid #eef1f4 }',
	'.lwp .lwp-dev.lwp-dh { color: #4a5866; font-size: 12px; font-weight: 600; border-bottom-color: #dde3e9 }',
	'.lwp .lwp-namew { display: flex; align-items: center; gap: 8px }',
	'.lwp .lwp-namew input[type=text] { flex: 1 1 auto; width: 100%; min-width: 0; max-width: 280px; height: 36px }',
	'.lwp .lwp-namew .lwp-saved { margin: 0; white-space: nowrap }',
	'.lwp .lwp-mac { font: 11px monospace; color: #4a5866 }',
	'.lwp select { width: 100%; min-height: 36px }',
	'.lwp .lwp-btns { display: flex; flex-wrap: wrap; gap: 10px }',
	'.lwp .lwp-c-stay { background: #1f5f99 }',
	'.lwp .lwp-c-visit { background: #9ec5e8 }',
	'.lwp .lwp-c-empty { background: #e8ecf0; border-color: #e8ecf0 }',
	'.lwp .lwp-c-l- { background: #ffffff }',
	/* R87c, D325: no data and a day to come are holes (an outline, no fill), an empty day is filled */
	'.lwp .lwp-c-nodata, .lwp .lwp-c-future, .lwp .lwp-c-ln { background: transparent; border-color: #cad2da }',
	'.lwp .lwp-c-le { background: #f1f3f5; border-color: #f1f3f5 }',
	'.lwp .lwp-c-lq { background: #cfe1f2 }',
	'.lwp .lwp-c-l1 { background: #9ecae1 }',
	'.lwp .lwp-c-l2 { background: #6baed6 }',
	'.lwp .lwp-c-l3 { background: #2171b5 }',
	'.lwp .lwp-c-l4 { background: #08306b }',
	'[data-darkmode="true"] .lwp h3, [data-darkmode="true"] .lwp .lwp-card, [data-darkmode="true"] .lwp .lwp-sec, [data-darkmode="true"] .lwp td { color: var(--text-color-highest) }',
	'[data-darkmode="true"] .lwp .lwp-card, [data-darkmode="true"] .lwp .lwp-sec { background: var(--background-color-medium); border-color: var(--border-color-medium) }',
	'[data-darkmode="true"] .lwp table, [data-darkmode="true"] .lwp th, [data-darkmode="true"] .lwp td, [data-darkmode="true"] .lwp .lwp-hlab { background: var(--background-color-medium) }',
	'[data-darkmode="true"] .lwp th, [data-darkmode="true"] .lwp .lwp-dev.lwp-dh, [data-darkmode="true"] .lwp .lwp-stays tr { border-color: var(--border-color-medium) }',
	'[data-darkmode="true"] .lwp td, [data-darkmode="true"] .lwp .lwp-dev { border-color: var(--border-color-low) }',
	'[data-darkmode="true"] .lwp .lwp-note, [data-darkmode="true"] .lwp .lwp-k, [data-darkmode="true"] .lwp .lwp-s, [data-darkmode="true"] .lwp .lwp-legend, [data-darkmode="true"] .lwp .lwp-msum, [data-darkmode="true"] .lwp .lwp-wd, [data-darkmode="true"] .lwp .lwp-dlab, [data-darkmode="true"] .lwp .lwp-hlab, [data-darkmode="true"] .lwp .lwp-mac, [data-darkmode="true"] .lwp th, [data-darkmode="true"] .lwp .lwp-dev.lwp-dh, [data-darkmode="true"] .lwp .lwp-stays td::before { color: var(--text-color-high) }',
	'[data-darkmode="true"] .lwp .lwp-v.lwp-on { color: #6cb4ee }',
	'[data-darkmode="true"] .lwp .lwp-error { color: #ffb4ab; background: #5c1f1a }',
	'[data-darkmode="true"] .lwp .lwp-sw, [data-darkmode="true"] .lwp .lwp-day { border-color: #4a4a4a }',
	'[data-darkmode="true"] .lwp .lwp-day.lwp-today { border-color: #ffffff }',
	'[data-darkmode="true"] .lwp .lwp-c-stay { background: #4a90d0 }',
	'[data-darkmode="true"] .lwp .lwp-c-visit { background: #2c5578 }',
	'[data-darkmode="true"] .lwp .lwp-c-empty, [data-darkmode="true"] .lwp .lwp-c-l-, [data-darkmode="true"] .lwp .lwp-c-le { background: #3a3a3a; border-color: #3a3a3a }',
	'[data-darkmode="true"] .lwp .lwp-c-nodata, [data-darkmode="true"] .lwp .lwp-c-future, [data-darkmode="true"] .lwp .lwp-c-ln { background: transparent; border-color: #3e3e3e }',
	'[data-darkmode="true"] .lwp .lwp-c-lq { background: #2a3f52 }',
	'[data-darkmode="true"] .lwp .lwp-c-l1 { background: #2c5d8a }',
	'[data-darkmode="true"] .lwp .lwp-c-l2 { background: #3b7cc0 }',
	'[data-darkmode="true"] .lwp .lwp-c-l3 { background: #6aa8e0 }',
	'[data-darkmode="true"] .lwp .lwp-c-l4 { background: #b0d6f5 }',
	'.lwp .lwp-saved { color: #1e7b34; font-size: 13px; font-weight: 600; margin-left: 4px }',
	'.lwp .lwp-selw { display: flex; flex-direction: column; gap: 2px }',
	'.lwp .lwp-selw .lwp-saved { margin: 0 }',
	'[data-darkmode="true"] .lwp .lwp-saved { color: #6fd08c }',
	'@media (max-width: 600px) {',
	'.lwp .lwp-stays thead { display: none }',
	'.lwp .lwp-stays tr { display: block; padding: 6px 0; border-bottom: 1px solid #dde3e9 }',
	'.lwp .lwp-stays td { display: flex; justify-content: space-between; gap: 12px; border: 0; padding: 3px 10px }',
	'.lwp .lwp-stays td::before { content: attr(data-label); color: #4a5866 }',
	'.lwp .lwp-dev { grid-template-columns: minmax(0, 1fr) }',
	'.lwp .lwp-namew input[type=text] { max-width: none }',
	'.lwp .lwp-dev.lwp-dh { display: none }',
	/* the 44 px touch targets belong to the phone layout of R87h; on a wide screen the buttons and the switch have LuCI's own size */
	'.lwp .lwp-switch { min-height: 44px }',
	'.lwp .lwp-btn { flex: 1 1 100%; min-height: 44px; padding: 0 16px; display: inline-flex; align-items: center; justify-content: center }',
	'}'
].join('\n');

function call(args, type) {
	return fs.exec_direct(ACTION, args, type || 'json');
}

function loadSummary() {
	return call(['summary']).then(function(d) {
		return (d && d.presence) ? d : { presence: 'unknown', error: 'read' };
	}).catch(function() {
		return { presence: 'unknown', error: 'read' };
	});
}

function pad(n) { return (n < 10 ? '0' : '') + n; }
function num(s) { return parseInt(s, 10); }
function plural(n, word) { return n + ' ' + word + (n === 1 ? '' : 's'); }
function dm(s) { return num(s.slice(8, 10)) + ' ' + MON[num(s.slice(5, 7)) - 1]; }
function dmHm(s) { return dm(s) + ' ' + s.slice(11, 16); }
function monthName(ym) { return MONTHS[num(ym.slice(5, 7)) - 1]; }

/* a run of hours without a sample, as R82a words it: `4 Nov`, `3–5 Nov`, `16 Nov 03–07`,
   `3 Nov 22 – 5 Nov 07` (the end is the end of the last hour) */
function gapText(g) {
	var sd = g.first.slice(0, 10), ed = g.last.slice(0, 10);
	var sh = num(g.first.slice(11, 13)), eh = num(g.last.slice(11, 13)) + 1;
	if (sh === 0 && eh === 24) {
		if (sd === ed)
			return dm(sd);
		return sd.slice(0, 7) === ed.slice(0, 7) ? num(sd.slice(8)) + '–' + dm(ed) : dm(sd) + ' – ' + dm(ed);
	}
	if (sd === ed)
		return dm(sd) + ' ' + pad(sh) + '–' + pad(eh);
	var end = dm(ed) + ' ' + pad(eh % 24);
	if (eh === 24) {
		var next = new Date(Date.UTC(num(ed.slice(0, 4)), num(ed.slice(5, 7)) - 1, num(ed.slice(8)) + 1));
		end = next.getUTCDate() + ' ' + MON[next.getUTCMonth()] + ' 00';
	}
	return dm(sd) + ' ' + pad(sh) + ' – ' + end;
}

function seenText(d) {
	if (d.always)
		return 'always';
	if (d.now)
		return dmHm(d.first) + ' – now';
	if (d.first.slice(0, 10) === d.last.slice(0, 10))
		return dmHm(d.first) + ' – ' + d.last.slice(11, 16);
	return dmHm(d.first) + ' – ' + dmHm(d.last);
}

function swatch(c, extra) {
	return E('span', { 'class': 'lwp-sw lwp-c-' + c + (extra ? ' ' + extra : '') });
}

function legendItem(bg, text, extra) {
	return E('span', {}, [swatch(bg, extra), text]);
}

function notify(text) {
	ui.addNotification(null, E('p', {}, [text]), 'danger');
}

/* the cards (R87a) */
function nowCard(n) {
	var value, sub = '', cls = 'lwp-v';
	if (n.state === 'someone') {
		value = 'Someone there';
		cls += ' lwp-on';
		sub = 'since ' + dmHm(n.since) + ' · ' + plural(n.phones, 'device');
		if (n.active.length)
			sub += ', ' + n.active.join(', ') + ' active';
	} else if (n.state === 'empty') {
		value = 'Empty';
		sub = n.since ? 'since ' + dmHm(n.since) : '';
	} else {
		value = n.since ? 'No data since ' + dmHm(n.since) : 'No data yet';
	}
	return E('div', { 'class': 'lwp-card', 'data-lw': 'card-now' }, [
		E('span', { 'class': 'lwp-k' }, 'Now'),
		E('span', { 'class': cls }, [value]),
		E('span', { 'class': 'lwp-s' }, [sub])
	]);
}

function nightCards(d) {
	var cur = d.nights.current, name = monthName(cur.month);
	return [
		E('div', { 'class': 'lwp-card', 'data-lw': 'card-month' }, [
			E('span', { 'class': 'lwp-k' }, [name + ' so far']),
			E('span', { 'class': 'lwp-v' }, [plural(cur.nights, 'night')]),
			E('span', { 'class': 'lwp-s' }, [(cur.nights === 1 ? 'night' : 'nights') + ' in ' + name + ', across ' + plural(cur.stays, 'stay')])
		]),
		E('div', { 'class': 'lwp-card', 'data-lw': 'card-year' }, [
			E('span', { 'class': 'lwp-k' }, 'Last 12 months'),
			E('span', { 'class': 'lwp-v' }, [plural(d.nights.total, 'night')]),
			E('span', { 'class': 'lwp-s' }, [d.nights.busiest ? 'busiest month: ' + monthName(d.nights.busiest) : 'no nights yet'])
		])
	];
}

/* the stays of the last 30 days (R87b) */
function staysSection(d) {
	var rows = d.stays.map(function(s) {
		return E('tr', {}, [
			E('td', { 'data-label': 'From' }, [dmHm(s.start)]),
			E('td', { 'data-label': 'To' }, [s.ongoing ? 'now' : dmHm(s.end)]),
			E('td', { 'data-label': 'Nights' }, [s.ongoing ? s.nights + ' so far' : String(s.nights)]),
			E('td', { 'data-label': 'Devices most at once' }, [String(s.phones)])
		]);
	});
	if (!rows.length)
		rows = [E('tr', {}, [E('td', { 'colspan': 4 }, 'No stays in the last 30 days.')])];
	return E('section', { 'class': 'lwp-sec', 'data-lw': 'stays' }, [
		E('h3', {}, 'Stays, last 30 days'),
		E('table', { 'class': 'lwp-stays' }, [
			E('thead', {}, E('tr', {}, ['From', 'To', 'Nights', 'Devices most at once'].map(function(t) { return E('th', {}, t); }))),
			E('tbody', {}, rows)
		]),
		E('p', { 'class': 'lwp-note' }, 'A stay is the time someone lived in the flat, from arrival until everyone left. A day out doesn\'t end it; new guests start a new one. The CSV has all stays and every hour.')
	]);
}

/* the 12 months (R87c) */
function monthNode(m, today) {
	var y = num(m.month.slice(0, 4)), mi = num(m.month.slice(5, 7)) - 1;
	var lead = (new Date(Date.UTC(y, mi, 1)).getUTCDay() + 6) % 7;
	var len = new Date(Date.UTC(y, mi + 1, 0)).getUTCDate();
	var cells = [], i, key, state;
	for (i = 0; i < lead; i++)
		cells.push(E('div', { 'class': 'lwp-day lwp-blank' }));
	for (i = 1; i <= len; i++) {
		key = m.month + '-' + pad(i);
		state = m.days[i - 1] || 'nodata';
		cells.push(E('div', {
			'class': 'lwp-day lwp-c-' + (DAY[state] ? state : 'nodata') + (key === today ? ' lwp-today' : ''),
			'title': i + ' ' + MON[mi],
			'data-state': state
		}));
	}
	var sum = !m.data ? 'No data' : m.nights > 0 ? plural(m.nights, 'night') : m.stays > 0 ? '0 nights' : 'No stays';
	return E('div', { 'class': 'lwp-month' }, [
		E('div', { 'class': 'lwp-head' }, [
			E('span', { 'class': 'lwp-mname' }, [MONTHS[mi] + ' ' + y]),
			E('span', { 'class': 'lwp-msum' }, [sum])
		]),
		E('div', { 'class': 'lwp-wd' }, ['M', 'T', 'W', 'T', 'F', 'S', 'S'].map(function(c) { return E('span', {}, c); })),
		E('div', { 'class': 'lwp-days' }, cells)
	]);
}

function monthsSection(d) {
	return E('section', { 'class': 'lwp-sec', 'data-lw': 'months' }, [
		E('div', { 'class': 'lwp-head' }, [
			E('h3', {}, 'Last 12 months'),
			E('div', { 'class': 'lwp-legend' }, [
				legendItem('stay', 'someone there'),
				legendItem('visit', 'short visit'),
				legendItem('empty', 'empty'),
				legendItem('nodata', 'no data')
			])
		]),
		E('div', { 'class': 'lwp-months' }, d.months.map(function(m) { return monthNode(m, d.today); }))
	]);
}

/* the hour grid of the last 30 days (R87d) */
function levelCell(date, h, c) {
	var known = LEVEL.hasOwnProperty(c) || (num(c) >= 1 && num(c) <= 4);
	var text = LEVEL.hasOwnProperty(c) ? LEVEL[c] : known ? 'active' : LEVEL.n;
	return E('div', {
		'class': 'lwp-cell lwp-c-l' + (known ? c : 'n'),
		'title': dm(date) + ' ' + pad(h) + ':00' + (text ? ', ' + text : ''),
		'data-level': c
	});
}

function hoursSection(d) {
	var h = d.hours, labels = [], cols, text, i;
	for (i = 0; i < 24; i++)
		labels.push(E('span', {}, [i % 3 === 0 ? pad(i) : '']));
	cols = h.days.map(function(day) {
		var cells = [E('span', { 'class': 'lwp-dlab' }, [String(num(day.date.slice(8)))])];
		for (i = 0; i < 24; i++)
			cells.push(levelCell(day.date, i, day.levels.charAt(i)));
		return E('div', { 'class': 'lwp-col' }, cells);
	});
	var parts = [
		E('div', { 'class': 'lwp-head' }, [
			E('h3', {}, [h.days.length ? dm(h.first) + ' – ' + dm(h.last) + ', hour by hour' : 'Hour by hour']),
			E('div', { 'class': 'lwp-legend' }, [
				legendItem('le', 'empty', 'lwp-hr'),
				E('span', {}, [E('span', {}, 'someone here: quiet')].concat(
					['lq', 'l1', 'l2', 'l3', 'l4'].map(function(c) { return swatch(c, 'lwp-hr'); }),
					[E('span', {}, 'busy (stronger colour = longer activity, the TV counts too)')])),
				legendItem('ln', 'no data', 'lwp-hr')
			])
		]),
		E('div', { 'class': 'lwp-scroll', 'data-lw': 'hours' }, E('div', { 'class': 'lwp-grid' }, [E('div', { 'class': 'lwp-hlab' }, labels)].concat(cols)))
	];
	text = d.gaps.map(gapText);
	if (text.length)
		parts.push(E('p', { 'class': 'lwp-note', 'data-lw': 'nodata' }, ['No data: ' + text.join(', ') + '.']));
	return E('section', { 'class': 'lwp-sec' }, parts);
}

/* the Telegram alerts (R87e) */
function alertsSection(ctx, d) {
	var al = d.alerts || {};
	function opt(key, text) {
		/* a save that is on its way shows the value that was asked for, and its control stays off until
		   the router has answered (D326) */
		var pend = ctx.pending['alert:' + key], on = pend ? pend.want : !!al[key];
		return E('label', { 'class': 'lwp-opt' }, [
			E('input', { 'type': 'checkbox', 'data-lw': 'alert-' + key, 'checked': on ? '' : null, 'disabled': pend ? '' : null, 'change': function(ev) { onAlert(ctx, key, ev.target); } }),
			text
		]);
	}
	return E('section', { 'class': 'lwp-sec', 'data-lw': 'alerts' }, [
		E('h3', {}, 'Telegram messages'),
		opt('arrived', 'Someone arrived'),
		opt('empty', 'Flat empty again'),
		E('p', { 'class': 'lwp-note' }, al.telegram ? 'Off by default. Saved as soon as you tick a box; the bot has the same switches in ⚙️ Settings.' : 'Telegram is not set up in this image.')
	]);
}

/* the devices (R87f) */
function ownerOf(dev) {
	return dev.owner || '';
}

/* R117: the field holds the owner's name; its placeholder is the name without it (the DHCP name or the end of the
   MAC address, `base`), so a cleared field shows what the device is called without the owner, never an older owner's
   name. A save that is on its way shows the text that was asked for, a text being typed survives a repaint (drafts). */
function nameField(ctx, dev) {
	var pend = ctx.pending['name:' + dev.mac];
	var shown = pend ? pend.want : (ctx.drafts.hasOwnProperty(dev.mac) ? ctx.drafts[dev.mac] : ownerOf(dev));
	return E('input', {
		'type': 'text',
		'class': 'cbi-input-text',
		'data-lw': 'name',
		'value': shown,
		'placeholder': dev.base || dev.name,
		'maxlength': NAME_MAX_INPUT,
		'autocomplete': 'off',
		'aria-label': 'Device name for ' + dev.mac,
		'disabled': pend ? '' : null,
		'input': function(ev) { ctx.drafts[dev.mac] = ev.target.value; },
		'keydown': function(ev) {
			if (ev.key === 'Enter') {
				ev.preventDefault();
				onName(ctx, dev, ev.target);
			}
		},
		'blur': function(ev) {
			if (!ctx.painting)
				onName(ctx, dev, ev.target);
		}
	});
}

function deviceRow(ctx, dev) {
	var pend = ctx.pending['dev:' + dev.mac], shown = pend ? pend.want : dev.setting, opts = [
		['auto', 'Auto (' + dev.class + ')'],
		['home', 'Home'],
		['guest', 'Guest']
	].map(function(o) {
		return E('option', { 'value': o[0], 'selected': shown === o[0] ? '' : null }, [o[1]]);
	});
	return E('div', { 'class': 'lwp-dev', 'data-mac': dev.mac }, [
		E('div', {}, [
			E('div', { 'class': 'lwp-namew' }, [nameField(ctx, dev)]),
			E('div', { 'class': 'lwp-mac' }, [dev.mac + ' · ' + (dev.link === 'cable' ? 'cable' : 'Wi-Fi')])
		]),
		E('div', {}, [seenText(dev)]),
		E('div', { 'class': 'lwp-selw' }, [E('select', { 'data-lw': 'class', 'aria-label': 'Class of ' + dev.name, 'disabled': pend ? '' : null, 'change': function(ev) { onClass(ctx, dev, ev.target); } }, opts)])
	]);
}

function devicesSection(ctx, d) {
	var rows = d.devices.map(function(dev) { return deviceRow(ctx, dev); });
	if (!rows.length)
		rows = [E('p', {}, 'No devices seen in the last 30 days.')];
	return E('section', { 'class': 'lwp-sec', 'data-lw': 'devices' }, [
		E('h3', {}, 'Devices, last 30 days'),
		E('div', {}, [E('div', { 'class': 'lwp-dev lwp-dh' }, [E('span', {}, 'Device name'), E('span', {}, 'Seen'), E('span', {}, 'Class')])].concat(rows)),
		E('p', { 'class': 'lwp-note', 'data-lw': 'names-note' }, ['Names save automatically, up to 24 characters. Clear the field to use the device\'s original name.' + (d.alerts && d.alerts.telegram ? ' Telegram uses the same names.' : '')]),
		E('p', { 'class': 'lwp-note' }, 'Data use per device: Services › Bandwidth Monitor.')
	]);
}

/* Download CSV (R87g): the two files of the bot, one button each so a browser asks once per file */
function csvSection() {
	function button(kind, text) {
		return E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-neutral lwp-btn', 'data-lw': 'csv-' + kind, 'click': function() { download(kind); } }, text);
	}
	return E('section', { 'class': 'lwp-sec', 'data-lw': 'csv' }, [
		E('div', { 'class': 'lwp-btns' }, [button('stays', 'Download CSV: stays'), button('hours', 'Download CSV: every hour')])
	]);
}

function download(kind) {
	return call(['csv', kind], 'blob').then(function(blob) {
		if (!blob || !blob.size)
			throw new Error('empty');
		var url = window.URL.createObjectURL(blob.slice(0, blob.size, 'text/csv'));
		var link = E('a', { 'style': 'display: none', 'href': url, 'download': 'presence-' + kind + '.csv' });
		document.body.appendChild(link);
		link.click();
		document.body.removeChild(link);
		window.URL.revokeObjectURL(url);
	}).catch(function() {
		notify('The CSV could not be made. If the page says the data are being prepared, try again in a minute.');
	});
}

/* the switch and the actions; each applies at once (R87i), turning presence off asks first (R84c) */
function onSwitch(ctx, box) {
	if (box.checked) {
		box.disabled = true;
		call(['presence', 'on']).then(function(r) {
			if (!r || !r.ok)
				throw new Error('on');
			return refresh(ctx);
		}).catch(function() {
			notify('Presence could not be turned on.');
			box.disabled = false;
			box.checked = false;
		});
		return;
	}
	askOff(ctx, box);
}

/* turning off asks first (R84c). The box was unticked by the click: anything that closes the dialog but
   "Turn off and delete data" (Cancel, Escape, any other way the dialog goes) ticks it again, because
   presence is still on */
function askOff(ctx, box) {
	var decided = false, observer = null;

	function stop() {
		document.removeEventListener('keydown', onKey, true);
		if (observer)
			observer.disconnect();
	}
	function cancel() {
		if (decided)
			return;
		decided = true;
		stop();
		box.checked = true;
		ui.hideModal();
	}
	function onKey(ev) {
		if (ev.key === 'Escape')
			cancel();
	}

	ui.showModal('Turn presence off?', [
		E('p', {}, 'The recorded presence data and the Home or Guest settings of the devices will be deleted from the router.'),
		E('p', {}, 'Backups of the settings saved elsewhere, such as on your computer, still hold the history.'),
		E('div', { 'class': 'right' }, [
			E('button', { 'class': 'btn cbi-button', 'data-lw': 'off-cancel', 'click': cancel }, 'Cancel'),
			' ',
			E('button', { 'class': 'btn cbi-button cbi-button-negative important', 'data-lw': 'off-confirm', 'click': function() {
				decided = true;
				stop();
				ui.hideModal();
				box.disabled = true;
				call(['presence', 'off', 'confirm']).then(function(r) {
					if (!r || !r.ok)
						throw new Error('off');
					return refresh(ctx);
				}).catch(function() {
					notify('Presence could not be turned off.');
					box.disabled = false;
					box.checked = true;
				});
			} }, 'Turn off and delete data')
		])
	], 'lwp-modal');

	document.addEventListener('keydown', onKey, true);
	if (window.MutationObserver) {
		observer = new window.MutationObserver(function() {
			if (!document.body.classList.contains('modal-overlay-active'))
				cancel();
		});
		observer.observe(document.body, { attributes: true, attributeFilter: ['class'] });
	}
}

/* R87i, D326: a change applies at once, so the page says it took. A sign belongs to an alert key or a
   device MAC with a deadline (ctx.saved), not to an element: a repaint (the figures made again after a
   class change, a summary that came late) replaces the elements, and showSaved() puts every sign that is
   still due on the element of the current page, for the time that is left. One timer, for the nearest
   deadline, takes the expired signs away. */
function alertBox(ctx, key) {
	return ctx.body.querySelector('[data-lw="alert-' + key + '"]');
}

function deviceRowOf(ctx, mac) {
	var rows = ctx.body.querySelectorAll('.lwp-dev[data-mac]');
	for (var i = 0; i < rows.length; i++)
		if (rows[i].getAttribute('data-mac') === mac)
			return rows[i];
	return null;
}

function deviceSelect(ctx, mac) {
	var row = deviceRowOf(ctx, mac);
	return row ? row.querySelector('[data-lw=class]') : null;
}

function deviceName(ctx, mac) {
	var row = deviceRowOf(ctx, mac);
	return row ? row.querySelector('[data-lw=name]') : null;
}

function savedHost(ctx, key) {
	var el;
	if (key.indexOf('alert:') === 0)
		el = alertBox(ctx, key.slice(6));
	else if (key.indexOf('name:') === 0)
		el = deviceName(ctx, key.slice(5));
	else
		el = deviceSelect(ctx, key.slice(4));
	return el ? el.parentNode : null;
}

function showSaved(ctx) {
	var now = Date.now(), next = 0, live = [];
	window.clearTimeout(ctx.savedTimer);
	Object.keys(ctx.saved).forEach(function(key) {
		var left = ctx.saved[key] - now;
		if (left <= 0) {
			delete ctx.saved[key];
			return;
		}
		var host = savedHost(ctx, key);
		next = next ? Math.min(next, left) : left;
		if (!host)
			return;
		live.push(host);
		if (!host.querySelector('.lwp-saved'))
			host.appendChild(E('span', { 'class': 'lwp-saved', 'role': 'status' }, '✓ Saved'));
	});
	[].forEach.call(ctx.body.querySelectorAll('.lwp-saved'), function(tag) {
		if (live.indexOf(tag.parentNode) < 0)
			tag.remove();
	});
	if (next)
		ctx.savedTimer = window.setTimeout(function() { showSaved(ctx); }, next);
}

function markSaved(ctx, key) {
	ctx.saved[key] = Date.now() + SAVED_MS;
	showSaved(ctx);
}

/* a save that is on its way (ctx.pending, by the same keys): the control of that key is drawn off by every
   repaint until the router has answered, so a second save cannot overtake the first. A new save takes
   the sign of the one before it away at once (the other keys keep theirs), so a refusal never shows an
   old "Saved". `before` is what the control returns to when the router refuses. */
function beginSave(ctx, key, want, before) {
	ctx.pending[key] = { want: want, before: before };
	delete ctx.saved[key];
	showSaved(ctx);
}

function endSave(ctx, key) {
	delete ctx.pending[key];
}

/* the page's data may have been replaced while the call was out (a summary that came late, or the error
   shape of loadSummary(), which has no alerts and no devices) */
function setAlert(ctx, key, value) {
	if (ctx.data && ctx.data.alerts)
		ctx.data.alerts[key] = value;
}

function setClass(ctx, mac, value) {
	((ctx.data && ctx.data.devices) || []).forEach(function(dev) {
		if (dev.mac === mac)
			dev.setting = value;
	});
}

/* the box that was ticked may be gone from the page by the time the router answers: the answer is applied
   to the box of the current page, and the page's data hold the value that was asked for meanwhile */
function onAlert(ctx, key, box) {
	var id = 'alert:' + key, want = box.checked, was = !want;
	function settle(value) {
		endSave(ctx, id);
		setAlert(ctx, key, value);
		[box, alertBox(ctx, key)].forEach(function(b) {
			if (b) {
				b.checked = value;
				b.disabled = false;
			}
		});
	}
	box.disabled = true;
	beginSave(ctx, id, want, was);
	setAlert(ctx, key, want);
	call(['alert', key, want ? 'on' : 'off']).then(function(r) {
		if (!r || !r.ok)
			throw new Error('alert');
		settle(want);
		markSaved(ctx, id);
	}).catch(function() {
		notify('The setting could not be saved.');
		settle(was);
	});
}

/* a class change counts in every past hour, day and stay (R79c), so the figures are made again: the
   page keeps what it shows and replaces it when the router has them */
function onClass(ctx, dev, sel) {
	var id = 'dev:' + dev.mac, before = dev.setting, want = sel.value;
	sel.disabled = true;
	beginSave(ctx, id, want, before);
	call(['class', dev.mac, want]).then(function(r) {
		if (!r || !r.ok)
			throw new Error('class');
		endSave(ctx, id);
		dev.setting = want;
		setClass(ctx, dev.mac, want);
		sel.disabled = false;
		ctx.updating = true;
		ctx.tries = 0;
		markSaved(ctx, id);
		paint(ctx);
		return refresh(ctx);
	}).catch(function() {
		notify('The setting could not be saved.');
		endSave(ctx, id);
		[sel, deviceSelect(ctx, dev.mac)].forEach(function(x) {
			if (x) {
				x.value = before;
				x.disabled = false;
			}
		});
	});
}

/* R117: a name is saved when the field is left or Enter is pressed, once: the first of the two starts the
   save and the field is off until the router has answered, the second finds it pending (or the saved text
   equal to the field) and does nothing. An emptied field removes the name. The router cleans the text as the
   bot does and answers with what it stored, which the field then shows. A refusal puts the stored name back. */
function setOwner(ctx, mac, value) {
	((ctx.data && ctx.data.devices) || []).forEach(function(dev) {
		if (dev.mac === mac) {
			dev.owner = value;
			dev.name = value || dev.base || dev.name;
		}
	});
}

function storedOwner(ctx, dev) {
	var found = ownerOf(dev);
	((ctx.data && ctx.data.devices) || []).forEach(function(d) {
		if (d.mac === dev.mac)
			found = ownerOf(d);
	});
	return found;
}

function onName(ctx, dev, inp) {
	var id = 'name:' + dev.mac, want = inp.value, before = storedOwner(ctx, dev), hadFocus = document.activeElement === inp;
	if (ctx.pending[id] || want === before) {
		if (!ctx.pending[id])
			delete ctx.drafts[dev.mac];
		return;
	}
	function settle(value) {
		endSave(ctx, id);
		[inp, deviceName(ctx, dev.mac)].forEach(function(f) {
			if (f) {
				f.value = value;
				f.disabled = false;
			}
		});
	}
	delete ctx.drafts[dev.mac];
	/* pending before the field goes off: a blur that disabling may bring finds the save already out */
	beginSave(ctx, id, want, before);
	inp.disabled = true;
	(want === '' ? call(['name', dev.mac]) : call(['name', dev.mac, want])).then(function(r) {
		if (!r || !r.ok || typeof r.name !== 'string')
			throw new Error('name');
		setOwner(ctx, dev.mac, r.name);
		settle(r.name);
		var sel = deviceSelect(ctx, dev.mac);
		if (sel)
			sel.setAttribute('aria-label', 'Class of ' + (r.name || dev.base || dev.name));
		markSaved(ctx, id);
		/* only focus the disabling lost: taking it from another name field would blur, and so save, that one */
		if (hadFocus && deviceName(ctx, dev.mac) && [null, document.body, inp].indexOf(document.activeElement) >= 0)
			deviceName(ctx, dev.mac).focus();
	}).catch(function() {
		notify('The name could not be saved.');
		settle(before);
	});
}

function refresh(ctx) {
	window.clearTimeout(ctx.timer);
	return loadSummary().then(function(d) {
		if (!document.body.contains(ctx.root))
			return;
		if (d.presence === 'on' && d.ready === false) {
			ctx.tries++;
			ctx.preparing = true;
			if (!ctx.data || ctx.data.presence !== 'on' || !ctx.data.months)
				ctx.data = d;
			if (ctx.tries <= RETRY_MAX)
				ctx.timer = window.setTimeout(function() { refresh(ctx); }, RETRY_MS);
			paint(ctx);
			return;
		}
		if (d.presence === 'on' && d.stale === true) {
			/* the previous figures while the router makes the new ones (R83j): show them and ask again */
			ctx.tries++;
			ctx.preparing = false;
			ctx.updating = true;
			ctx.data = d;
			if (ctx.tries <= RETRY_MAX)
				ctx.timer = window.setTimeout(function() { refresh(ctx); }, RETRY_MS);
			paint(ctx);
			return;
		}
		ctx.data = d;
		ctx.tries = 0;
		ctx.preparing = false;
		ctx.updating = false;
		paint(ctx);
	});
}

function paint(ctx) {
	var d = ctx.data, parts = [];
	if (d.error)
		parts.push(E('p', { 'class': 'lwp-error', 'data-lw': 'error' }, 'Presence data cannot be read.'));
	if (d.presence !== 'unknown')
		parts.push(E('label', { 'class': 'lwp-switch' }, [
			E('input', { 'type': 'checkbox', 'data-lw': 'switch', 'checked': d.presence === 'on' ? '' : null, 'change': function(ev) { onSwitch(ctx, ev.target); } }),
			d.presence === 'on' ? 'Presence is on' : 'Presence is off'
		]));
	else
		parts.push(E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-action important lwp-btn', 'click': function() { refresh(ctx); } }, 'Try again'));
	if (d.presence === 'on' && !d.error) {
		if (!d.months) {
			parts.push(E('p', { 'class': 'lwp-note', 'data-lw': 'preparing' }, ctx.tries > RETRY_MAX
				? 'The presence data are still being prepared. Reload this page in a minute.'
				: 'The presence data are being prepared. This page checks again in a few seconds.'));
		} else {
			if (ctx.updating)
				parts.push(E('p', { 'class': 'lwp-note', 'data-lw': 'updating' }, ctx.tries > RETRY_MAX
					? 'The figures are still being updated. Reload this page in a minute.'
					: 'Updating the figures…'));
			parts.push(E('p', { 'class': 'lwp-lede' }, 'When someone was in the flat, from the devices on the network (Wi-Fi and cable): guest devices, the TV and the rest of the flat.'));
			parts.push(E('div', { 'class': 'lwp-cards' }, [nowCard(d.now)].concat(nightCards(d))));
			parts.push(staysSection(d), monthsSection(d), hoursSection(d), alertsSection(ctx, d), devicesSection(ctx, d), csvSection());
		}
	}
	/* a name field that is being typed in keeps its text and its cursor across the repaint, and the blur that
	   its removal may bring is not a save (R117) */
	var active = document.activeElement, keep = null;
	if (active && active.getAttribute && active.getAttribute('data-lw') === 'name' && ctx.body.contains(active))
		keep = { mac: active.closest('.lwp-dev').getAttribute('data-mac'), start: active.selectionStart, end: active.selectionEnd };
	ctx.painting = true;
	dom.content(ctx.body, parts);
	ctx.painting = false;
	if (keep) {
		var again = deviceName(ctx, keep.mac);
		if (again && !again.disabled) {
			again.focus();
			try { again.setSelectionRange(keep.start, keep.end); } catch (e) { /* not a text field any more */ }
		}
	}
	showSaved(ctx);
}

return view.extend({
	load: function() {
		return loadSummary();
	},

	render: function(data) {
		var ctx = { data: data, tries: 0, timer: null, preparing: false, updating: false, saved: {}, savedTimer: null, pending: {}, drafts: {}, painting: false };
		ctx.body = E('div', { 'data-lw': 'body' });
		ctx.root = E('div', { 'class': 'lwp' }, [E('style', {}, CSS), E('h2', {}, 'Presence'), ctx.body]);
		if (data.presence === 'on' && data.ready === false) {
			ctx.tries = 1;
			ctx.preparing = true;
			ctx.timer = window.setTimeout(function() { refresh(ctx); }, RETRY_MS);
		} else if (data.presence === 'on' && data.stale === true) {
			ctx.tries = 1;
			ctx.updating = true;
			ctx.timer = window.setTimeout(function() { refresh(ctx); }, RETRY_MS);
		}
		paint(ctx);
		return ctx.root;
	},

	handleSave: null,
	handleSaveApply: null,
	handleReset: null
});

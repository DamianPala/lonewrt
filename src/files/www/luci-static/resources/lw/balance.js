'use strict';
'require baseclass';
'require fs';
'require rpc';
'require lw.internet as lwi';

/* The Balance section of Status > Internet (SPEC R113 to R113d, R27, R109c to R109e, R89a, D394, D398, D401).
   Everything it reads or does goes through /usr/libexec/lw-balance-action, called with fs.exec_direct: `state`
   (read), `query` and `poll` (write). English only (R91d). Every value from the router is shown as literal
   text (R89a): children are arrays, never a lone string.

   The section keeps its own node; the page puts it between History and Speed test and never rebuilds it. A
   window of 10 min after a query (the click's, the bot's or the weekly one) is `active` in the router's
   answer: while it is, a session with write access reads the SMS store with `poll` about every 15 s (the
   program answers `poll_interval` before that), and every answer of `query` and `poll` carries the whole
   state, so it is used as the state. `busy` and `modem_busy` of `poll` mean keep waiting, never a failure. A
   session without write access sees the state and no button, and cannot poll: it reads `state` with the page. */

var ACTION = '/usr/libexec/lw-balance-action';
var GROUP = 'lw-balance';
var FAST_S = 5;
var POLL_EVERY_S = 15;

var TXT = {
	unavailable: 'Balance unavailable right now.',
	never: 'Not checked yet',
	check: 'Check balance',
	waiting: 'Waiting for your operator\'s SMS…',
	sendFailed: 'The SMS could not be sent. Try again in a minute.',
	noReply: 'No reply yet. Look in Modem › SMS Messages.',
	cost: 'Sends an SMS to your mobile operator. No internet needed. If no reply comes, look in ',
	smsLink: 'Modem › SMS Messages',
	onlyOpen: 'Only while this page is open: this image does not check the balance on its own.',
	readOnly: 'This account can only look at this page. Checking the balance needs write access.'
};

function str(v) { return (typeof v === 'string') ? v : ''; }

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

/* an answer of the program that carries the whole state (`state`, and every `query` and `poll` reply) */
function wholeState(d) {
	return !!d && typeof d === 'object' && typeof d.code === 'string' && typeof d.active === 'boolean' &&
		typeof d.answered === 'boolean' && typeof d.amount === 'string' &&
		(d.preset === 'unknown' || d.preset === 'available' || d.preset === 'unavailable');
}

function call(name) {
	return Promise.resolve().then(function() {
		switch (name) {
		case 'query':
			return fs.exec_direct(ACTION, ['query'], 'json');
		case 'poll':
			return fs.exec_direct(ACTION, ['poll'], 'json');
		default:
			return fs.exec_direct(ACTION, ['state'], 'json');
		}
	}).catch(function() {
		return null;
	});
}

/* the one read of the state; null for anything but a state */
function readState() {
	return call('state').then(function(d) {
		return (wholeState(d) && d.ok === true && d.code === 'ok') ? d : null;
	});
}

function fill(n, parts) {
	while (n.firstChild)
		n.removeChild(n.firstChild);
	parts.forEach(function(p) { n.appendChild(p); });
}

return baseclass.extend({
	read: readState,
	canWrite: canWrite,

	/* create(first, env): the section for the first read. env: poll (LuCI's), alive() while the page is there,
	   nowLocal() the router's "YYYY-MM-DD HH:MM" of now or '', smsHref the link of Modem › SMS Messages */
	create: function(first, env, write) {
		var c = { st: first, write: write === true, busy: false, notice: '', skip: 0, fast: null };
		var node = E('div', { 'class': 'cbi-section lwi-sec', 'data-lw': 'balance' });

		function waiting() {
			return !!c.st && c.st.active === true && c.st.answered !== true;
		}

		function reading() {
			var s = c.st, when;
			if (!s || s.amount === '')
				return TXT.never;
			when = str(s.checked_at) ? lwi.when({ at: 1, local: s.checked_at, approx: false }, env.nowLocal()) : 'unknown';
			return str(s.amount) + (str(s.currency) ? ' ' + s.currency : '') + ' · checked ' + when;
		}

		function paint() {
			var s = c.st, ro = !c.write, parts = [E('h3', {}, ['Balance'])];
			if (!s) {
				parts.push(E('p', { 'class': 'lwi-descr', 'data-lw': 'unavailable' }, [TXT.unavailable]));
			} else if (s.preset === 'unavailable') {
				parts.push(E('p', { 'class': 'lwi-descr', 'data-lw': 'nopreset' },
					['Not available for this operator (' + str(s.mccmnc) + ')']));
			} else {
				parts.push(E('p', { 'class': 'lwi-big', 'data-lw': 'reading' }, [reading()]));
				if (ro) {
					parts.push(E('p', { 'class': 'lwi-hint', 'data-lw': 'readonly' }, [TXT.readOnly]));
					if (waiting())
						parts.push(E('p', { 'class': 'lwi-hint', 'data-lw': 'waiting', 'role': 'status' }, [TXT.waiting]));
				} else {
					parts.push(E('div', { 'class': 'lwi-btns' }, [
						E('button', { 'type': 'button', 'class': 'btn cbi-button cbi-button-action important', 'data-lw': 'check',
							'disabled': (c.busy || waiting()) ? '' : null, 'click': c.click }, [TXT.check]),
						E('span', { 'class': 'lwi-status lwi-muted', 'data-lw': 'waiting', 'role': 'status' },
							[waiting() ? TXT.waiting : ''])
					]));
					if (c.notice === 'failed')
						parts.push(E('p', { 'class': 'lwi-bad', 'data-lw': 'failed' }, [TXT.sendFailed]));
					else if (!waiting() && str(s.channel) !== '' && s.answered !== true)
						parts.push(E('p', { 'class': 'lwi-descr', 'data-lw': 'noreply' }, [TXT.noReply]));
					parts.push(E('p', { 'class': 'lwi-hint', 'data-lw': 'cost' }, [TXT.cost,
						E('a', { 'href': env.smsHref }, [TXT.smsLink]), '.']));
					if (s.weekly !== true)
						parts.push(E('p', { 'class': 'lwi-hint', 'data-lw': 'onlyopen' }, [TXT.onlyOpen]));
				}
			}
			fill(node, parts);
		}

		/* the fast loop runs only while a window is open and this session may poll */
		function loop() {
			var want = waiting() && c.write;
			if (want && !c.fast) {
				c.fast = function() { return c.tick(); };
				env.poll.add(c.fast, FAST_S);
			} else if (!want && c.fast) {
				env.poll.remove(c.fast);
				c.fast = null;
			}
		}

		c.apply = function(d) {
			if (wholeState(d)) {
				c.st = d;
				if (waiting())
					c.notice = '';
			}
			loop();
			paint();
		};

		/* the page's own read: a state that cannot be read keeps the last good one */
		c.refresh = function() {
			return readState().then(function(d) {
				if (!env.alive())
					return;
				if (d)
					c.apply(d);
				else if (!c.st)
					paint();
			});
		};

		/* R113b: one read of the store; its answer is the state, `busy` and `modem_busy` only mean wait */
		c.tick = function() {
			if (!env.alive()) {
				if (c.fast) { env.poll.remove(c.fast); c.fast = null; }
				return Promise.resolve();
			}
			if (!waiting() || !c.write || c.busy)
				return Promise.resolve();
			if (c.skip > 0) {
				c.skip--;
				return Promise.resolve();
			}
			return call('poll').then(function(r) {
				var code = r && typeof r.code === 'string' ? r.code : '';
				if (code === 'ok')
					c.skip = Math.ceil(POLL_EVERY_S / FAST_S) - 1;
				else if (code === 'poll_interval')
					c.skip = Math.max(0, Math.ceil((+r.retry_after || POLL_EVERY_S) / FAST_S) - 1);
				else
					c.skip = 0;
				if (!env.alive())
					return;
				if (wholeState(r))
					c.apply(r);
				else
					return c.refresh();
			});
		};

		/* R113a: the click sends the query, or joins the one that went out in the last 2 min */
		c.click = function() {
			if (c.busy || waiting() || !c.write)
				return Promise.resolve();
			c.busy = true;
			c.notice = '';
			paint();
			return call('query').then(function(r) {
				var code = r && typeof r.code === 'string' ? r.code : '';
				c.busy = false;
				c.skip = 0;
				if (!env.alive())
					return;
				if ((code === 'ok' || code === 'rate_limited' || code === 'no_preset') && wholeState(r)) {
					c.st = r;
				} else {
					c.notice = 'failed';
					paint();
					return;
				}
				loop();
				paint();
			});
		};

		c.node = node;
		c.paint = paint;
		loop();
		paint();
		return c;
	}
});

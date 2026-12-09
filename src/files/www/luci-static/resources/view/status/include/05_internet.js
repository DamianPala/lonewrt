'use strict';
'require baseclass';
'require lw.internet as lwi';

/* The Overview widget Internet (SPEC R110, R110a, R109 to R109e, D391): one row of the table of R110 from one
   read of /usr/libexec/lw-internet-action, above System (Overview loads the files of this folder in the order
   of their names). It is drawn as the stock includes are, a LuCI `table` with one row, so it gets the cell
   inset and the 18 px before the next section from LuCI's own rules. load() never rejects and render() never
   returns null, so a failed read shows row 1 and the next good one the right row, and the widget never
   disappears (R110a). English only (R91d). */

/* R110c, D429: stock Overview draws the `Hide` and `Show` label of each section as a `span.label[data-clickable]` and the
   theme gives a hand only to the clickable indicators of the header, so the pointer there is the text cursor. This one
   rule gives the labels the hand and changes nothing else of them. It goes into the page's head from `oneshot`, which
   Overview calls after the first render also when the person has hidden this widget, so the rule does not depend on
   this widget's own content being shown. */
var CURSOR_RULE = '.cbi-title span.label[data-clickable] { cursor: pointer }';

function addCursorRule() {
	if (!document.querySelector('style[data-lw="overview-cursor"]'))
		document.head.appendChild(E('style', { 'data-lw': 'overview-cursor' }, [CURSOR_RULE]));
}

return baseclass.extend({
	title: 'Internet',

	oneshot: addCursorRule,

	load: function() {
		return lwi.read();
	},

	render: function(d) {
		var data = (d && typeof d === 'object') ? d : { ok: false, row: 1, failed: true };
		var hrefs = { wwan: L.url('admin/network/network') };
		return E('div', { 'class': 'lwi', 'data-lw': 'widget' }, [
			E('style', {}, [lwi.css]),
			E('table', { 'class': 'table' }, [
				E('tr', { 'class': 'tr' }, [
					E('td', { 'class': 'td left' }, [
						E('div', { 'data-lw': 'state' }, lwi.verdict(data, hrefs)),
						E('p', { 'class': 'lwi-descr' }, [
							E('a', { 'href': L.url('admin/status/internet'), 'data-lw': 'details' }, ['View connection details'])
						])
					])
				])
			])
		]);
	}
});

#!/usr/bin/env bash
# Screenshots of the Backup Wi-Fi page and what shows with it (not a test: it asserts nothing and is not in run.sh, which
# runs only [0-9][0-9]-*.sh). With the real cascade.css of the rootfs, light and dark, at 1400 px and 360 px: the page
# with the scan (dBm and icon), while it tries, in manual use (4G works, 4G down, leaving, left, a failed leave), the questions of
# Use backup Wi-Fi now and of Test, the Test buttons (4G works, 4G down, running, passed), the dialog of Remove (also of the network
# in manual use), the dialog of Edit (R118f: empty, with a typed password shown, refused as in use), the rows with their five buttons,
# Status > Internet (a network in use, manual use, the question, the speed test over backup Wi-Fi), Overview, and the live
# link state of 0.12.3 (R110d, R110e, R128c, R128d): the widget and Status > Internet with `4G connection lost, reconnecting`
# and with `Backup Wi-Fi connection lost`, the page with `Connection lost`, Test and Back to 4G off, `4G down since <time>`.
# Usage: shots-backup.sh OUTDIR
LWT_NAME=bk-shots
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"
# shellcheck source=tests/luci-browser/theme.bash
source "$(dirname "$0")/theme.bash"
OUT=${1:?usage: shots-backup.sh OUTDIR}
mkdir -p "$OUT"

open_page
theme_load
# the stock signal icons of the rootfs, so that the badge shows as it does on a router
js "L.env.resource = 'file://$(dirname "$LUCIJS")'; true" >/dev/null
js "window.lwOverview = function() {
  var m = document.getElementById('mount'), w = m.firstChild;
  function stock() { var t = E('table', { 'class': 'table' }); [['Hostname', 'my-router'], ['Model', 'ZTE MF289F'], ['Firmware Version', 'lonewrt 0.11.0']].forEach(function(r) { t.appendChild(E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left', 'width': '33%' }, [r[0]]), E('td', { 'class': 'td left' }, [r[1]])])); }); return t; }
  function sec(name, content) { return E('div', { 'class': 'cbi-section' }, [E('div', { 'class': 'cbi-title' }, [E('h3', {}, [name])]), E('div', {}, [content])]); }
  m.textContent = '';
  m.appendChild(sec('Internet', w));
  m.appendChild(sec('System', stock()));
  return true;
};" >/dev/null

LIST="{ list: [lwbN('Office-2G', 'psk', 'Wrong password'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk', 'Worked last time')], scanReply: { ok: true, networks: [lwbS('Cafe-Guest', -55, 'open'), lwbS('Garage-AP', -72, 'psk-sae'), lwbS('Campus-Secure', -66, 'enterprise'), lwbS('Far-Away', -88, 'psk')] } }"
MLIST="{ list: [lwbN('Office-2G', 'psk', 'Wrong password'), lwbN('Hotspot-Phone', 'psk', 'In use')], manual: true }"
BK="backup: { active: true, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') }"
MAN() { echo "lwiBase(7, { lte_online: $1, backup: { active: true, manual: true, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })"; }
LOST="lost: { active: true, newer: true, since: lwiSince('2027-01-15 07:58') }"
BKLOST="backup: { active: true, manual: false, connected: false, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: { at: 0, local: '', approx: false } }"
H_OFFICE=$(printf %s Office-2G | od -An -tx1 | tr -d ' \n')
js "window.lwNow = 1800000000000; Date.now = function() { return window.lwNow; }; true" >/dev/null
shot() { ab screenshot --full "$OUT/$1-$mode-$width.png" >/dev/null; }
click() { js "document.querySelector('$1').click(); true" >/dev/null; }
modal_up() { wait_for "document.body.classList.contains('modal-overlay-active')" || fail "no dialog"; }
type_in() { js "var e = document.querySelector('$1'); e.value = $2; e.dispatchEvent(new Event('input', { bubbles: true })); true" >/dev/null; }
modal_down() { js 'ui.hideModal(); document.body.classList.remove("modal-overlay-active"); true' >/dev/null; }
for width in 1400 360; do
    ab set viewport "$width" 900 >/dev/null
    for mode in light dark; do
        dark=false
        [ "$mode" = dark ] && dark=true
        js "document.documentElement.setAttribute('data-darkmode', '$dark'); document.body.style.background = '$([ $dark = true ] && echo '#1b1b1b' || echo '#fff')'; document.body.style.color = '$([ $dark = true ] && echo '#ddd' || echo '#000')'; true" >/dev/null
        # the page, the scan
        mount_backup 'lwiBase(7)' "window.lwbFake($LIST)"
        shot page-test-buttons
        click '[data-lw=scan]'
        wait_for "document.querySelector('[data-lw=scan-table]') !== null" || fail "no scan table"
        shot page-scan
        # the question of Use backup Wi-Fi now, 4G working
        js "window.lwbR.nowReply = { ok: false, error: 'lte' }; true" >/dev/null
        click '[data-lw=usenow]'
        modal_up
        shot page-ask-modal
        modal_down
        # while it tries
        mount_backup 'lwiBase(7)' "window.lwbFake($LIST)"
        js "window.lwbR.nowReply = { ok: true, result: 'started' }; true" >/dev/null
        click '[data-lw=usenow]'
        wait_for "document.querySelector('[data-lw=usenow-status]').textContent.indexOf('Trying') === 0" || fail "no trying text"
        js 'window.scrollTo(0, 0); true' >/dev/null
        shot page-trying
        # Test: 4G down, the question, running, passed
        mount_backup "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })" "window.lwbFake($LIST)"
        shot page-test-4gdown
        mount_backup 'lwiBase(7)' "window.lwbFake($LIST)"
        click "[data-k=test-$H_OFFICE]"
        modal_up
        shot page-test-modal
        js "window.lwbR.testJob = { state: 'running', result: '', ssid_hex: '$H_OFFICE', at: 1800000000 }; true" >/dev/null
        click '#modal_overlay [data-lw=mok]'
        wait_for "document.querySelector('[data-lw=teststatus]').textContent.indexOf('Testing') === 0" || fail "no testing text"
        js 'window.scrollTo(0, 0); true' >/dev/null
        shot page-testing
        js "window.lwbR.testJob = { state: 'done', result: 'passed', ssid_hex: '$H_OFFICE', at: 1800000030 }; window.lwbR.list[0].outcome = 'Test passed'; true" >/dev/null
        js 'window.lwiTick()' >/dev/null
        wait_for 'window.lwiTicked === true' || fail "tick"
        shot page-tested
        # Edit (R118f): the dialog empty, with a password shown, and refused because the network is in use
        mount_backup 'lwiBase(7)' "window.lwbFake($LIST)"
        click "[data-k=edit-$H_OFFICE]"
        modal_up
        shot edit-modal
        type_in '#modal_overlay [data-lw=m-pw]' "'Synthetic-Canary!'"
        click '#lwb-mshow'
        shot edit-modal-typed
        js "window.lwbR.editError = 'in-use'; true" >/dev/null
        click '#modal_overlay [data-lw=msave]'
        wait_for "document.querySelector('#modal_overlay [data-lw=merr]') !== null" || fail "no refusal in the Edit dialog"
        shot edit-modal-refused
        modal_down
        # a saved row with Edit disabled (in use) beside rows with Edit
        mount_backup "$(MAN true)" "window.lwbFake({ list: [lwbN('Office-2G', 'psk', 'Wrong password'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk', 'In use')], manual: true })"
        shot page-edit-off-in-use
        # Remove
        mount_backup 'lwiBase(7)' "window.lwbFake($LIST)"
        click '[data-lw=remove]'
        shot remove-modal
        modal_down
        # manual use: 4G works, 4G down, leaving, left, a failed leave
        mount_backup "$(MAN true)" "window.lwbFake($MLIST)"
        shot page-manual
        click "[data-k=remove-$(printf %s Hotspot-Phone | od -An -tx1 | tr -d ' \n')]"
        shot page-remove-manual-modal
        modal_down
        mount_backup "$(MAN false)" "window.lwbFake($MLIST)"
        shot page-manual-4gdown
        mount_backup "$(MAN true)" "window.lwbFake($MLIST)"
        js "window.lwbR.backReply = { ok: true, result: 'started' }; window.lwbR.leaving = true; window.lwbR.back = { state: 'running', result: '', ssid_hex: '', at: 1800000000 }; true" >/dev/null
        click '[data-lw=back4g]'
        wait_for "document.querySelector('[data-lw=usenow-status]').textContent.indexOf('Leaving') === 0" || fail "no leaving text"
        shot page-manual-leaving
        mount_backup "$(MAN true)" "window.lwbFake($MLIST)"
        js "window.lwbR.backReply = { ok: false, error: 'failed' }; true" >/dev/null
        click '[data-lw=back4g]'
        wait_for "document.querySelector('[data-lw=usenow-status]').textContent.indexOf('failed') > 0" || fail "no failure text"
        shot page-leavefail
        mount_backup "$(MAN true)" "window.lwbFake($MLIST)"
        js "window.lwbR.list[1].outcome = 'Worked last time'; window.lwbR.manual = false; window.lwiReply = lwiBase(7); true" >/dev/null
        click '[data-lw=back4g]'
        wait_for "document.querySelector('[data-lw=usenow-status]').textContent === 'Back on 4G.'" || fail "no back-on text"
        shot page-back-on-4g
        mount_backup "$(MAN true)" "window.lwiReadOnly = true; window.lwbFake($MLIST)"
        shot page-ro-manual
        js 'window.lwiReadOnly = false; true' >/dev/null
        # Status > Internet
        mount_page "lwiBase(6, { since: lwiSince('2027-01-15 06:50'), $BK })" "window.lwbFake({ list: [lwbN('Office-2G', 'psk', 'Wrong password'), lwbN('Hotspot-Phone', 'psk', 'In use')] })"
        shot internet-backup
        mount_page "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })" "window.lwbFake($LIST)"
        shot internet-button
        mount_page "$(MAN true)" "window.lwbFake($MLIST)"
        shot internet-manual
        mount_page "$(MAN false)" "window.lwbFake($MLIST)"
        shot internet-manual-4gdown
        mount_page 'lwiBase(7)' "window.lwbFake($LIST); window.lwbR.nowReply = { ok: false, error: 'lte' }"
        click '[data-lw=usenow]'
        modal_up
        shot internet-ask-modal
        modal_down
        mount_page 'lwiBase(7)' "window.lwiRep['lw-speedtest-action state'] = lwsBase({ backup_hex: lwbHex('Hotspot-Phone') })"
        shot internet-speed-note
        mount_page "$(MAN true)" "window.lwiRep['lw-speedtest-action state'] = lwsBase({ backup_hex: lwbHex('Hotspot-Phone'), result: lwsOk({ through_hex: lwbHex('Hotspot-Phone'), used_mb: null }) })"
        shot internet-speed-result
        # Overview
        mount_widget "lwiBase(6, { since: lwiSince('2027-01-15 06:50'), $BK })"
        js 'window.lwOverview()' >/dev/null
        shot overview-backup
        mount_widget "$(MAN true)"
        js 'window.lwOverview()' >/dev/null
        shot overview-manual
        # the live link state (R110d, R110e, R128c, R128d)
        mount_widget "lwiBase(7, { lte_online: false, $LOST })"
        js 'window.lwOverview()' >/dev/null
        shot overview-lost
        mount_widget "lwiBase(7, { $BKLOST })"
        js 'window.lwOverview()' >/dev/null
        shot overview-backup-lost
        mount_page "lwiBase(7, { lte_online: false, $LOST })" 'window.lwbFake({})'
        shot internet-lost
        mount_page "lwiBase(7, { $BKLOST })" "window.lwbFake({ list: [lwbN('Office-2G', 'psk', 'Wrong password'), lwbN('Hotspot-Phone', 'psk', 'In use')] })"
        shot internet-backup-lost
        mount_page "lwiBase(7, { lte_online: false, $LOST, backup: { active: true, manual: true, connected: true, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })" "window.lwbFake($MLIST)"
        shot internet-manual-lost
        mount_backup "lwiBase(7, { $BKLOST })" "window.lwbFake({ list: [lwbN('Office-2G', 'psk', 'Wrong password'), lwbN('Hotspot-Phone', 'psk', 'In use')] })"
        shot page-connection-lost
        mount_backup "lwiBase(7, { lte_online: false, $LOST, backup: { active: true, manual: true, connected: true, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') } })" "window.lwbFake($MLIST)"
        shot page-manual-lost
        mount_backup "lwiBase(7, { lte_online: false, $LOST })" "window.lwbFake($LIST)"
        shot page-test-lost
    done
done
echo "shots in $OUT"

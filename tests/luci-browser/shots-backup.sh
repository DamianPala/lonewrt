#!/usr/bin/env bash
# Screenshots of the Backup Wi-Fi page and what shows with it (not a test: it asserts nothing and is not in run.sh, which
# runs only [0-9][0-9]-*.sh). With the real cascade.css of the rootfs, light and dark, at 1400 px and 360 px: the page,
# the page while it tries, the dialog of Remove, Status > Internet with a backup network in use, Overview with the row.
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
js "window.lwOverview = function() {
  var m = document.getElementById('mount'), w = m.firstChild;
  function stock() { var t = E('table', { 'class': 'table' }); [['Hostname', 'my-router'], ['Model', 'ZTE MF289F'], ['Firmware Version', 'lonewrt 0.11.0']].forEach(function(r) { t.appendChild(E('tr', { 'class': 'tr' }, [E('td', { 'class': 'td left', 'width': '33%' }, [r[0]]), E('td', { 'class': 'td left' }, [r[1]])])); }); return t; }
  function sec(name, content) { return E('div', { 'class': 'cbi-section' }, [E('div', { 'class': 'cbi-title' }, [E('h3', {}, [name])]), E('div', {}, [content])]); }
  m.textContent = '';
  m.appendChild(sec('Internet', w));
  m.appendChild(sec('System', stock()));
  return true;
};" >/dev/null

LIST="{ list: [lwbN('Office-2G', 'psk', 'Wrong password'), lwbN('Cafe-Guest', 'open', 'Not in range'), lwbN('Hotspot-Phone', 'psk', 'Worked last time')], scanReply: { ok: true, networks: [lwbS('Cafe-Guest', 'Good', 'open'), lwbS('Garage-AP', 'Fair', 'psk-sae'), lwbS('Campus-Secure', 'Fair', 'enterprise'), lwbS('Corner-Shop', 'Weak', 'psk')] } }"
BK="backup: { active: true, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: lwiSince('2027-01-15 06:50') }"
shot() { ab screenshot --full "$OUT/$1-$mode-$width.png" >/dev/null; }
for width in 1400 360; do
    ab set viewport "$width" 900 >/dev/null
    for mode in light dark; do
        dark=false
        [ "$mode" = dark ] && dark=true
        js "document.documentElement.setAttribute('data-darkmode', '$dark'); document.body.style.background = '$([ $dark = true ] && echo '#1b1b1b' || echo '#fff')'; document.body.style.color = '$([ $dark = true ] && echo '#ddd' || echo '#000')'; true" >/dev/null
        mount_backup 'lwiBase(7)' "window.lwbFake($LIST)"
        js "document.querySelector('[data-lw=scan]').click(); true" >/dev/null
        wait_for "document.querySelector('[data-lw=scan-table]') !== null" || fail "no scan table"
        shot page
        js "document.querySelector('[data-lw=usenow]').click(); true" >/dev/null
        wait_for "document.querySelector('[data-lw=usenow-status]').textContent.indexOf('Trying') === 0" || fail "no trying text"
        js 'window.scrollTo(0, 0); true' >/dev/null
        shot page-trying
        mount_backup 'lwiBase(7)' "window.lwbFake($LIST)"
        js "document.querySelector('[data-lw=remove]').click(); true" >/dev/null
        shot remove-modal
        js 'ui.hideModal(); document.body.classList.remove("modal-overlay-active"); true' >/dev/null
        mount_page "lwiBase(6, { since: lwiSince('2027-01-15 06:50'), $BK })" "window.lwbFake({ list: [lwbN('Office-2G', 'psk', 'Wrong password'), lwbN('Hotspot-Phone', 'psk', 'In use')] })"
        shot internet-backup
        mount_page "lwiBase(6, { since: lwiSince('2027-01-15 07:43') })" "window.lwbFake($LIST)"
        shot internet-button
        mount_widget "lwiBase(6, { since: lwiSince('2027-01-15 06:50'), $BK })"
        js 'window.lwOverview()' >/dev/null
        shot overview-backup
    done
done
echo "shots in $OUT"

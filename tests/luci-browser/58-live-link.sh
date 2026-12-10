#!/usr/bin/env bash
# The live link state (SPEC R110d, R110e, R128c, R128d, R111f) in a headless browser, with the real luci.js and cbi.js and a
# stand-in for the answers of lw-internet-action: the row of R110d and the row of R128c on the Overview widget and on
# Status > Internet, with the class of their colour and their words; the order of R110 (row 1, R128c, R128, R110d, rows 2 to 7);
# `~` of the watcher's time; a hostile network name as text; R110e (`Test` and `Back to 4G` off with the spec's words, `4G down
# since <the watcher's time>` in manual use) on both pages; `Connection lost` in place of `In use` on Network > Backup Wi-Fi and
# back to `In use`; nothing wider than the screen at 360 px with LuCI's own stylesheet. LW_LUCI_INT_DIR points at another copy
# of the files, to see the test fail on it.
LWT_NAME=live-link
# shellcheck source=tests/luci-browser/internet.bash
source "$(dirname "$0")/internet.bash"
# shellcheck source=tests/luci-browser/theme.bash
source "$(dirname "$0")/theme.bash"

open_page
theme_load
V='[data-lw=verdict]'
D='[data-lw=descr]'
cls() { js "document.querySelector('$V').className"; }
rowof() { js "document.querySelector('$V').getAttribute('data-row')"; }
click() { js "document.querySelector('$1').click(); true" >/dev/null; }

NONE="{ at: 0, local: '', approx: false }"
# a watcher's loss: ACTIVE (the row of R110d), NEWER (R110e), the time (a JS expression)
lost() { echo "lost: { active: $1, newer: $2, since: $3 }"; }
LOST_AT="lwiSince('2027-01-15 07:58')"
# a backup network in use: name, manual, connected
bkn() { echo "backup: { active: true, manual: $2, connected: $3, ssid_hex: lwbHex($1), since: lwiSince('2027-01-15 07:50'), down: $NONE }"; }
LOSTROW="4G connection lost, reconnecting"
LOSTTXT="The router lost the 4G data connection at 07:58 and is reconnecting."

# --- the row of R110d on the widget ---------------------------------------------------------------------------------------------
mount_widget "lwiBase(7, { lte_online: false, $(lost true true "$LOST_AT") })"
expect "R110d: the verdict" "$(q "$V")" "$LOSTROW"
expect "R110d: the sentence, with the time of the watcher" "$(q "$D")" "$LOSTTXT"
expect "R110d: the colour of a warning" "$(cls)" "lwi-verdict lwi-warn"
expect "R110d: it marks its row" "$(rowof)" lost
mount_widget "lwiBase(7, { lte_online: false, $(lost true true "lwiSince('2027-01-15 07:58', true)") })"
expect "R110d: ~ while NTP had not set the clock then (R40b)" "$(q "$D")" "The router lost the 4G data connection at ~07:58 and is reconnecting."
mount_widget "lwiBase(2, { lte_online: false, $(lost true true "$LOST_AT") })"
expect "R110d stands above row 2" "$(q "$V")|$(rowof)" "$LOSTROW|lost"
mount_widget "lwiBase(7, { lte_online: false, $(lost true true "$NONE") })"
expect "R110d with no time known: no guess" "$(q "$D")" "The router lost the 4G data connection and is reconnecting."
mount_widget "lwiBase(1, { ok: false, failed: true, $(lost true true "$LOST_AT") })"
expect "row 1 stands above R110d" "$(q "$V")" "Internet status unavailable"
mount_widget "lwiBase(7, { $(lost false true "$LOST_AT") })"
expect "a mark that does not give the row (the helper says so): row 7" "$(q "$V")" "Internet works"
mount_widget "lwiBase(6, { since: lwiSince('2027-01-15 07:43'), lte_online: false, $(lost false true "$LOST_AT") })"
expect "during a failure row 6 stays" "$(q "$D")" "Since 07:43. The router is trying to reconnect. Nothing to do yet."
for r in 3 4 5; do
    mount_widget "lwiBase($r, { $(lost false true "$LOST_AT") })"
    expect "row $r stays with a mark that gives no row" "$(rowof)" "$r"
done

# --- the row of R128c on the widget ------------------------------------------------------------------------------------------------
BKLOST="Backup Wi-Fi connection lost"
mount_widget "lwiBase(7, { $(bkn "'Hotspot-Phone'" false false) })"
expect "R128c: the verdict" "$(q "$V")" "$BKLOST"
expect "R128c: the sentence names the network" "$(q "$D")" "The connection to Hotspot-Phone was lost. The router checks again within 5 minutes."
expect "R128c: the colour of a warning" "$(cls)" "lwi-verdict lwi-warn"
expect "R128c: it marks its row" "$(rowof)" backup-lost
mount_widget "lwiBase(7, { $(bkn "'Hotspot-Phone'" true false) })"
expect "R128c in manual use too" "$(q "$V")" "$BKLOST"
mount_widget "lwiBase(6, { since: lwiSince('2027-01-15 07:43'), $(bkn "'Hotspot-Phone'" false false) })"
expect "R128c stands above row 6" "$(q "$V")" "$BKLOST"
mount_widget "lwiBase(3, { $(bkn "'Hotspot-Phone'" false false) })"
expect "R128c stands above row 3" "$(q "$V")" "$BKLOST"
mount_widget "lwiBase(7, { lte_online: false, $(lost true true "$LOST_AT") , $(bkn "'Hotspot-Phone'" false false) })"
expect "R128c stands above R110d" "$(q "$V")" "$BKLOST"
mount_widget "lwiBase(7, { lte_online: false, $(lost true true "$LOST_AT") , $(bkn "'Hotspot-Phone'" false true) })"
expect "R128 (the network is connected) stands above R110d" "$(q "$V")|$(q "$D")" "Internet works (backup Wi-Fi)|Through Hotspot-Phone. The router returns to 4G by itself."
mount_widget "lwiBase(7, { $(bkn "'Hotspot-Phone'" false true) })"
expect "connected: the row of R128, in the colour of a warning" "$(q "$V")|$(cls)" "Internet works (backup Wi-Fi)|lwi-verdict lwi-warn"
mount_widget "lwiBase(7, { backup: { active: true, manual: false, ssid_hex: lwbHex('Hotspot-Phone'), since: lwiSince('2027-01-15 07:50'), down: $NONE } })"
expect "an answer without the flag: the row of R128 (an older helper says nothing of the carrier)" "$(q "$V")" "Internet works (backup Wi-Fi)"
mount_widget "lwiBase(1, { ok: false, failed: true, $(bkn "'Hotspot-Phone'" false false) })"
expect "row 1 stands above R128c" "$(q "$V")" "Internet status unavailable"
EVIL='<img src=x onerror=lwiXss=1>'
mount_widget "lwiBase(7, { $(bkn "'$EVIL'" false false) })"
expect "R128c: a hostile name stays text" "$(q "$D")|$(js 'document.querySelectorAll(".lwi img").length')" "The connection to $EVIL was lost. The router checks again within 5 minutes.|0"
sleep 0.3
expect "no script ran" "$(js 'window.lwiXss === undefined && !window.lwiUnhandled')" true

# --- Status > Internet shows the same rows at its next update -------------------------------------------------------------------------
CONN='[data-lw=connection]'
mount_page "lwiBase(7, { lte_online: false, $(lost true true "$LOST_AT") })" "window.lwbFake({})"
expect "Status > Internet: R110d" "$(q "$CONN $V")|$(q "$CONN $D")|$(js "document.querySelector('$CONN $V').className")" "$LOSTROW|$LOSTTXT|lwi-verdict lwi-warn"
js "window.lwiReply = lwiBase(7); true" >/dev/null
tick_page
expect "Status > Internet: the next update takes the row away" "$(q "$CONN $V")" "Internet works"
js "window.lwiReply = lwiBase(7, { lte_online: false, $(lost true true "$LOST_AT") }); true" >/dev/null
tick_page
expect "Status > Internet: and brings it back" "$(q "$CONN $V")" "$LOSTROW"
mount_page "lwiBase(7, { $(bkn "'Hotspot-Phone'" false false) })" "window.lwbFake({ list: [lwbN('Hotspot-Phone', 'psk', 'In use')] })"
expect "Status > Internet: R128c" "$(q "$CONN $V")|$(q "$CONN $D")" "$BKLOST|The connection to Hotspot-Phone was lost. The router checks again within 5 minutes."
expect "Status > Internet: the link to the backup networks stays with R128c" "$(has "$CONN [data-lw=manage]")" true

# --- R110e: Back to 4G and the words of manual use ---------------------------------------------------------------------------------------
MLIST="{ list: [lwbN('Office-2G', 'psk', 'Worked last time'), lwbN('Hotspot-Phone', 'psk', 'In use')], manual: true }"
BACK='[data-lw=back4g]'
NOTE='[data-lw=back4g-note]'
manual() { echo "lwiBase(7, { lte_online: $1, $(lost "$2" "$2" "$LOST_AT"), $(bkn "'Hotspot-Phone'" true "${3:-true}") })"; }
for where in page backup; do
    if [ "$where" = page ]; then
        mounter() { mount_page "$1" "window.lwbFake($MLIST)"; }
        ROOT='[data-lw=connection]'
    else
        mounter() { mount_backup "$1" "window.lwbFake($MLIST)"; }
        ROOT='[data-lw=lead]'
    fi
    mounter "$(manual true false)"
    expect "$where: manual use, 4G works: Back to 4G on, 4G works too" "$(js "document.querySelector('$BACK').disabled")|$(q "$ROOT $D")" "false|Through Hotspot-Phone. Chosen in LuCI. 4G works too."
    mounter "$(manual false true)"
    expect "$where: manual use, the watcher's loss: Back to 4G off with the words of R131g" "$(js "document.querySelector('$BACK').disabled")|$(q "$NOTE")" "true|4G is down now. Back to 4G works once 4G is back."
    expect "$where: 4G works too reads 4G down since the watcher's time" "$(q "$ROOT $D")" "Through Hotspot-Phone. Chosen in LuCI. 4G down since 07:58."
    js "window.lwiReply = $(manual true false); true" >/dev/null
    tick_page
    expect "$where: the loss gone at the next update: Back to 4G on again" "$(js "document.querySelector('$BACK').disabled")|$(q "$ROOT $D")" "false|Through Hotspot-Phone. Chosen in LuCI. 4G works too."
done

# --- R110e on Network > Backup Wi-Fi: Test off with the words of R131j -------------------------------------------------------------------------
TLIST="{ list: [lwbN('Office-2G', 'psk', 'Wrong password'), lwbN('Hotspot-Phone', 'psk')] }"
mount_backup "lwiBase(7, { lte_online: true })" "window.lwbFake($TLIST)"
expect "4G works: the Test buttons are on" "$(js "[].map.call(document.querySelectorAll('[data-lw=test]'), function(b) { return b.disabled; }).join()")|$(has '[data-lw=testnote]')" "false,false|false"
mount_backup "lwiBase(7, { lte_online: false, $(lost false true "$LOST_AT") })" "window.lwbFake($TLIST)"
expect "the watcher's loss: the Test buttons are off, with the words of R131j" "$(js "[].map.call(document.querySelectorAll('[data-lw=test]'), function(b) { return b.disabled; }).join()")|$(q '[data-lw=testnote]')" "true,true|4G is down now. Use backup Wi-Fi now tries and keeps a working network."
expect "the watcher's loss: Use backup Wi-Fi now stays on (a click checks cellular itself)" "$(js "document.querySelector('[data-lw=usenow]').disabled")" false
js "window.lwiReply = lwiBase(7, { lte_online: true }); true" >/dev/null
tick_page
expect "the next update: the Test buttons are on again" "$(js "[].map.call(document.querySelectorAll('[data-lw=test]'), function(b) { return b.disabled; }).join()")" "false,false"

# --- R128d: Connection lost in place of In use ------------------------------------------------------------------------------------------
OUTS="[].map.call(document.querySelectorAll('[data-lw=page] [data-lw=outcome]'), function(o) { return o.textContent; }).join('|')"
OUTC="[].map.call(document.querySelectorAll('[data-lw=page] [data-lw=outcome]'), function(o) { return o.className; }).join('|')"
LIST_IN="{ list: [lwbN('Office-2G', 'psk', 'Wrong password'), lwbN('Hotspot-Phone', 'psk', 'In use')] }"
mount_backup "lwiBase(7, { $(bkn "'Hotspot-Phone'" false true) })" "window.lwbFake($LIST_IN)"
expect "connected: In use" "$(js "$OUTS")" "Wrong password|In use"
js "window.lwiReply = lwiBase(7, { $(bkn "'Hotspot-Phone'" false false) }); true" >/dev/null
tick_page
expect "R128d: the carrier is gone: Connection lost in place of In use, in the colour of a warning" "$(js "$OUTS")|$(js "$OUTC")" "Wrong password|Connection lost|lwi-bad|lwi-warn"
expect "R128d: the network in use keeps Edit off and the verdict says it" "$(js "document.querySelectorAll('[data-lw=edit]')[1].disabled")|$(q '[data-lw=lead] [data-lw=verdict]')" "true|$BKLOST"
js "window.lwiReply = lwiBase(7, { $(bkn "'Hotspot-Phone'" false true) }); true" >/dev/null
tick_page
expect "R128d: the connection back: In use again" "$(js "$OUTS")" "Wrong password|In use"
mount_backup "lwiBase(7, { $(bkn "'Hotspot-Phone'" true false) })" "window.lwbFake({ list: [lwbN('Hotspot-Phone', 'psk', 'In use')], manual: true })"
expect "R128d in manual use too" "$(js "$OUTS")" "Connection lost"
mount_backup "lwiBase(1, { ok: false, failed: true })" "window.lwbFake($LIST_IN)"
expect "an unreadable state: the list's own outcome" "$(js "$OUTS")" "Wrong password|In use"

# --- 360 px: nothing is wider than the screen, with LuCI's own stylesheet -----------------------------------------------------------------------
WIDE='(function() { var w = window.innerWidth; var out = [].filter.call(document.querySelectorAll(".lwi *"), function(e) { return e.getBoundingClientRect().right > w + 1; }); return out.length === 0 && document.documentElement.scrollWidth <= w; })()'
long=Hotspot-of-a-very-long-name-0123
for mode in light dark; do
    dark=false
    [ "$mode" = dark ] && dark=true
    js "document.documentElement.setAttribute('data-darkmode', '$dark')" >/dev/null
    for width in 360 320; do
        ab set viewport "$width" 800 >/dev/null
        mount_widget "lwiBase(7, { lte_online: false, $(lost true true "$LOST_AT") })"
        expect "$mode $width: the widget with R110d fits" "$(js "$WIDE")" true
        mount_widget "lwiBase(7, { $(bkn "'$long'" false false) })"
        expect "$mode $width: the widget with R128c and a long name fits" "$(js "$WIDE")" true
        mount_page "lwiBase(7, { lte_online: false, $(lost true true "$LOST_AT") })" "window.lwbFake({})"
        expect "$mode $width: Status > Internet with R110d fits" "$(js "$WIDE")" true
        mount_backup "lwiBase(7, { $(bkn "'$long'" true false) })" "window.lwbFake({ list: [lwbN('$long', 'psk', 'In use')], manual: true })"
        expect "$mode $width: the page with Connection lost and a long name fits" "$(js "var w = window.innerWidth; [].filter.call(document.querySelectorAll('.lwb *'), function(e) { return e.getBoundingClientRect().right > w + 1; }).length === 0 && document.documentElement.scrollWidth <= w")" true
    done
done
js "document.documentElement.setAttribute('data-darkmode', 'false')" >/dev/null
echo ok

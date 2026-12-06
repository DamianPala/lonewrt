#!/usr/bin/env bash
# The buttons of the tab Log History against LuCI's own stylesheet (SPEC R109b, R116; the owner's review of
# 2026-12-06), with the real cascade.css of the rootfs loaded next to the harness's stand-ins: on a wide screen the
# three downloads are as high as LuCI's own buttons (28 px, 14 px of padding, like Generate archive in System >
# Flash) and not stretched, and at 360 and 320 px they are at least 44 px high. LW_LUCI_LH_VIEW points at another
# copy of the view, to see the test fail on it.
LWT_NAME=lh-look
# shellcheck source=tests/luci-browser/loghistory.bash
source "$(dirname "$0")/loghistory.bash"
# shellcheck source=tests/luci-browser/theme.bash
source "$(dirname "$0")/theme.bash"

open_lh
theme_load
BTNS='.lwh .lwh-btns .btn'

ab set viewport 1400 900 >/dev/null
mountlh 'lhInfo()'
expect "1400 px: there are three downloads" "$(js "document.querySelectorAll('$BTNS').length")" 3
expect_stock_buttons "1400 px: the downloads" "$BTNS"
expect "1400 px: the buttons sit side by side or alone, not stretched" "$(js 'document.querySelector("[data-lw=dl-logs]").getBoundingClientRect().width < 500')" true
for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    mountlh 'lhInfo()'
    expect_touch_buttons "$width px: the downloads are 44 pixels high" "$BTNS"
    expect_stacked_rows "$width px: the key and value rows" '.lwh'
    expect "$width px: and inside the window" "$(js '[].every.call(document.querySelectorAll("[data-lw^=dl-]"), function(b) { var r = b.getBoundingClientRect(); return r.left >= 0 && r.right <= window.innerWidth; })')" true
done

# the three sections in one order, heading, what the file holds, the warning, the button, with the same space above
# each button: the classes of the children of a section, and the distance from the thing above to the button
ab set viewport 1400 900 >/dev/null
ORDER='(function(s) { return [].map.call(document.querySelector("[data-lw=" + s + "]").children, function(e) { return e.tagName === "H3" ? "h3" : e.classList.contains("table") ? "table" : e.classList.contains("lwh-lede") ? "what" : e.classList.contains("lwh-note") ? "warn" : e.classList.contains("lwh-btns") ? "button" : e.classList.contains("lwh-status") ? "status" : e.className; }).join(" "); })'
ABOVE='(function(s) { var b = document.querySelector("[data-lw=" + s + "] .lwh-btns"); return b.getBoundingClientRect().top - b.previousElementSibling.getBoundingClientRect().bottom; })'
for info in 'lhInfo()' 'lhInfo({ logs: { pieces: 0, bytes: 10, damaged: 0, oldest: "" } })'; do
    mountlh "$info"
    expect "$info: System logs, in order" "$(js "$ORDER(\"logs\")")" "$( [ "$info" = 'lhInfo()' ] && echo 'h3 table warn button status' || echo 'h3 what warn button status')"
    expect "$info: Support bundle, in order" "$(js "$ORDER(\"bundle\")")" "h3 what warn button status"
    expect "$info: SMS archive, in order" "$(js "$ORDER(\"sms\")")" "h3 table warn button status"
    a=$(js "$ABOVE(\"logs\")")
    expect "$info: the same space above the buttons of the logs and the bundle" "$(js "$ABOVE(\"bundle\")")" "$a"
    expect "$info: and of the SMS archive" "$(js "$ABOVE(\"sms\")")" "$a"
done
echo ok

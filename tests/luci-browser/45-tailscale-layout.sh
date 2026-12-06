#!/usr/bin/env bash
# The view of Status > Tailscale at phone width and in LuCI's dark mode (SPEC R109b, R87, R87h; D324): at 360 and
# 320 pixels nothing is wider than the screen, the rows of the table stack, long values wrap and the buttons are
# at least 44 pixels high; the colours come from classes, never from a style attribute, so the theme's
# `data-darkmode` swaps them: the verdicts and the warning have their light and dark colours. The state is
# shown with values at the longest Tailscale gives (a 63-character name) and with the warning and a sign-in link,
# which are the widest parts. LW_LUCI_TS_VIEW points at another copy of the view, to see the test fail on it.
LWT_NAME=ts-layout
# shellcheck source=tests/luci-browser/tailscale.bash
source "$(dirname "$0")/tailscale.bash"

open_page
LONG=$(printf 'a%.0s' $(seq 63))
ACCT=$(printf 'long-account-name%.0s' $(seq 5))@example.com

# nothing of the page is wider than the window, and the document does not scroll sideways
WIDE='(function() { var w = window.innerWidth; var out = [].filter.call(document.querySelectorAll(".lwt *"), function(e) { return e.getBoundingClientRect().right > w + 1; }); return out.length === 0 && document.documentElement.scrollWidth <= w; })()'
BTNS='[].every.call(document.querySelectorAll(".lwt .lwt-btns .btn"), function(b) { return b.getBoundingClientRect().height >= 44; })'
STACK='[].every.call(document.querySelectorAll(".lwt .table .tr"), function(r) { return getComputedStyle(r).display === "block" && getComputedStyle(r.children[1]).display === "block" && r.children[1].getBoundingClientRect().top >= r.children[0].getBoundingClientRect().bottom - 1; })'

for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    mount "lwtAdded({ name: '$LONG', account: '$ACCT', now: 1810900800 - 13 * 86400 })"
    expect "$width px: the window is that wide" "$(js 'window.innerWidth')" "$width"
    expect "$width px: an added router with the longest values fits" "$(js "$WIDE")" true
    expect "$width px: the rows stack, label above value" "$(js "$STACK")" true
    expect "$width px: the buttons are 44 pixels high" "$(js "$BTNS")" true
    expect "$width px: the warning is there" "$(has '[data-lw=warn]')" true
    expect "$width px: the long name is on the page whole" "$(js "document.querySelector('[data-lw=lede]').textContent.indexOf('$LONG') > 0")" true
    mount 'lwtAdded({ path: "unknown" })'
    expect "$width px: the reason under the disabled button fits" "$(js "$WIDE")" true
    mount '{ ok: true, code: "not_added" }' "window.lwtReplies.link = { ok: true, code: 'link', url: 'https://login.tailscale.com/a/$(printf 'x%.0s' $(seq 120))' }"
    js 'document.querySelector("[data-lw=link-get]").click()' >/dev/null
    wait_for 'document.querySelector("[data-lw=link-open]") !== null' || fail "$width px: no link"
    expect "$width px: the not-added page with a link fits" "$(js "$WIDE")" true
    expect "$width px: its buttons are 44 pixels high and fit" "$(js "$BTNS")" true
    mount '{ ok: true, code: "unavailable" }'
    expect "$width px: the unavailable page fits" "$(js "$WIDE")" true
    mount 'lwtAdded()' 'window.lwtReplies.signout = { ok: true, code: "signed_out" }'
    js 'document.querySelector("[data-lw=signout-open]").click()' >/dev/null
    expect "$width px: the dialog's buttons are in the window" "$(js '[].every.call(document.querySelectorAll("#modal_overlay .right > button"), function(b) { var r = b.getBoundingClientRect(); return r.left >= 0 && r.right <= window.innerWidth; })')" true
    js 'document.querySelector("[data-lw=signout-cancel]").click()' >/dev/null
done
ab set viewport 1280 900 >/dev/null
mount 'lwtAdded()'
expect "desktop: the rows are a table again" "$(js 'getComputedStyle(document.querySelector(".lwt .table .tr")).display')" "table-row"

# light and dark: the colours of the verdicts and of the warning, none of them inline
colour() { js "getComputedStyle(document.querySelector('$1')).$2"; }
for mode in light dark; do
    dark=false
    [ "$mode" = dark ] && dark=true
    js "document.documentElement.setAttribute('data-darkmode', '$dark')" >/dev/null
    mount 'lwtAdded({ now: 1810900800 - 13 * 86400 })'
    expect "$mode: no element of the page has an inline style" "$(js 'document.querySelectorAll(".lwt [style]").length')" 0
    expect "$mode: the verdict of an added router" "$(colour '[data-lw=verdict]' color)" "$([ "$mode" = dark ] && echo 'rgb(111, 208, 140)' || echo 'rgb(30, 123, 52)')"
    expect "$mode: the warning" "$(colour '[data-lw=warn]' backgroundColor)" "$([ "$mode" = dark ] && echo 'rgb(74, 58, 20)' || echo 'rgb(255, 244, 214)')"
    expect "$mode: and its text" "$(colour '[data-lw=warn]' color)" "$([ "$mode" = dark ] && echo 'rgb(255, 226, 160)' || echo 'rgb(92, 61, 0)')"
    mount '{ ok: true, code: "not_added" }'
    expect "$mode: the verdict of a router that is not added" "$(colour '[data-lw=verdict]' color)" "$([ "$mode" = dark ] && echo 'rgb(240, 195, 109)' || echo 'rgb(138, 90, 0)')"
    mount '{ ok: true, code: "unavailable" }'
    expect "$mode: the verdict of an unavailable Tailscale" "$(colour '[data-lw=verdict]' color)" "$([ "$mode" = dark ] && echo 'rgb(240, 195, 109)' || echo 'rgb(138, 90, 0)')"
    expect "$mode: the page's own text follows the theme" "$(js 'document.querySelector(".lwt .lwt-lede").textContent.length > 0 && getComputedStyle(document.body).backgroundColor')" "$([ "$mode" = dark ] && echo 'rgb(43, 43, 43)' || echo 'rgb(255, 255, 255)')"
done
echo ok

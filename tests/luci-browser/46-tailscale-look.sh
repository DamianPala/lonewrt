#!/usr/bin/env bash
# The buttons of Status > Tailscale against LuCI's own stylesheet (SPEC R109b, R115; the owner's review of
# 2026-12-06), with the real cascade.css of the rootfs loaded next to the harness's stand-ins: on a wide screen they
# are as high as LuCI's own (28 px, 14 px of padding, like Generate archive in System > Flash), and at 360 and 320
# px they are at least 44 px high. LW_LUCI_TS_VIEW points at another copy of the view, to see the test fail on it.
LWT_NAME=ts-look
# shellcheck source=tests/luci-browser/tailscale.bash
source "$(dirname "$0")/tailscale.bash"
# shellcheck source=tests/luci-browser/theme.bash
source "$(dirname "$0")/theme.bash"

open_page
theme_load
BTNS='.lwt .lwt-btns .btn'
LINK="window.lwtReplies.link = { ok: true, code: 'link', url: 'https://login.tailscale.com/a/abc123' }"
# the three pages with buttons: an added router (open the router, sign out), a router that is not added and the
# link that one click on it gives (open the link, copy it)
shown() { # NAME: the buttons of every page, measured by the check that follows
    mount 'lwtAdded()'
    "$@" "$NAME: an added router" "$BTNS"
    mount '{ ok: true, code: "not_added" }' "$LINK"
    "$@" "$NAME: a router that is not added" "$BTNS"
    js 'document.querySelector("[data-lw=link-get]").click()' >/dev/null
    wait_for 'document.querySelector("[data-lw=link-open]") !== null' || fail "$NAME: no link"
    "$@" "$NAME: with a sign-in link" "$BTNS"
}

ab set viewport 1400 900 >/dev/null
NAME="1400 px" shown expect_stock_buttons
for width in 360 320; do
    ab set viewport "$width" 800 >/dev/null
    NAME="$width px" shown expect_touch_buttons
    mount 'lwtAdded()'
    expect_stacked_rows "$width px: the key and value rows of an added router" '.lwt'
done
echo ok

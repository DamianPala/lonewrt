#!/usr/bin/env bash
# Test of tools/sms-preview without a browser: every text of chat.json that the router sends is in the router's
# scripts (the fixed part of each reply), and the renderer escapes text and refuses an unknown sender.
# Run: tools/sms-preview/test.sh
# shellcheck disable=SC2016  # the texts to find are source lines of the scripts, not to expand
set -euo pipefail

FW="$(cd "$(dirname "$0")/../.." && pwd)"
HERE=$FW/tools/sms-preview
LIB=$FW/src/files/usr/lib/lw
fail() { echo "FAIL: $*" >&2; exit 1; }

# the fixed words of each router reply, as the scripts write them (NT_NAME is the name before the colon)
has() { rg -qF -- "$1" "$LIB"/smsctl.sh "$LIB"/remote.sh || fail "not in the scripts: $1"; }
has 'internet OK${_scn:+ ($_scn)}, signal $_scq.'
has 'On since '
has 'Balance $BAL_AMOUNT $BAL_CUR ($(sc_day "$BAL_DATE")).'
has "data off. SMS, forward, sms and ussd still work. Send data on to turn internet back on."
has 'Next time in one SMS: %s'
has "' [end]'"
python3 -I - "$HERE/chat.json" <<'PYEOF' || fail "chat.json is not as expected"
import json
import sys

chat = json.load(open(sys.argv[1], encoding="utf-8"))
msgs = chat["messages"]
assert [m["from"] for m in msgs] == ["admin", "router"] * 4, "the thread is four commands and four replies"
for m in msgs:
    if m["from"] == "router":
        assert m["text"].startswith("Home router: "), m["text"]
        assert all(ord(c) < 128 for c in m["text"]), "a reply is ASCII (R46a)"
        # a reply of the router is one SMS here: at most 160 characters (R46a), with the line breaks it has
        assert len(m["text"]) <= 160, len(m["text"])
PYEOF

html=$(python3 -I "$HERE/render.py" "$HERE/chat.json")
case $html in *'Next time in one SMS: ussd *111# 4'*) ;; *) fail "the replay line is not drawn" ;; esac
printf '{"title":"<b>","day":"d","messages":[{"from":"router","time":"1","text":"<i>&"}]}' >"${TMPDIR:-/var/tmp}/smp-t.$$.json"
html=$(python3 -I "$HERE/render.py" "${TMPDIR:-/var/tmp}/smp-t.$$.json")
rm -f "${TMPDIR:-/var/tmp}/smp-t.$$.json"
case $html in *'&lt;i&gt;&amp;'*) ;; *) fail "text is not escaped" ;; esac
printf '{"title":"t","day":"d","messages":[{"from":"x","time":"1","text":"t"}]}' |
    python3 -I "$HERE/render.py" /dev/stdin >/dev/null 2>&1 && fail "an unknown sender was drawn"
echo ok

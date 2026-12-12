"""Draws a chat of SMS (chat.json) as phone SMS bubbles: HTML on stdout.

Usage: render.py CHAT.json [ZOOM]
The messages are plain text, escaped; "admin" is the phone's owner (right, blue), "router" the other side.
"""
import html
import json
import sys

CSS = """
html { zoom: %(zoom)s }
body { margin: 0; background: #fff; font-family: 'Liberation Sans', 'Noto Sans', Arial, sans-serif }
#phone { width: 412px; background: #fff; color: #202124 }
.bar { display: flex; align-items: center; gap: 14px; height: 56px; padding: 0 16px; border-bottom: 1px solid #e3e5e8 }
.bar .back { font-size: 22px; color: #5f6368 }
.bar .name { font-size: 19px; font-weight: 600 }
.day { text-align: center; font-size: 12px; color: #5f6368; margin: 14px 0 6px }
.chat { padding: 4px 12px 14px; display: flex; flex-direction: column; gap: 3px }
.msg { max-width: 82%%; padding: 9px 13px; border-radius: 18px; font-size: 15px; line-height: 1.32; white-space: pre-wrap; overflow-wrap: anywhere }
.router { align-self: flex-start; background: #eceff1; border-bottom-left-radius: 5px }
.admin { align-self: flex-end; background: #1a73e8; color: #fff; border-bottom-right-radius: 5px }
.time { align-self: flex-start; font-size: 11px; color: #5f6368; margin: 0 0 8px 6px }
.time.router { background: none }
.time.admin { align-self: flex-end; margin: 0 6px 8px 0; background: none }
.input { margin: 0 12px 14px; height: 44px; border-radius: 22px; background: #f1f3f4; color: #5f6368; font-size: 15px; display: flex; align-items: center; padding: 0 18px }
"""


def render(chat, zoom):
    out = ["<!doctype html><meta charset='utf-8'><title>%s</title><style>%s</style>"
           % (html.escape(chat["title"]), CSS % {"zoom": zoom}),
           "<div id='phone'><div class='bar'><span class='back'>&#8592;</span><span class='name'>%s</span></div>"
           % html.escape(chat["title"]),
           "<div class='day'>%s</div><div class='chat'>" % html.escape(chat["day"])]
    for m in chat["messages"]:
        who = m["from"]
        if who not in ("admin", "router"):
            raise SystemExit("render.py: unknown sender %r" % who)
        out.append("<div class='msg %s'>%s</div><div class='time %s'>%s</div>"
                   % (who, html.escape(m["text"]), who, html.escape(m["time"])))
    out.append("</div><div class='input'>Text message</div></div>")
    return "".join(out)


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf-8") as f:
        sys.stdout.write(render(json.load(f), sys.argv[2] if len(sys.argv) > 2 else "1"))

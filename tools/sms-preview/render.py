"""Draws a chat of SMS (chat.json) as phone SMS bubbles: HTML on stdout.

Usage: render.py CHAT.json [ZOOM] [dark|light]   (dark by default)
The messages are plain text, escaped; "admin" is the phone's owner (right, blue), "router" the other side.
"""
import html
import json
import sys

THEMES = {
    "light": {"bg": "#fff", "text": "#202124", "line": "#e3e5e8", "muted": "#5f6368", "recv": "#eceff1",
              "sent": "#1a73e8", "senttext": "#fff", "input": "#f1f3f4"},
    "dark": {"bg": "#111214", "text": "#e8eaed", "line": "#2a2c30", "muted": "#9aa0a6", "recv": "#2b2d31",
             "sent": "#2f5f9e", "senttext": "#f1f5fb", "input": "#1e2024"},
}

CSS = """
html { zoom: %(zoom)s }
body { margin: 0; background: %(bg)s; font-family: 'Liberation Sans', 'Noto Sans', Arial, sans-serif }
#phone { width: 412px; background: %(bg)s; color: %(text)s }
.bar { display: flex; align-items: center; gap: 14px; height: 56px; padding: 0 16px; border-bottom: 1px solid %(line)s }
.bar .back { font-size: 22px; color: %(muted)s }
.bar .name { font-size: 19px; font-weight: 600 }
.day { text-align: center; font-size: 12px; color: %(muted)s; margin: 14px 0 6px }
.chat { padding: 4px 12px 14px; display: flex; flex-direction: column; gap: 3px }
.msg { max-width: 82%%; padding: 9px 13px; border-radius: 18px; font-size: 15px; line-height: 1.32; white-space: pre-wrap; overflow-wrap: anywhere }
.router { align-self: flex-start; background: %(recv)s; border-bottom-left-radius: 5px }
.admin { align-self: flex-end; background: %(sent)s; color: %(senttext)s; border-bottom-right-radius: 5px }
.time { align-self: flex-start; font-size: 11px; color: %(muted)s; margin: 0 0 8px 6px }
.time.router { background: none }
.time.admin { align-self: flex-end; margin: 0 6px 8px 0; background: none }
.input { margin: 0 12px 14px; height: 44px; border-radius: 22px; background: %(input)s; color: %(muted)s; font-size: 15px; display: flex; align-items: center; padding: 0 18px }
"""


def render(chat, zoom, theme="dark"):
    out = ["<!doctype html><meta charset='utf-8'><title>%s</title><style>%s</style>"
           % (html.escape(chat["title"]), CSS % dict(THEMES[theme], zoom=zoom)),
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
        sys.stdout.write(render(json.load(f), sys.argv[2] if len(sys.argv) > 2 else "1",
                                    sys.argv[3] if len(sys.argv) > 3 else "dark"))

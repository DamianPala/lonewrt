# The JSON of the LuCI page Status > Presence (SPEC R87 to R87f, D255): reads what
# `lw-presence query multi now calendar:YYYY-MM:12 nights stays:30 hours:30 gaps classes:30` prints and
# writes one JSON object. Loaded after lib.awk (`awk -f lib.awk -f luci.awk`), busybox awk. The times are
# the router's local `YYYY-MM-DD HH:MM` (fdt of lib.awk), so the page never has to know the zone.
# Variables: tz, now (epoch), alert_arrived, alert_empty, telegram (0|1), stale (0|1: the previous cache
# answered after a class change, R83j; the object then carries "stale":true).

# a JSON string: control characters become spaces, a backslash and a quote are escaped; other bytes
# (the UTF-8 of a device name) go through as they are. A loop, not gsub: the backslashes of a gsub
# replacement are read differently by every awk
function js(s,   i, c, out) {
    for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (c == "\\") out = out "\\\\"
        else if (c == "\"") out = out "\\\""
        else if (c < " " || c == "\177") out = out " "
        else out = out c
    }
    return "\"" out "\""
}
function push(list, item) { return (list == "" ? "" : list ",") item }
function bool(v) { return v + 0 ? "true" : "false" }

BEGIN { FS = "\t"; tz_init(tz) }

/^## / { split($0, w, " "); view = w[2]; next }

view == "now" && $1 == "N" {
    nstate = $2; nsince = $4; nphones = $5 + 0
}
view == "now" && $1 == "A" { nactive = push(nactive, js($3)) }

view == "calendar" && $1 == "M" {
    if (cmonth != "") cal = push(cal, month_json())
    cmonth = $2; cnights = $3 + 0; cstays = $4 + 0; cdata = $5 + 0; cdays = ""
}
view == "calendar" && $1 == "D" { cdays = push(cdays, js($3)) }

view == "nights" && $1 == "M" { ntotal += $3; ncur = $2; ncurn = $3 + 0; ncurs = $4 + 0 }
view == "nights" && $1 == "B" { nbest = $2; nbestn = $3 + 0 }

# short visits are not stays: the table lists the stays, the calendar shows the visits
view == "stays" && $1 == "S" && $2 == "stay" {
    stays = push(stays, sprintf("{\"start\":%s,\"end\":%s,\"nights\":%d,\"phones\":%d,\"ongoing\":%s}",
        js($3), js($4), $5, $6, bool($4 == "")))
}

view == "hours" && $1 == "W" { wfirst = $2; wlast = $3 }
view == "hours" && $1 == "H" { hrs = push(hrs, sprintf("{\"date\":%s,\"levels\":%s}", js($2), js($3))); nh++ }

view == "gaps" && $1 == "G" { ng++; gf[ng] = $2; gl[ng] = $3 }

# R117: name is what the bot calls the device, base the same without the owner's name (the placeholder of
# the name field), owner the owner's name or empty (the value of the field)
view == "classes" && $1 == "V" {
    devs = push(devs, sprintf("{\"mac\":%s,\"name\":%s,\"base\":%s,\"owner\":%s,\"link\":%s,\"setting\":%s,\"class\":%s,\"now\":%s,\"always\":%s,\"first\":%s,\"last\":%s}",
        js(toupper($2)), js($3), js($14), js($15), js($4), js($5), js($6), bool($9), bool($10), js(fdt($7)), js(fdt($8))))
}

function month_json() {
    return sprintf("{\"month\":%s,\"nights\":%d,\"stays\":%d,\"data\":%s,\"days\":[%s]}",
        js(cmonth), cnights, cstays, bool(cdata), cdays)
}

# the no-data runs inside the 30 days of the hour grid only, cut to its first and last hour
function gaps_json(   i, a, b, out) {
    for (i = 1; i <= ng; i++) {
        a = gf[i]; b = gl[i]
        if (wfirst == "" || b < wfirst " 00" || a > wlast " 23") continue
        if (a < wfirst " 00") a = wfirst " 00"
        if (b > wlast " 23") b = wlast " 23"
        out = push(out, sprintf("{\"first\":%s,\"last\":%s}", js(a), js(b)))
    }
    return out
}

END {
    if (cmonth != "") cal = push(cal, month_json())
    printf "{\"presence\":\"on\",\"ready\":true,%s\"today\":%s,", (stale + 0 ? "\"stale\":true," : ""), js(substr(fdt(now), 1, 10))
    printf "\"now\":{\"state\":%s,\"since\":%s,\"phones\":%d,\"active\":[%s]},", js(nstate), js(nsince), nphones, nactive
    printf "\"nights\":{\"total\":%d,\"current\":{\"month\":%s,\"nights\":%d,\"stays\":%d},\"busiest\":%s,\"busiest_nights\":%d},",
        ntotal, js(ncur), ncurn, ncurs, js(nbest), nbestn
    printf "\"stays\":[%s],\"months\":[%s],", stays, cal
    printf "\"hours\":{\"first\":%s,\"last\":%s,\"days\":[%s]},", js(wfirst), js(wlast), hrs
    printf "\"gaps\":[%s],\"devices\":[%s],", gaps_json(), devs
    printf "\"alerts\":{\"arrived\":%s,\"empty\":%s,\"telegram\":%s}}\n", bool(alert_arrived), bool(alert_empty), bool(telegram)
}

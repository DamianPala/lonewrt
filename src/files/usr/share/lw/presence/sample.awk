# One sample from the sources (SPEC R78a, R78b). Input, one line per fact, MACs as 12 lower-case hex digits:
#   W <mac> <bytes> <connected_time>   a station of an access point (rx.bytes + tx.bytes)
#   C <mac>                            a device the bridge saw on the cable port
#   B <mac> <bytes>                    nlbwmon's rx_bytes + tx_bytes of a MAC (the cable devices' bytes)
# -v slot=<this sample's slot> -v cnt=<counters file> -v floor=<activity floor in bytes>.
# Prints `<slot> <mac>:<p|a>:<w|c> ...` and rewrites the counters file ("#slot N", then
# "<mac> <bytes> <connected_time>" of each device), which holds the previous sample's numbers.
# A device is active when it moved more than the floor since the immediately previous sample; one
# without that sample (first seen, first after a gap or a router start) is not (R78b, D273).
BEGIN {
    pslot = -1
    while ((getline line < cnt) > 0) {
        if (line ~ /^#slot /) { pslot = substr(line, 7) + 0; continue }
        split(line, f, " ")
        pb[f[1]] = f[2] + 0; pct[f[1]] = f[3] + 0
    }
    close(cnt)
    prev = (pslot == slot - 1)
}
$1 == "W" { w[$2] = 1; wb[$2] = $3 + 0; wc[$2] = $4 + 0; next }
$1 == "C" { c[$2] = 1; next }
$1 == "B" { nb[$2] = $3 + 0 }
function moved(m, b, ct, restart) {
    if (!prev || !(m in pb) || pb[m] < 0 || b < 0) return 0
    if (restart && (b < pb[m] || ct < pct[m])) return b
    return b >= pb[m] ? b - pb[m] : 0
}
END {
    out = slot
    tmp = cnt ".new"
    print "#slot " slot > tmp
    for (m in w) {
        st = moved(m, wb[m], wc[m], 1) > floor ? "a" : "p"
        out = out " " m ":" st ":w"
        print m, wb[m], wc[m] > tmp
    }
    for (m in c) {
        if (m in w) continue
        b = (m in nb) ? nb[m] : -1
        st = moved(m, b, 0, 0) > floor ? "a" : "p"
        out = out " " m ":" st ":c"
        print m, b, 0 > tmp
    }
    close(tmp)
    print out
}

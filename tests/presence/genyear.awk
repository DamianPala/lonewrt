# A made-up year of samples for the presence tests and the bench (SPEC R83, read cost). Every device
# and MAC is invented. Usage:
#   awk -v d0=<first slot> -v days=365 -v seed=1 -f genyear.awk | lw-presence _feed
# Output: one line per sample, `<slot> <mac>:<p|a> ...` (the `_feed` format). 30 devices: 3 home
# devices (a TV, a speaker, a plug; factory addresses, there all the time) and 27 guest devices
# (phones with random addresses, laptops with factory ones) that come with a stay of 1 to 12 days,
# three of them at most at once, with bursts of activity by hour of the day. The router is off on
# a few days (no sample), and now and then a night passes without phones.
function mac(i) { return sprintf("%s%04x%02x", (i <= 3 ? "0011aa" : (i % 3 == 0 ? "00ccbb" : "a2eecc")), i * 7919 % 65536, i) }
BEGIN {
    srand(seed + 0)
    if (d0 == "") d0 = 5908020
    if (days == "") days = 365
    ndev = 30
    for (d = 0; d < days; d++) off[d] = (rand() < 0.01)
    left = 0
    for (d = 0; d < days; d++) {
        if (left <= 0 && rand() < 0.3) {
            left = 1 + int(rand() * 12)
            ng = 1 + int(rand() * 3)
            for (g = 0; g < ng; g++) stay[d, g] = 4 + int(rand() * 27)
            curn = ng
            for (g = 0; g < ng; g++) cur[g] = stay[d, g]
        }
        if (left > 0) { n[d] = curn; for (g = 0; g < curn; g++) gd[d, g] = cur[g]; left-- } else n[d] = 0
    }
    for (d = 0; d < days; d++) {
        if (off[d]) continue
        for (s = 0; s < 288; s++) {
            slot = d0 + d * 288 + s
            hr = int(s / 12)
            line = slot
            line = line " " mac(1) ":" ((hr >= 18 && hr < 23 && rand() < 0.5) ? "a" : "p")
            line = line " " mac(2) ":p " mac(3) ":p"
            for (g = 0; g < n[d]; g++) {
                k = gd[d, g]
                if (k % 3 == 0 && hr < 8 && rand() < 0.5) continue
                if (hr < 7 && k % 3 != 0 && rand() < 0.6) continue
                key = d SUBSEP g
                if (act[key] == 1) act[key] = (rand() < 0.7) ? 1 : 0
                else act[key] = (rand() < (hr >= 9 && hr < 23 ? 0.12 : 0.03)) ? 1 : 0
                line = line " " mac(k) ":" (act[key] ? "a" : "p")
            }
            print line
        }
    }
}

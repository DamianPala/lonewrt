# The recorder's core: takes finished samples and writes the history in RAM (SPEC R78, R83, D267).
# Input lines: `<slot> <mac>:<p|a>[:<w|c>] ...`, p = present, a = present and active, MACs as 12
# lower-case hex digits, slots ascending; a slot not after the last recorded one is ignored.
# -v run=<RAM dir> -v tz=<zone> -v leases=<dhcp.leases> -v rawmax=<samples kept in raw>.
#
# What it writes, all under run/:
#   log.YYYYMM  the month's lines of the history stream, appended; flushed to the month's file on flash
#   st          the last sample's state ("slot N", then "<mac> <1|2> <w|c>"), the base of the next delta
#   dev         the devices: mac TAB link TAB first slot TAB last slot TAB name
#   raw         the last rawmax samples as they came, for the alert rules (R85)
#   first       the slot of the first sample of the history (R79a, R85d)
#
# The history stream is one text line per change, so a quiet flat costs nothing between changes:
#   P <slot> <flag> <mac>+ <mac>- ...   devices that joined (+) or left (-) at that slot
#   A <slot> <flag> <mac>+ <mac>- ...   devices that became active (+) or stopped being active (-)
#   E <slot>      the last valid slot before a gap: nothing is known from the next slot to the next line
#   T <slot>      the last valid slot at the end of a flush or of a month; the run goes on if lines follow
# flag `.` is a change against the state before it; `s` is a full snapshot of the present (P) or
# active (A) devices, which is what the first line of a run and of a month is. The state before a
# snapshot does not carry over; the samples are valid from a line to the slot before the next line
# (or to its E or T), so a gap needs no line of its own beyond the E.
function lg(mk) { return run "/log." mk }
function snap(y, mk,   m, tp, ta) {
    tp = ""; ta = ""
    for (m in cur) {
        tp = tp " " m "+"
        if (cur[m] == 2) ta = ta " " m "+"
    }
    print "P " y " s" tp >> lg(mk)
    print "A " y " s" ta >> lg(mk)
}
function delta(y, mk,   m, tp, ta, was) {
    tp = ""; ta = ""
    for (m in cur) {
        was = (m in pst) ? pst[m] : 0
        if (!was) tp = tp " " m "+"
        if (cur[m] == 2 && was != 2) ta = ta " " m "+"
        else if (cur[m] != 2 && was == 2) ta = ta " " m "-"
    }
    for (m in pst) if (!(m in cur)) tp = tp " " m "-"
    if (tp != "") print "P " y " ." tp >> lg(mk)
    if (ta != "") print "A " y " ." ta >> lg(mk)
}
function sample(y,   mk, pmk, m, k) {
    mk = ymk(ldn(y * 300))
    if (first < 0) { first = y; print first > (run "/first"); close(run "/first") }
    if (pslot < 0) snap(y, mk)
    else {
        pmk = ymk(ldn(pslot * 300))
        if (y > pslot + 1) { print "E " pslot >> lg(pmk); snap(y, mk) }
        else if (mk != pmk) { print "T " pslot >> lg(pmk); snap(y, mk) }
        else delta(y, mk)
    }
    for (m in cur) {
        if (!(m in dfirst)) dfirst[m] = y
        dlast[m] = y
        dlink[m] = clink[m] == "c" ? "cable" : "wifi"
        if (m in lname) dname[m] = lname[m]
    }
    delete pst; delete plink
    for (m in cur) { pst[m] = cur[m]; plink[m] = clink[m] }
    pslot = y
    line = y
    for (m in cur) line = line " " m ":" (cur[m] == 2 ? "a" : "p")
    rl[rn % rawmax] = line; rn++
}
BEGIN {
    tz_init(tz)
    pslot = -1; first = -1; rn = 0
    f = run "/st"
    while ((getline line < f) > 0) {
        split(line, a, " ")
        if (a[1] == "slot") pslot = a[2] + 0
        else { pst[a[1]] = a[2] + 0; plink[a[1]] = a[3] }
    }
    close(f)
    f = run "/first"
    if ((getline line < f) > 0) first = line + 0
    close(f)
    f = run "/dev"
    while ((getline line < f) > 0) {
        split(line, a, "\t")
        dlink[a[1]] = a[2]; dfirst[a[1]] = a[3] + 0; dlast[a[1]] = a[4] + 0; dname[a[1]] = a[5]
    }
    close(f)
    f = run "/raw"
    while ((getline line < f) > 0) { rl[rn % rawmax] = line; rn++ }
    close(f)
    while ((getline line < leases) > 0) {
        split(line, a, " ")
        if (a[4] != "" && a[4] != "*") lname[mac12(a[2])] = clean(a[4])
    }
    close(leases)
}
$1 + 0 > pslot {
    delete cur; delete clink
    for (i = 2; i <= NF; i++) {
        split($i, a, ":")
        if (a[1] == "") continue
        cur[a[1]] = a[2] == "a" ? 2 : 1
        clink[a[1]] = a[3]
    }
    sample($1 + 0)
}
END {
    if (pslot < 0) exit
    f = run "/st.new"
    print "slot " pslot > f
    for (m in pst) print m, pst[m], plink[m] > f
    close(f)
    f = run "/dev.new"
    for (m in dlast) print m "\t" dlink[m] "\t" dfirst[m] "\t" dlast[m] "\t" dname[m] > f
    close(f)
    f = run "/raw.new"
    for (i = (rn > rawmax ? rn - rawmax : 0); i < rn; i++) print rl[i % rawmax] > f
    close(f)
}

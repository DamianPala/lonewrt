# shellcheck shell=sh
# Shared setup for tests/ladder/backup-*.sh (sourced; no .sh suffix, so run-all.sh does not run it): the
# stand-in of lw-wifi-backup (tests/stubs/lw-wifi-backup-stub) and what the tests ask of it.
# shellcheck source=tests/ladder/ladder.inc
. /fw/tests/ladder/ladder.inc

BK=$T/bk
RUN_DIR=/var/run/lw-wifi-backup
STATUS=/tmp/lw-link.status
RECORD=/etc/lw-link.outage
HEX=5361766564
mkdir -p "$BK" "$RUN_DIR"
: >"$BK/calls"

# bk_set KNOB VALUE: tells the stand-in what to do (try-rc, check-rc, leave-rc, try-takes)
bk_set() { echo "$2" >"$BK/$1"; }
# bk_calls WORD: the calls of the stand-in whose first argument is WORD, as "UPTIME ARGS" lines
bk_calls() { grep -E "^[0-9]+ $1( |\$)" "$BK/calls" || true; }
bk_count() { bk_calls "$1" | grep -c . || true; }
# bk_active: the network in use as the outcomes file says; empty without one
bk_active() { jsonfilter -i "$RUN_DIR/outcomes.json" -e '@.active' 2>/dev/null || true; }
bk_put_active() {
    mkdir -p "$RUN_DIR"
    printf '{"trying":false,"active":"%s","outcomes":{"%s":"In use"}}\n' "$HEX" "$HEX" >"$RUN_DIR/outcomes.json"
}
# the radio the next EDGE cycle reads: lte, 2g, 3g or unknown
bk_radio() {
    case $1 in
        lte) _act=7 ;;
        2g) _act=0 ;;
        3g) _act=2 ;;
        unknown) echo HANG >"$T/at/AT_COPS_"; return 0 ;;
    esac
    printf '+COPS: 0,0,"Test",%s\n' "$_act" >"$T/at/AT_COPS_"
}

# R136i, D462: the link repair leaves the flag that it restarts the router one cycle from now
# (lw_ussd_restart_warn, S4a); the service sends one SMS to each admin number with a stored USSD path
# and to the number forwarding goes to, `<name>: self-repair restarts the router in about 5 min. An open
# USSD menu will close.`, counted toward the 30 (R137), once per restart, and none once the 30 are
# reached (R137f). The flag is written by the image's own writer here, so the contract between the
# ladder and the service is the real one.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
# shellcheck source=tests/notify/ussd.inc
. /fw/tests/notify/ussd.inc

A3=+48000000003
admins_set "$A1,$A2,$A3"
# the paths live 10 min and the windows 10 min: the test moves the clock by 11 min between the steps
export LW_USSD_LIFE=100000
WARN="$N: self-repair restarts the router in about 5 min. An open USSD menu will close."
FLAG=/var/run/lw-ussd/restart-warn
warn() { sh -c ". /usr/lib/lw/common.sh; lw_ussd_restart_warn $1"; }
nums() { # N: the numbers of the SMS since the mark, sorted, one line
    _n=1
    _l=''
    while [ "$_n" -le "$1" ]; do
        _l="$_l $(to_n "$_n")"
        _n=$((_n + 1))
    done
    printf '%s\n' "$_l" | tr ' ' '\n' | sed '/^$/d' | sort | tr '\n' ' ' | sed 's/ $//'
}

# --- two admins with a stored path and a third number forwarding goes to: one SMS each
fresh
ussd "$A1" 'ussd *100#'
ussd "$A2" 'ussd *100#'
# the windows of the walks end, forwarding goes to the third admin
wall_add 700
lw_uptime_add 50
passes 2
from "$A3" 'forward on 60'
rm -f "$T/syslog"
: >"$T/syslog"
mark
warn 3
pass
expect_new 3 "two admins with a path and the forwarding number"
lw_expect_eq "$(nums 3)" "48000000001 48000000002 48000000003" "each of the three numbers once"
for i in 1 2 3; do lw_expect_eq "$(text_n $i)" "$WARN" "the warning, SMS $i"; done
passes 3
expect_new 3 "once per restart: the flag stays and nothing more is sent"
# the next restart has the next key
mark
warn 4
pass
expect_new 3 "the next restart gets its warning"
# a service that is started again between knows the key (RAM)
mark
pass
expect_new 0 "the same key after a pass"

# --- an admin who is also the forwarding number gets one; one with no path and no forwarding gets none
fresh
ussd "$A1" 'ussd *100#'
wall_add 700
lw_uptime_add 50
passes 2
from "$A1" 'forward on 60'
mark
warn 1
pass
expect_new 1 "the admin with a path who is also the forwarding number: one SMS"
lw_expect_eq "$(to_n 1)" 48000000001 "to that number"
fresh
mark
warn 1
passes 2
expect_new 0 "no path and no forwarding: nobody to warn"

# --- the 30 of R137: at 29 the warning is the 30th SMS and the notice of R137f follows; nobody after that
fresh
ussd "$A1" 'ussd *100#'
ussd "$A2" 'ussd *100#'
wall_add 700
lw_uptime_add 50
passes 2
n=$(used)
while [ "$n" -lt 29 ]; do
    echo "$(cat "$T/wall") o" >>"$RS"
    n=$((n + 1))
done
mark
warn 2
pass
expect_new 2 "at 29 SMS: the warning and the notice of the limit"
lw_expect_eq "$(text_n 1)" "$WARN" "the 30th SMS is the warning"
lw_expect_eq "$(text_n 2)" "$N: 30 SMS today, the daily limit. No replies until tomorrow." "the notice of R137f, not counted"
lw_expect_eq "$(used)" 30 "30 counted"
passes 3
expect_new 2 "after the 30 nothing more"
# at 30 already: nothing, the flag or not
fresh
ussd "$A1" 'ussd *100#'
n=$(used)
while [ "$n" -lt 30 ]; do
    echo "$(cat "$T/wall") o" >>"$RS"
    n=$((n + 1))
done
mark
warn 5
passes 2
expect_new 0 "at 30 SMS: no warning"

# --- a flag that is no warning: old, from the future, damaged, in a directory that is not root's, a link
fresh
ussd "$A1" 'ussd *100#'
for bad in '7' '7 x' '7 99999 junk' 'x 5' ''; do
    mkdir -p /var/run/lw-ussd
    printf '%s\n' "$bad" >"$FLAG"
    mark
    passes 2
    expect_new 0 "damaged flag '$bad'"
done
mkdir -p /var/run/lw-ussd
echo "8 $(($(cut -d. -f1 "$T/uptime") + 100))" >"$FLAG"
mark
passes 2
expect_new 0 "a flag from the future"
lw_uptime_add 2000
echo "9 100" >"$FLAG"
mark
passes 2
expect_new 0 "an old flag (older than 2 cycles)"
echo "10 $(($(cut -d. -f1 "$T/uptime") - 30))" >"$FLAG"
mark
passes 2
expect_new 1 "a young flag"
lw_expect_eq "$(text_n 1)" "$WARN" "the warning"
rm -f "$FLAG"
ln -s /nowhere "$FLAG"
mark
passes 2
expect_new 0 "a link as the flag"
rm -f "$FLAG"

# --- a walk running: nothing goes out until it ends
fresh
ussd "$A1" 'ussd *100#'
menu s120h '1 15 2' <<'EOF'
Slow level 0
1 Down
EOF
for p in s120h_1 s120h_1_1 s120h_1_1_1; do
    menu "$p" '1 15 2' <<'EOF'
Slow level
1 Down
EOF
done
menu s120h_1_1_1_1 '0 15 2' <<'EOF'
Slow end
EOF
mark
from "$A2" 'ussd *120# 1 1 1 1'
warn 6
pass
walking=$([ -e "$W/walk" ] && echo y)
lw_expect_eq "$walking" y "the walk is running"
expect_new 0 "no warning during a walk"
walk_wait
passes 2
# the warning goes to the number with a path and to the one whose window the walk opened
[ "$(($(sms_out) - M))" -ge 2 ] || lw_fail "no warning after the walk"
lw_expect_eq "$(sed -n "$((M + 1)),\$p" "$T/sms-sent" | grep -c "$WARN")" 2 "the warning goes to both numbers after the walk"
echo ok

# R149e, R148b, R19: the restart is the ladder's path (record of the cause, sync, reboot) and one syslog line; it
# acts with data off and with the ladder passive, and changes neither the ladder's state nor brings an interface
# up; the ladder itself still restarts nothing while data is off.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/modem/helpers.inc
. /fw/tests/modem/helpers.inc
# shellcheck source=tests/modem/atwatch.inc
. /fw/tests/modem/atwatch.inc
aw_setup
ST=/etc/wwan-recover.state

# passive ladder: 6 restarts used, passive mode
printf 'cycles=120\nreboots=6\nclass=unknown\npassive=1\nuptime=900\n' >"$ST"
cp "$ST" "$T/state.before"
aw_silent
aw_samples 13
lw_expect_eq "$(aw_reboots)" 1 "restarts with the ladder passive"
cmp "$ST" "$T/state.before" || lw_fail "the ladder's state changed"
lw_expect_eq "$(cat "$T/events")" "reboot " "events: the restart and nothing else (no ifup, no ifdown)"
lw_expect_no_grep "$T/syslog" 'wwan-recover'
lw_expect_no_grep "$T/syslog" 'REBOOT'
lw_expect_grep "$T/syslog" ' lw-atwatch: the modem has not answered for 60 min, the router restarts$'
lw_expect_grep /etc/lw-link.restart '^cause=selfrepair$'
lw_expect_grep /etc/lw-link.restart "^boot=$(cat /proc/sys/kernel/random/boot_id)$"

# data off by SMS (the RAM flag and the flash one), the ladder skips its cycles and still this restarts
for flag in ram flash; do
    aw_setup
    rm -f /var/run/lw-data-off
    rm -rf /etc/lw-data
    if [ "$flag" = ram ]; then
        mkdir -p /var/run
        echo off >/var/run/lw-data-off
    else
        mkdir -p /etc/lw-data
        echo off >/etc/lw-data/off
    fi
    printf 'cycles=3\nreboots=1\nclass=none\npassive=0\nuptime=900\n' >"$ST"
    cp "$ST" "$T/state.before"
    aw_silent
    aw_samples 13
    lw_expect_eq "$(aw_reboots)" 1 "restarts with data off ($flag)"
    cmp "$ST" "$T/state.before" || lw_fail "the ladder's state changed with data off ($flag)"
    lw_expect_eq "$(cat "$T/events")" "reboot " "events with data off ($flag)"
    [ ! -e /var/run/lw-data-cycles ] || lw_fail "the data-off cycle count moved"
done

# the ladder keeps to its own rule meanwhile: data off, 100 failed cycles, no restart of its own
aw_setup
mkdir -p /var/run
echo off >/var/run/lw-data-off
lw_net down down
for _ in 1 2 3; do wwan-recover >/dev/null 2>&1 || :; done
lw_expect_eq "$(aw_reboots)" 0 "restarts of the ladder with data off"
rm -f /var/run/lw-data-off /var/run/lw-data-cycles
echo ok

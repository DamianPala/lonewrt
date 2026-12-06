# Helpers of tests/luci/loghistory-*.sh (SPEC R116 to R116c, D396, D401, D403), sourced after /fw/tests/lib.sh. Not a test
# itself. The sandbox's / stands for the router's flash, /tmp is RAM, as there. All names, numbers, keys and texts below
# are made up.
# shellcheck shell=sh disable=SC2034  # the values are read by the scripts that source this file

ACT=/usr/libexec/lw-loghistory-action
L=/root/openwrt.log
D=/root/log
SMSD=/root/sms-archive
# the private values the bundle must never hold, planted in the sources
TOKEN='123456789:AAHfakeFAKEtoken_NOTrealTOKEN0000'
# an apostrophe, which `uci show` prints as '\''
WIFIKEY="fake-wifi'key-0001"
SMSTEXT='SECRETSMSTEXT-open-the-garage'
PHONE='+48600100200'
CHAT='987654321'
DEVNAME='Kitchen-TV-Anna'
MAC='aa:bb:cc:dd:ee:01'
PRESENCE='lw-presence: Anna-iPhone arrived'

# lh_world: the image's files, the system settings (a hostname that needs cleaning, the log file), the secret keys of
# the settings, no log, no pieces, no SMS archive, no record
lh_world() {
    lw_setup
    rm -rf "$D" "$SMSD" "$L" "$L.old" "$L.old.arch" /tmp/lw-lhwork.* /tmp/lw-loghistory.* /root/wwan-recover-snapshot.txt* \
        /etc/lw-build /etc/lw-link.outage /tmp/lw-link.boot /etc/wwan-recover.state /tmp/lw-signal.log "$T/hook" "$T/forbidden"
    : >/etc/config/system
    uci -q add system system >/dev/null
    uci -q set 'system.@system[0].log_file=/root/openwrt.log'
    uci -q set 'system.@system[0].hostname=My Router/1'
    uci -q commit system
    : >/etc/config/lonewrt
    chmod 600 /etc/config/lonewrt
    uci -q set lonewrt.notify=notify
    uci -q set "lonewrt.notify.token=$TOKEN"
    uci -q set "lonewrt.notify.chat=$CHAT"
    uci -q set "lonewrt.notify.sms_admins=$PHONE"
    uci -q commit lonewrt
    : >/etc/config/wireless
    uci -q set wireless.wifinet0=wifi-iface
    uci -q set "wireless.wifinet0.key=$WIFIKEY"
    uci -q commit wireless
}

# lh_line N [TAG]: one line of the log in the form logread writes, numbered N so a test can see order and repeats
lh_line() {
    printf 'Sat Dec  5 10:%02d:%02d 2026 daemon.notice %s: line %s\n' $(($1 / 60 % 60)) $(($1 % 60)) "${2:-lw-linkwatch}" "$1"
}
# lh_lines FROM TO [TAG]: lines FROM to TO
lh_lines() {
    _i=$1
    while [ "$_i" -le "$2" ]; do
        lh_line "$_i" "${3:-}"
        _i=$((_i + 1))
    done
}
# lh_piece N FROM TO: the gzip piece number N holding lines FROM to TO
lh_piece() {
    mkdir -p "$D"
    lh_lines "$2" "$3" | gzip -c >"$D/$(printf 'log-%06d.gz' "$1")"
}
# lh_numbers: the line numbers of what is on stdin, one per line: the order and the repeats show
lh_numbers() { sed -n 's/.* line \([0-9][0-9]*\)$/\1/p'; }
# lh_seq FROM TO: the numbers FROM to TO on one line, as `lh_numbers | tr '\n' ' '` prints them
lh_seq() { seq "$1" "$2" | tr '\n' ' '; }

# act ARGS...: the program's stdout in the file $T/out, its exit code in $RC, its stderr in $ERR
act() {
    RC=0
    "$ACT" "$@" >"$T/out" 2>"$T/act.err" || RC=$?
    ERR=$(cat "$T/act.err")
}
# jv PATH: a value of the last `info`, which is in $T/out
jv() { jsonfilter -i "$T/out" -e "$1"; }
# info: runs `info` and checks that it is one JSON object on one line
info() {
    act info
    lw_expect_eq "$RC" 0 "info: exit"
    lw_expect_eq "$(wc -l <"$T/out" | tr -d ' ')" 1 "info: one line"
    lw_expect_eq "$(jv '@.ok')" true "info: ok"
}
# lh_work: the work directories of requests that are left in RAM
lh_work() {
    for _w in /tmp/lw-lhwork.*; do
        [ -e "$_w" ] && printf '%s ' "${_w##*/}"
    done
    return 0
}
# lh_zcat_numbers FILE: the line numbers of the text in a gzip file, on one line
lh_zcat_numbers() { zcat "$1" | lh_numbers | tr '\n' ' '; }

# lh_hooks: a cp and a gzip in front of the real ones (put $T/hookbin first in PATH to use them) that run the hook once
# after the call of the tool that the hook is armed for: the hook moves itself away first, so it runs once. It changes
# the log files in the middle of a request.
lh_hooks() {
    mkdir -p "$T/hookbin"
    for _t in cp gzip; do
        cat >"$T/hookbin/$_t" <<WRAP
#!/bin/sh
/bin/$_t "\$@"
_rc=\$?
if [ -f "$T/hook" ] && [ "\$(cat "$T/hook.armed" 2>/dev/null)" = $_t ]; then
    mv "$T/hook" "$T/hook.run"
    rm -f "$T/hook.armed"
    sh "$T/hook.run"
fi
exit \$_rc
WRAP
        chmod 755 "$T/hookbin/$_t"
    done
}
# lh_hook TOOL SCRIPT: the next call of TOOL ends with SCRIPT
lh_hook() {
    printf '%s\n' "$2" >"$T/hook"
    echo "$1" >"$T/hook.armed"
}

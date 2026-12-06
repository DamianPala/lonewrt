#!/usr/bin/env bash
# R112, D402: after a kept-settings flash an open outage retains its first 2G notification.
# Use a pristine destination disk and the stock backup/restore commands for the flash boundary.
# Set LWVM_PREVIOUS_IMAGE_DIR to an earlier L1-capable image to exercise a two-version upgrade.
# shellcheck disable=SC2016,SC2119,SC2329 # guest scripts and indirect VM calls
# shellcheck source=tests/vm/lib.sh
. "$(dirname "$0")/lib.sh"

new_image=$IMAGE
IMAGE=${LWVM_PREVIOUS_IMAGE_DIR:-$new_image}
vm_init before
vm_start
must "source image boots" vm_wait_ready

setup_chat() {
    vm_sh '
        /etc/init.d/cron stop
        /etc/init.d/watchcat stop
        /etc/init.d/lw-notify stop
        uci set lonewrt.notify=notify
        uci set lonewrt.notify.token=111111:synthetic
        uci set lonewrt.notify.chat=-100123
        uci commit lonewrt
        mkdir -p /tmp/bot-stub /var/state
        touch /var/state/dnsmasqsec
        cat >/tmp/bot-stub/uclient-fetch <<'"'"'GUEST'"'"'
#!/bin/sh
for arg do
    case $arg in
        --post-file=*) post=${arg#*=} ;;
        */sendMessage) cat "$post" >>/tmp/outage-bot.posts; echo >>/tmp/outage-bot.posts ;;
    esac
done
echo '"'"'{"ok":true,"result":{"message_id":1}}'"'"'
GUEST
        chmod +x /tmp/bot-stub/uclient-fetch
        : >/tmp/outage-bot.posts
        cat >/tmp/outage-bot-tick <<'"'"'GUEST'"'"'
#!/bin/sh
export PATH=/tmp/bot-stub:$PATH
umask 077
. /usr/lib/lw/common.sh
. /usr/lib/lw/link-records.sh
. /usr/lib/lw/lang.sh
. /usr/lib/lw/notify.sh
nt_config || exit 1
nt_lang_load
mkdir -p "$NT_RUN"
nt_outage_tick
nt_flush
GUEST
        chmod +x /tmp/outage-bot-tick
    '
}

must "configure the made-up chat and stub its transport" setup_chat
must "take the source link down" vm_py link --run "$RUN" off
must "repair opens a record after two offline cycles" vm_sh '
    echo 1000.00 >/tmp/recover-clock
    LW_UPTIME_FILE=/tmp/recover-clock wwan-recover
    LW_UPTIME_FILE=/tmp/recover-clock wwan-recover
    grep -qx "state=open" /etc/lw-link.outage
'
must "the link comes back on EDGE" vm_py link --run "$RUN" on
# R40c, R110b: the backup alert waits for an online EDGE sample, then names the radio
must "the bot sent the backup alert once before the flash" vm_sh '
    touch /tmp/lw-edge
    LW_UPTIME_FILE=/tmp/recover-clock wwan-recover
    grep -qx "result=online" /tmp/lw-link.status
    grep -qx "network=EDGE" /tmp/lw-link.status
    /tmp/outage-bot-tick
    /tmp/outage-bot-tick
    test "$(grep -c "backup%20mode" /tmp/outage-bot.posts)" = 1
    grep -qx "state=open" /etc/lw-link.outage
'
kept=$(vm_sh '
    set -e
    sysupgrade -b /tmp/full-keep.tar.gz >/tmp/l1-sysupgrade.log 2>&1
    mkdir /tmp/l1-keep
    cd /tmp/l1-keep
    files="etc/lw-link.outage etc/lw-notify/outage-sent"
    tar -xzf /tmp/full-keep.tar.gz $files
')
# the guest has no base64; both files are short key=value text, so they travel as text
kept_outage=$(vm_sh 'cat /tmp/l1-keep/etc/lw-link.outage')
kept_sent=$(vm_sh 'cat /tmp/l1-keep/etc/lw-notify/outage-sent')

IMAGE=$new_image
vm_init after
vm_start
must "pristine destination image boots" vm_wait_ready
# setup_chat stops cron first, so no scheduled wwan-recover closes the restored outage early
must "configure the destination test transport" setup_chat
must "restore the two outage files selected by stock sysupgrade" vm_sh "
    set -e
    mkdir -p /tmp/l1-keep/etc/lw-notify
    printf '%s\n' '$kept_outage' >/tmp/l1-keep/etc/lw-link.outage
    printf '%s\n' '$kept_sent' >/tmp/l1-keep/etc/lw-notify/outage-sent
    tar -czf /tmp/l1-keep.tar.gz -C /tmp/l1-keep etc/lw-link.outage etc/lw-notify/outage-sent
    sysupgrade -r /tmp/l1-keep.tar.gz
    grep -qx 'state=open' /etc/lw-link.outage
"
gcheck "EDGE does not send a second backup alert" '
    touch /tmp/lw-edge
    /tmp/outage-bot-tick
    test ! -s /tmp/outage-bot.posts
'
must "repair observes LTE and closes the same outage" vm_sh '
    rm -f /tmp/lw-edge
    uci set network.wwan.modes=lte
    uci commit network
    wwan-recover
    grep -qx "state=closed" /etc/lw-link.outage
'
gcheck "exactly one Internet back, even after the bot loses its RAM markers" '
    /tmp/outage-bot-tick
    rm -r /tmp/lw-notify
    /tmp/outage-bot-tick
    test "$(grep -c "Internet%20back" /tmp/outage-bot.posts)" = 1
    test "$(wc -l </tmp/outage-bot.posts)" = 1
'
finish

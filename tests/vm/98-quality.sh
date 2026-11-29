#!/usr/bin/env bash
# R97b: the guest loses its RAM record. The stand-in keeps the mask on the other side of the UART.
# shellcheck disable=SC1091,SC2016,SC2119,SC2329 # guest variables; callbacks use optional arguments
# shellcheck source=lib.sh
. "$(dirname "$0")/lib.sh"

wait_modem() {
    vm_wait_for 'test -f /var/run/lw-modem-mode.done' 300
}

wait_quality_gate() {
    wait_modem &&
        vm_wait_for 'read -r up _ </proc/uptime; test "${up%.*}" -ge 300' 330
}

# R97b: UART boundaries distinguish an orderly stop write from the next R11 attempt.
install_boundaries() {
    vm_sh "$(cat <<'GUEST'
set -e
cat >/etc/init.d/lw-vm-quality-boundary <<'INIT'
#!/bin/sh /etc/rc.common
START=13
STOP=09

start() {
    . /usr/lib/lw/common.sh
    lw_at 5 AT+LWVMBOOT >/dev/null || :
}

stop() {
    [ -f /var/run/bench-mode.done ] || return 0
    read -r up _ </proc/uptime
    [ "${up%.*}" -ge 300 ] || return 1
    kill -0 "$(cat /var/run/lw-quality.pid)" || return 1
    [ -f /var/run/lw-quality/record ] || return 1
    if [ -f /var/run/bench-hold ]; then
        mkdir -p /var/run/lw-family || return 1
        echo "$((${up%.*} + 60))" >/var/run/lw-family/negotiating
    fi
    . /usr/lib/lw/common.sh
    lw_at 5 AT+LWVMSHUTDOWN >/dev/null || :
    mv /var/run/bench-mode.done /var/run/lw-modem-mode.done
}
INIT
chmod +x /etc/init.d/lw-vm-quality-boundary
/etc/init.d/lw-vm-quality-boundary enable
sync
GUEST
)"
}

# This bench starts at a committed, checked exclusion. Ping detection is exercised in the rootfs.
stage_exclusion() {
    vm_sh '
        set -e
        /etc/init.d/lw-quality stop
        . /usr/lib/lw/common.sh
        . /usr/lib/lw/bands.sh
        umask 077
        mkdir -p /var/run/lw-quality
        n=0
        while ls -d /var/run/lw-quality/.worker.* >/dev/null 2>&1; do
            [ "$n" -lt 30 ] || exit 1
            sleep 1
            n=$((n + 1))
        done
        chmod 0700 /var/run/lw-quality
        read -r up _ </proc/uptime
        t=${up%.*}
        lw_bands_lock 2
        printf "%s 80004 80000 41/60001 3 held 1 %s 0 0 - 0 %s 2 42/61001 0 - -\n" \
            "$t" "$((t+2700))" "$t" >/var/run/lw-quality/record
        lw_bands_set 80000 10
        lw_bands_unlock
    '
}

wait_worker() {
    vm_wait_for 'ls -d /var/run/lw-quality/.worker.* >/dev/null 2>&1' 15
}

pause_recovery() {
    vm_sh '
        set -e
        mv /var/run/lw-modem-mode.done /var/run/bench-mode.done
        /etc/init.d/lw-quality start
    '
    wait_worker
}

prepare_orderly_reboot() {
    wait_quality_gate && stage_exclusion && pause_recovery || return 1
    if [ "$1" = held ]; then vm_sh 'touch /var/run/bench-hold'; fi
}

mask_reads_since() {
    awk -F '\t' -v n="$1" '
        NR>n && $2=="AT+ZNLOCKBAND?" {seen=1}
        END {exit !seen}' "$RUN/modem/at.log"
}

band_writes_since() {
    local since=$1 want=$2
    awk -F '\t' -v since="$since" -v want="$want" '
        NR>since && $2=="AT+ZNLOCKBAND=1,0," want ",0" { n++ }
        END { print n+0 }' "$RUN/modem/at.log"
}

orderly_writes() {
    local since=$1 stop_writes=$2 boot_writes=$3
    awk -F '\t' -v since="$since" -v stop_writes="$stop_writes" -v boot_writes="$boot_writes" '
        NR<=since { next }
        $2=="AT+LWVMSHUTDOWN" { if (boots) exit 1; shutdown++; phase="stop"; next }
        $2=="AT+LWVMBOOT" { if (!shutdown) exit 1; boots++; phase="boot"; next }
        $2=="AT+CPMS=\"ME\",\"ME\",\"ME\"" && phase=="boot" { r11=1 }
        $2=="AT+ZNLOCKBAND=1,0,80004,0" {
            if (phase=="stop") stopped++
            else if (phase=="boot" && r11) restored++
            else unexpected++
        }
        END {
            printf "AT boundaries: shutdown=%d boot=%d, baseline writes: stop=%d R11=%d other=%d\n",
                shutdown, boots, stopped, restored, unexpected
            exit !(shutdown==1 && boots==1 && r11 && stopped==stop_writes &&
                restored==boot_writes && !unexpected)
        }' "$RUN/modem/at.log"
}

restored_by_boot() {
    local seen=$1
    check "R11 completed after boot" wait_modem
    check "boot wrote baseline once" test "$(band_writes_since "$seen" 80004)" -eq 1
    check "boot never wrote a candidate" test "$(band_writes_since "$seen" 80000)" -eq 0
    check "baseline is stored in the modem" test "$(modem_get lte_mask)" = '"80004"'
    gcheck "the RAM record did not survive" 'test ! -e /var/run/lw-quality/record'
}

vm_init
modem_start '{"lte_mask": "80004"}'
vm_start
must "initial guest LAN boots" vm_wait_ready
must "configure a made-up band list and enable auto" vm_sh '
    set -e
    uci set lonewrt.modem.bands=3,20
    uci set lonewrt.modem.quality=auto
    uci set lonewrt.modem.quality_skip=3
    uci commit lonewrt
    sync
'
must "install the VM-only AT boundaries" install_boundaries
must "initial modem completed" wait_modem
must "stage exclusion for a power cut" stage_exclusion
must "the worker is live with the recorded exclusion" pause_recovery
seen=$(wc -l <"$RUN/modem/at.log")
must "power cut with the candidate stored" vm_py kill --run "$RUN"
vm_start
must "LAN returns after the power cut" vm_wait_ready
restored_by_boot "$seen"

must "stage a live exclusion with a shutdown negotiation mark" prepare_orderly_reboot held
seen=$(wc -l <"$RUN/modem/at.log")
must "orderly restart with candidate" vm_reboot
restored_by_boot "$seen"
check "AT log attributes the baseline write to R11" orderly_writes "$seen" 0 1

must "stage a live exclusion with no mask write guard at shutdown" prepare_orderly_reboot restore
seen=$(wc -l <"$RUN/modem/at.log")
must "orderly restart with available modem" vm_reboot
check "R11 completed with baseline already set" wait_modem
check "AT log attributes the baseline write to shutdown" orderly_writes "$seen" 1 0
check "the baseline remains stored" test "$(modem_get lte_mask)" = '"80004"'
gcheck "the RAM record did not survive" 'test ! -e /var/run/lw-quality/record'

must "stage candidate for a boot whose mask reads are unknown" stage_exclusion
printf '%s\n' '{"overrides":{"AT+ZNLOCKBAND?":"ERROR"}}' >"$RUN/modem/ctl.json"
seen=$(wc -l <"$RUN/modem/at.log")
must "restart with unreadable mask" vm_reboot
must "R11 gave up" vm_wait_for 'logread -e lw-modem-mode | grep -q "after 3 attempts"' 300
must "quality can now make its first unknown read" wait_quality_gate
unknown_reads=$(wc -l <"$RUN/modem/at.log")
for (( end=SECONDS+135; SECONDS<end; )); do
    if mask_reads_since "$unknown_reads"; then break; fi
    sleep 2
done
check "quality repeated a mask read after startup finished" mask_reads_since "$unknown_reads"
gcheck "unknown is never a foreign mask" '! logread -e lw-quality | grep -q "mask set elsewhere"'
printf '%s\n' '{}' >"$RUN/modem/ctl.json"
check "the known other mask stops exclusions" \
    vm_wait_for 'logread -e lw-quality | grep -q "mask set elsewhere"' 90
check "no baseline write after R11 gave up" test "$(band_writes_since "$seen" 80004)" -eq 0
check "no candidate write after R11 gave up" test "$(band_writes_since "$seen" 80000)" -eq 0
check "the other mask is still stored" test "$(modem_get lte_mask)" = '"80000"'
finish

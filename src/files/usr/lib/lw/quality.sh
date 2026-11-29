# LTE quality measurements and simulated exclusions, sourced by lw-quality (R93 to R98).
# shellcheck shell=sh disable=SC3043,SC2154
Q_DIR=${LW_QUALITY_RUN:-/var/run/lw-quality}
Q_STATS=${LW_QUALITY_STATS:-/sys/class/net}
# Terms: echoes start at 0, 1, and 2 s with 2 s each. Include watchdog and launch slack.
Q_ROUND_BUDGET_CS=420

quality_bands() {
    printf '%s\n' "$1" | awk -F, '
        NR != 1 || !/^[0-9]+(,[0-9]+)*$/ { exit 1 }
        {
            for (i=1; i<=NF; i++) {
                if ($i < 1 || $i > 64) exit 1
                if (!seen[$i+0]++) printf "%s%d", sep, $i
                sep=" "
            }
        }'
}

quality_reject() {
    lw_log lw-quality "invalid lonewrt.modem.$1"
    return 1
}

quality_skip() {
    local skip
    skip=$(uci -q get lonewrt.modem.quality_skip) || skip=
    Q_SKIP=
    [ -n "$skip" ] || return 0
    Q_SKIP=$(quality_bands "$skip") || return 1
    for skip in $Q_SKIP; do
        case " $1 " in *" $skip "*) ;; *) return 1 ;; esac
    done
}

quality_settings() {
    local bands
    Q_MODE=$(uci -q get lonewrt.modem.quality) || Q_MODE=off
    case $Q_MODE in
        off | observe | auto) ;;
        *) quality_reject quality; return 1 ;;
    esac
    bands=$(uci -q get lonewrt.modem.bands) || bands=
    bands=$(quality_bands "$bands") || bands=
    quality_skip "$bands" || { quality_reject quality_skip; return 1; }
    case $Q_MODE in
        off) return 1 ;;
        auto)
            [ -n "$Q_SKIP" ] || { quality_reject quality_skip; return 1; }
            case $bands in *' '*) ;; *) quality_reject quality; return 1 ;; esac
            ;;
    esac
    Q_BASE=
    [ -z "$bands" ] || Q_BASE=$(lw_bands_mask "$(printf '%s' "$bands" | tr ' ' ',')")
}

# shellcheck disable=SC2034  # Q_NOW_UP is used by quality-auto.sh.
quality_now() {
    local stamp
    read -r stamp _ <"$LW_UPTIME_FILE" || return 1
    Q_NOW=${stamp%%.*}
    case $Q_NOW in '' | *[!0-9]*) return 1 ;; esac
    Q_NOW_UP=$Q_NOW
    # R95f: a whole-second deadline must not expire before the actual interval.
    case ${stamp#*.} in [1-9][0-9] | 0[1-9]) Q_NOW_UP=$((Q_NOW + 1)) ;; esac
}

quality_wait() {
    quality_now || return 1
    if [ "$Q_NOW" -lt "$1" ]; then
        sleep "$(($1 - Q_NOW))" &
        Q_SLEEP=$!
        wait "$Q_SLEEP" || { Q_SLEEP=; return 1; }
        Q_SLEEP=
    fi
    [ "$Q_STOP" = no ] && quality_now && [ "$Q_NOW" -ge "$1" ]
}

# R95g: only a completed startup check may release the quality gate.
quality_at_ready() {
    [ "$Q_NOW" -ge 300 ] && quality_file /var/run/lw-modem-mode.done
}

quality_lte() {
    [ "$(uci -q get network.wwan.modes)" = lte ]
}

quality_ready() {
    quality_at_ready && quality_lte
}

# R49h: the parent's uptime identifies its session even on an IPv6-only call.
quality_birth() {
    local elapsed
    [ "$(_lw_pj "$_lw_sw" '@.up')" = true ] || return 1
    elapsed=$(_lw_pj "$_lw_sw" '@.uptime')
    case $elapsed in '' | *[!0-9]*) return 1 ;; esac
    [ "$elapsed" -le "$LW_P_READ" ] || return 1
    Q_BIRTH=$((LW_P_READ - elapsed))
}

quality_session() {
    local native_status
    lw_probe_session "${1:-}"
    quality_birth || return 1
    Q_PARENT=$(_lw_pdev "$_lw_sw")
    if [ "$LW_P_HAS4" = 1 ]; then
        Q_FAMILY=4 Q_DEVICE=$LW_P_DEV4
        if [ "$LW_P_HAS6" = 0 ]; then
            # Terms: on an IPv4-only session the lease can name the native device.
            native_status=$_lw_sw
            if [ "$(_lw_pj "$_lw_s4" '@.up')" = true ]; then native_status=$_lw_s4; fi
            Q_DEVICE=$(_lw_pdev "$native_status")
        fi
    else
        Q_FAMILY=6 Q_DEVICE=$LW_P_DEV6
    fi
    [ -n "$Q_DEVICE" ]
}

quality_same_path() {
    local delta
    delta=$((Q_BIRTH - $1))
    [ "$delta" -ge -6 ] && [ "$delta" -le 6 ] &&
        [ "$Q_FAMILY/$Q_DEVICE/$Q_PARENT" = "$2" ]
}

quality_counters() {
    local dir="$Q_STATS/$Q_PARENT/statistics" rx tx
    Q_RX='' Q_TX=''
    { read -r rx <"$dir/rx_bytes" && read -r tx <"$dir/tx_bytes"; } 2>/dev/null || return 1
    case $rx in '' | *[!0-9]* | 0?*) return 1 ;; esac
    case $tx in '' | *[!0-9]* | 0?*) return 1 ;; esac
    [ "${#rx}" -lt 19 ] && [ "${#tx}" -lt 19 ] || return 1
    Q_RX=$rx Q_TX=$tx
}

# R94: a reset or unavailable counter cannot support a slow verdict.
quality_traffic() {
    Q_TRAFFIC=unknown Q_RATE='rx=- tx=-' Q_QUIET_INTERVAL=no
    quality_counters && [ -n "$1" ] && [ -n "$2" ] && [ "$3" -gt 0 ] || return 0
    [ "$Q_RX" -ge "$1" ] && [ "$Q_TX" -ge "$2" ] || return 0
    local rx=$(((Q_RX - $1) / $3)) tx=$(((Q_TX - $2) / $3))
    Q_RATE="rx=$rx tx=$tx"
    Q_TRAFFIC=idle
    if [ "$((Q_RX - $1))" -lt "$((4000 * $3))" ] &&
        [ "$((Q_TX - $2))" -lt "$((4000 * $3))" ]; then
        Q_QUIET_INTERVAL=yes
    fi
    if [ "$((Q_RX - $1))" -gt "$((1000000 * $3))" ] ||
        [ "$((Q_TX - $2))" -gt "$((250000 * $3))" ]; then
        Q_TRAFFIC=busy
    fi
}

# Terms: a single-echo call gives BusyBox the full receive window even after earlier replies.
quality_echo() {
    local rc=0
    timeout -s KILL 2.1 ping "-$Q_FAMILY" -c 1 -W 2 -I "$Q_DEVICE" "$1" 2>/dev/null || rc=$?
    [ "$rc" -le 1 ] || printf '\nprobe error\n'
}

quality_address() {
    awk '
        function finish_echo() {
            if (summaries != 1 || received != count) invalid=1
            if (count && rtt+0 <= 2000) {
                on_time++
                total+=rtt
            }
        }
        FNR==1 {
            if (calls++) finish_echo()
            summaries=received=count=rtt=0
        }
        /^1 packets transmitted, [01] packets received,/ { received=$4; summaries++ }
        /^[0-9]+ bytes from .*: seq=0 ttl=[0-9]+ time=[0-9]+([.][0-9]+)? ms$/ && !count {
            rtt=$(NF-1)
            sub(/^time=/, "", rtt)
            count=1
        }
        /^probe error$/ { invalid=1 }
        END {
            finish_echo()
            if (invalid || calls!=3) exit 1
            if (!on_time) { print "-/100 silent"; exit }
            ms=total/on_time
            kind=(on_time < 3 || ms > 150 ? "degraded" : (ms <= 100 ? "clean" : "mixed"))
            average=sprintf("%.3f", ms)
            sub(/0+$/, "", average)
            sub(/[.]$/, "", average)
            printf "%s/%d %s\n", average, int((3-on_time)*100/3), kind
        }' "$Q_SCRATCH/ping-$1"[123]
}

quality_pings() {
    local hosts echo task first second
    if [ "$Q_FAMILY" = 4 ]; then hosts=$LW_P_HOSTS4; else hosts=$LW_P_HOSTS6; fi
    Q_EVIDENCE='a=-/- b=-/-' Q_RESULT=incomplete
    set --
    for echo in 1 2 3; do
        if [ -n "${Q_SLOT_END:-}" ]; then
            quality_time_left "$Q_SLOT_END" && [ "$Q_LEFT_CS" -ge 211 ] || { echo=0; break; }
        fi
        [ "$Q_STOP" = no ] || { echo=0; break; }
        quality_echo "${hosts%% *}" >"$Q_SCRATCH/ping-a$echo" &
        set -- "$@" "$!"
        quality_echo "${hosts#* }" >"$Q_SCRATCH/ping-b$echo" &
        set -- "$@" "$!"
        [ "$echo" = 3 ] || sleep 01 || break
    done
    for task do wait "$task" || :; done
    [ "$echo" = 3 ] || return 1
    first=$(quality_address a) || first=
    second=$(quality_address b) || second=
    local a="${first% *}" b="${second% *}"
    Q_EVIDENCE="a=${a:--/-} b=${b:--/-}"
    [ -n "$first" ] && [ -n "$second" ] || return 1
    case "${first#* } ${second#* }" in
        'silent silent') Q_RESULT=silent ;;
        'degraded degraded') Q_RESULT=slow ;;
        'clean clean') Q_RESULT=clean ;;
        *) Q_RESULT=mixed ;;
    esac
}

quality_time_left() {
    local stamp seconds fraction
    read -r stamp _ <"$LW_UPTIME_FILE" || return 1
    seconds=${stamp%.*} fraction=${stamp#*.}
    case $seconds in '' | *[!0-9]*) return 1 ;; esac
    case $fraction in [0-9][0-9]) ;; *) return 1 ;; esac
    Q_LEFT_CS=$((($1 - seconds) * 100 - ${fraction#0}))
}

# R94: uptime reports centiseconds. Round the remaining budget down by one tick.
quality_at_budget() {
    quality_time_left "$1" || return 1
    local remaining=$((Q_LEFT_CS - 1))
    [ "$remaining" -gt 0 ] || return 1
    if [ "$remaining" -gt 400 ]; then remaining=400; fi
    Q_BUDGET=$(printf '%d.%02d' "$((remaining / 100))" "$((remaining % 100))")
}

quality_cell() {
    local reply
    quality_at_budget "$1" || return 1
    reply=$(lw_at "$Q_BUDGET" 'AT+ZCELLINFO?' 7>&-) || return 1
    printf '%s\n' "$reply" | awk '
        /^\+ZCELLINFO:/ { count++ }
        /^\+ZCELLINFO: *[0-9]+, *[0-9]+, *LTE B[0-9]+, *[0-9]+$/ {
            sub(/^\+ZCELLINFO: */, "")
            gsub(/, */, ",")
            split($0, c, ",")
            band=substr(c[3],6)+0
            if (band>=1 && band<=64)
                cell=(c[2]+0) "/" (c[4]+0) " " band
        }
        END { if (count != 1 || !length(cell)) exit 1; print cell }'
}

quality_registered() {
    local reply
    quality_at_budget "$1" || return 1
    reply=$(lw_at "$Q_BUDGET" 'AT+CEREG?' 7>&-) || return 1
    printf '%s\n' "$reply" | grep -qE '^\+CEREG: *[0-9]+, *(1|5)(,|$)'
}

quality_file() {
    [ -f "$1" ] && [ ! -L "$1" ]
}

quality_save() {
    cat >"$Q_SCRATCH/state" && mv -fT "$Q_SCRATCH/state" "$1"
}

# R95g: simulation state survives a worker restart. An invalid ledger is absent as a whole.
quality_ledger() {
    Q_LEDGER=
    quality_file "$Q_EXCLUSIONS" || return 0
    Q_LEDGER=$(awk -v now="$Q_NOW" '
        BEGIN { duration[1]=2700; duration[2]=7200; duration[3]=21600 }
        NF!=4 || $1 !~ /^[1-9][0-9]*$/ || $2 !~ /^[1-9][0-9]*$/ ||
            $3 !~ /^[0-9]+\/[0-9]+$/ || $4 !~ /^[1-3]$/ ||
            $1+0>now || (NR>1 && $1+0>=previous) || $2-$1!=duration[$4] { exit 1 }
        { previous=$1+0; print }
        ' "$Q_EXCLUSIONS") || Q_LEDGER=
}

quality_record_simulation() {
    local cell="$1" tier duration
    tier=$(printf '%s\n' "$Q_LEDGER" | awk -v cell="$cell" -v now="$Q_NOW" '
        $3==cell { if (now-$2 <= 43200) tier=($4<3 ? $4+1 : 3); exit }
        END { print tier ? tier : 1 }')
    case $tier in 1) duration=2700 ;; 2) duration=7200 ;; 3) duration=21600 ;; esac
    # R95b/R95e: retain the latest row for 64 distinct cells and every start in the last day.
    {
        printf '%s %s %s %s\n' "$Q_NOW" "$((Q_NOW + duration))" "$cell" "$tier"
        printf '%s\n' "$Q_LEDGER"
    } | awk -v now="$Q_NOW" '
        NF==4 {
            first=!seen[$3]++
            if (first) cells++
            if ((first && cells<=64) || now-$1<86400) print
        }' | quality_save "$Q_EXCLUSIONS" || return 1
    lw_log lw-quality "would leave cell $cell B$2 family=$Q_FAMILY $Q_SAMPLES length=$duration"
}

quality_note() {
    local cell="$1" notes
    notes=
    if quality_file "$Q_NOTES"; then
        notes=$(awk -v now="$Q_NOW" '
            NF!=2 || $1 !~ /^[1-9][0-9]*$/ || $1+0>now ||
                $2 !~ /^[0-9]+\/[0-9]+$/ { exit 1 }
            now-$1<3600 { print }' "$Q_NOTES") || notes=
    fi
    if printf '%s\n' "$notes" | awk -v cell="$cell" '$2==cell { found=1 } END { exit !found }'; then
        return 0
    fi
    {
        printf '%s %s\n' "$Q_NOW" "$cell"
        if [ -n "$notes" ]; then printf '%s\n' "$notes"; fi
    } | quality_save "$Q_NOTES" || return 1
    lw_log lw-quality "slow cell $cell B$2, $3"
}

quality_marks_clear() {
    ! lw_negotiation_deadline "$LW_FAMILY_DIR/negotiating" "$Q_NOW" >/dev/null &&
        ! lw_v4_reserved
}

quality_foreign() {
    quality_file "$Q_FOREIGN" || return 1
    [ "$(cat "$Q_FOREIGN")" = stopped ]
}

quality_mask_check() {
    quality_at_budget "$1" && lw_bands_read "$Q_BUDGET" || return 1
    [ "$LW_BANDS_NOW" != "$Q_BASE" ] || return 0
    quality_foreign_mask "$LW_BANDS_NOW"
    return 1
}

quality_simulation_wait() {
    local end
    quality_ledger
    [ -n "$Q_LEDGER" ] || return 0
    read -r _ end _ <<EOT
$(printf '%s\n' "$Q_LEDGER" | head -n 1)
EOT
    if [ "$Q_NOW" -lt "$end" ]; then
        Q_REASON='simulated exclusion active'
        return 1
    fi
    if [ "$Q_NOW" -lt "$((end + 300))" ]; then
        Q_REASON='wait after exclusion'
        return 1
    fi
    if printf '%s\n' "$Q_LEDGER" | awk -v now="$Q_NOW" '
        NF==4 && now-$1<86400 { count++ } END { exit !(count>=12) }'; then
        Q_REASON='daily limit'
        return 1
    fi
}

quality_eligible() {
    local band="$1"
    Q_REASON='no baseline mask'
    [ -n "$Q_BASE" ] || return 1
    Q_REASON='band outside skip list'
    case " $Q_SKIP " in *" $band "*) ;; *) return 1 ;; esac
    Q_REASON='no candidate mask'
    lw_bands_without "$Q_BASE" "$band" >/dev/null || return 1
    Q_REASON='wait after boot'
    [ "$Q_NOW" -ge 600 ] || return 1
    Q_REASON='foreign mask blocks exclusions'
    ! quality_foreign || return 1
    if [ "$Q_MODE" = auto ]; then quality_auto_eligible; else quality_simulation_wait; fi
}

quality_fresh() {
    quality_now && [ "$Q_NOW" -lt "$3" ] && quality_ready &&
        quality_session "$3" && quality_same_path "$1" "$2" &&
        quality_now && [ "$Q_NOW" -lt "$3" ] && quality_marks_clear
}

# R95: keep the verdict only while it still describes the same cell and session.
quality_preflight() {
    local actual
    Q_REASON='serving cell changed or unreadable'
    actual=$(quality_cell "$5") || return 1
    if [ "$actual" != "$1 $2" ]; then
        quality_history "$actual" unknown
        return 1
    fi
    Q_REASON='modem not registered'
    quality_registered "$5" || return 1
    Q_REASON='mask does not read as baseline'
    quality_mask_check "$5" || return 1
    Q_REASON='session changing or verdict expired'
    quality_fresh "$3" "$4" "$5"
}

quality_check_verdict() {
    local rc=0
    Q_REASON='session changing or verdict expired'
    quality_fresh "$3" "$4" "$5" || return 1
    Q_REASON='band mask lock busy'
    lw_bands_lock 0 || return 1
    quality_preflight "$@" || rc=$?
    lw_bands_unlock
    return "$rc"
}

quality_consider() {
    quality_now || return 0
    if quality_monitoring; then
        quality_locked_due slow
        return
    fi
    if [ "$Q_MODE" = auto ]; then
        quality_auto_verdict "$@" && return
    elif quality_eligible "$2" && quality_check_verdict "$@"; then
        if quality_now && [ "$Q_NOW" -lt "$5" ]; then
            quality_record_simulation "$1" "$2"
            return
        fi
    fi
    if [ -n "$Q_REASON" ] && quality_now; then quality_note "$1" "$2" "$Q_REASON"; fi
}

# Terms: three consecutive 10 s intervals are needed to call the link quiet.
quality_track_quiet() {
    [ "$Q_BURST_QUIET" = yes ] || return 0
    local elapsed=$((Q_NOW - Q_QUIET_AT))
    quality_traffic "$Q_QUIET_RX" "$Q_QUIET_TX" "$elapsed"
    Q_QUIET_RX=$Q_RX Q_QUIET_TX=$Q_TX Q_QUIET_AT=$Q_NOW
    if [ "$elapsed" != 10 ] || [ "$Q_QUIET_INTERVAL" != yes ]; then Q_BURST_QUIET=no; fi
}

quality_slot() {
    local start="$1" end=$(($1 + 10)) cell probes_ok=1
    quality_wait "$start" && [ "$Q_NOW" -lt "$end" ] && quality_ready || return 1
    if quality_monitoring; then quality_held_status || return 1; fi
    quality_track_quiet
    local Q_SLOT_END="$end"
    quality_time_left "$end" && [ "$Q_LEFT_CS" -ge "$Q_ROUND_BUDGET_CS" ] || return 1
    quality_pings || probes_ok=0
    quality_now || return 1
    Q_LAST_PING_AT=$Q_NOW
    cell=$(quality_cell "$end") || return 1
    quality_now && [ "$Q_NOW" -lt "$end" ] || return 1
    if ! quality_session "$end" || ! quality_same_path "$2" "$3"; then
        Q_HISTORY=
        return 1
    fi
    if [ "$cell" != "$4" ]; then
        quality_history "$cell" unknown
        return 1
    fi
    [ "$probes_ok" = 1 ] && quality_now && [ "$Q_NOW" -lt "$end" ]
}

quality_burst() {
    local start="$1" cell="$2" birth="$Q_BIRTH" path="$Q_FAMILY/$Q_DEVICE/$Q_PARENT"
    local offset slow=0 valid=1 rx="$Q_RX" tx="$Q_TX"
    Q_SAMPLES="minute[$Q_EVIDENCE $Q_RATE]"
    Q_BURST_QUIET=yes Q_QUIET_RX=$rx Q_QUIET_TX=$tx Q_QUIET_AT=$start
    local with_record="$R_STEP/$R_WHY/$Q_HELD_PENDING"
    for offset in 10 20 30; do
        [ "$R_STEP/$R_WHY/$Q_HELD_PENDING" = "$with_record" ] && [ "$Q_STOP" = no ] || return 0
        if quality_slot "$((start + offset))" "$birth" "$path" "$cell"; then
            case $Q_RESULT in slow) slow=$((slow + 1)) ;; silent) valid=0 ;; esac
            Q_SAMPLES="$Q_SAMPLES slot${offset}[$Q_EVIDENCE]"
        else
            valid=0
        fi
    done
    [ "$R_STEP/$R_WHY/$Q_HELD_PENDING" = "$with_record" ] && [ "$valid" = 1 ] || return 0
    quality_wait "$((start + 40))" || return 0
    if quality_monitoring; then quality_held_status || return 0; fi
    quality_traffic "$rx" "$tx" "$((Q_NOW - start))"
    [ "$Q_TRAFFIC" = idle ] || return 0
    Q_SAMPLES="$Q_SAMPLES burst[$Q_RATE quiet=$Q_BURST_QUIET]"
    case $slow:$Q_HISTORY in
        [23]:* | 1:*s*s*s*) ;;
        *) return 0 ;;
    esac
    local id="${cell% *}" band="${cell#* }"
    quality_consider "$id" "$band" "$birth" "$path" "$((Q_LAST_PING_AT + 10))"
}

quality_rounds_init() {
    Q_LINES=0
    quality_file "$Q_ROUNDS" || return 0
    local lines
    if lines=$(awk '
        BEGIN {
            number="(0|[1-9][0-9]*)"
            identity="^" number "/" number "$"
            address="(-/(-|100)|" number "([.][0-9]{1,3})?/(0|33|66))$"
            traffic="(-|" number ")$"
        }
        NF!=9 || $1 !~ ("^" number "$") || ($2!="-" && $2 !~ identity) ||
        ($2=="-" ? $3!="B-" : ($3 !~ /^B[1-9][0-9]?$/ || substr($3,2)+0>64)) ||
        $4 !~ /^family=[46]$/ || $5 !~ ("^a=" address) || $6 !~ ("^b=" address) ||
        $7 !~ ("^rx=" traffic) || $8 !~ ("^tx=" traffic) ||
        $9 !~ /^(clean|slow|silent|mixed|incomplete|unreadable|busy|unknown)$/ { exit 1 }
        END { print NR }' "$Q_ROUNDS"); then
        Q_LINES=$lines
        chmod 0600 "$Q_ROUNDS"
    fi
}

quality_round_log() {
    local line="$1 $2 B$3 family=$Q_FAMILY $Q_EVIDENCE $Q_RATE $4"
    case $Q_LINES in
        0) printf '%s\n' "$line" | quality_save "$Q_ROUNDS" ;;
        *)
            # R98c: one tail and atomic replace on tmpfs keeps exactly the newest 1 440 rows.
            if [ "$Q_LINES" -ge 1440 ]; then
                { tail -n 1439 "$Q_ROUNDS"; printf '%s\n' "$line"; } | quality_save "$Q_ROUNDS"
            else
                printf '%s\n' "$line" >>"$Q_ROUNDS"
            fi
            ;;
    esac || return 1
    [ "$Q_LINES" -ge 1440 ] || Q_LINES=$((Q_LINES + 1))
}

quality_history() {
    if [ "$1" != "$Q_HISTORY_CELL" ]; then
        Q_HISTORY='' Q_HISTORY_CELL=$1
    fi
    case $2 in
        slow) Q_HISTORY=s$Q_HISTORY ;;
        clean | mixed) Q_HISTORY=n$Q_HISTORY ;;
    esac
    case $Q_HISTORY in ??????*) Q_HISTORY=${Q_HISTORY%"${Q_HISTORY#?????}"} ;; esac
}

quality_minute() {
    local start cell class path
    if ! quality_ready || ! quality_session; then
        Q_PREV_RX='' Q_HISTORY=''
        return 0
    fi
    quality_now || return 0
    start=$Q_NOW
    path=$Q_FAMILY/$Q_DEVICE/$Q_PARENT
    if ! quality_same_path "$Q_PREV_BIRTH" "$Q_PREV_PATH"; then
        Q_PREV_RX='' Q_HISTORY=''
        Q_PREV_BIRTH=$Q_BIRTH Q_PREV_PATH=$path
    fi
    quality_traffic "$Q_PREV_RX" "$Q_PREV_TX" "$((start - Q_PREV_AT))"
    Q_PREV_RX=$Q_RX Q_PREV_TX=$Q_TX Q_PREV_AT=$start
    quality_pings || :
    [ "$Q_STOP" = no ] || return 0
    class=$Q_RESULT
    cell=$(quality_cell "$((start + 10))") || cell='- -'
    if [ "$cell" = '- -' ]; then
        class=unreadable
    elif [ "$Q_TRAFFIC" != idle ]; then
        class=$Q_TRAFFIC
    fi
    quality_round_log "$start" "${cell% *}" "${cell#* }" "$class" || :
    [ "$cell" = '- -' ] || quality_history "$cell" "$class"
    if quality_monitoring; then quality_held_round || return 0; fi
    [ "$class" != slow ] || quality_burst "$start" "$cell"
}

# R97a: a known mask is required before rounds even after the modem startup check gave up.
quality_boot_mask() {
    [ -n "$Q_BASE" ] || return 0
    quality_at_ready && quality_lte && lw_bands_lock 0 || return 1
    local rc=0
    if lw_bands_read 10; then
        [ "$LW_BANDS_NOW" = "$Q_BASE" ] || quality_foreign_mask "$LW_BANDS_NOW"
    else
        rc=1
    fi
    lw_bands_unlock
    return "$rc"
}

quality_signal() {
    Q_STOP=yes
    [ -z "$Q_SLEEP" ] || kill "$Q_SLEEP" 2>/dev/null || :
}

quality_pass() {
    Q_NEXT=$((Q_NOW + 60))
    if [ -n "$R_STEP" ]; then
        local phase="$R_STEP/$R_WHY"
        if [ "$Q_RECOVER" = yes ]; then quality_recover; else quality_active_pass; fi
        # R96c: a newly due baseline gets its first attempt without a pause.
        if [ "$R_STEP" = due ] && [ "$phase" != "$R_STEP/$R_WHY" ] &&
            [ "$Q_RECOVER" = no ]; then
            quality_try_due
        fi
    elif [ "$Q_MODE" = off ]; then
        return 1
    else
        if [ "$Q_BOOT_MASK" = pending ]; then
            quality_boot_mask || return 0
            Q_BOOT_MASK=known
        fi
        quality_minute
        [ -z "$R_STEP" ] || Q_NEXT=$Q_NOW
    fi
    return 0
}

quality_run() {
    umask 077
    { mkdir -p "$Q_DIR" && lw_state_dir_ok "$Q_DIR" && chmod 0700 "$Q_DIR"; } 2>/dev/null ||
        return 0
    Q_SCRATCH=$(mktemp -d "$Q_DIR/.worker.XXXXXX") || return 0
    trap 'rm -f "$Q_SCRATCH"/ping-[ab][123] "$Q_SCRATCH/state"; rmdir "$Q_SCRATCH"' EXIT
    Q_STOP=no Q_SLEEP=
    trap quality_signal TERM INT
    Q_ROUNDS=$Q_DIR/rounds
    Q_EXCLUSIONS=$Q_DIR/observe-exclusions
    Q_NOTES=$Q_DIR/slow-notes
    Q_FOREIGN=$Q_DIR/foreign-mask
    Q_HISTORY='' Q_HISTORY_CELL='' Q_PREV_RX='' Q_PREV_TX=''
    Q_PREV_AT=0 Q_PREV_BIRTH=0 Q_PREV_PATH=''
    Q_BOOT_MASK=pending Q_RECOVER=no Q_HELD_PENDING=''
    if quality_record_read; then Q_RECOVER=yes; else R_STEP=; fi
    quality_rounds_init
    local pass=0
    while [ "$Q_STOP" = no ] && quality_now && quality_pass; do
        pass=$((pass + 1))
        [ "$pass" != "${LW_QUALITY_PASSES:-0}" ] || break
        [ "$Q_STOP" = no ] || break
        if [ -z "$R_STEP" ] && [ "$Q_RECOVER" = yes ]; then
            Q_RECOVER=no
            if [ "$Q_MODE" = off ]; then break; fi
            continue
        fi
        quality_wait "$Q_NEXT" || break
    done
    if [ "$Q_STOP" = yes ]; then quality_stop; fi
    if [ "$Q_MODE" = off ] && [ -z "$R_STEP" ]; then
        # R93c: a recovery-only instance has no work after its record ends.
        ubus -t 2 call service delete '{"name":"lw-quality","instance":"worker"}' >/dev/null
    fi
}

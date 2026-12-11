# The reversible exclusion, sourced by lw-quality (R95 to R97).
# shellcheck shell=sh disable=SC3043,SC2154,SC2034,SC2153

quality_record_read() {
    local row candidate
    lw_state_dir_ok "$Q_DIR" && quality_file "$Q_DIR/record" || return 1
    row=$(awk '
        function number(s) { return s ~ /^(0|[1-9][0-9]*)$/ && length(s)<=9 }
        function mask(s) { return s ~ /^[1-9A-F][0-9A-F]*$/ && length(s)<=16 }
        function cell(s) { return s ~ /^[0-9]+\/[0-9]+$/ }
        NR!=1 || (NF!=17 && NF!=18) || !number($1) || !$1 || !mask($2) || !mask($3) || !cell($4) ||
            !number($5) || $5<1 || $5>64 ||
            $6 !~ /^(recorded|sending|unsure|checking|held|due|ended)$/ ||
            $7 !~ /^[1-3]$/ || !number($8) || !number($9) || !number($10) ||
            ($11 !~ /^(-|refused|unknown|late|check|session|silent|slow|planned|edge)$/ &&
                $11 !~ /^(restart|stop|foreign|manual)$/) ||
            !number($12) || !number($13) || !number($14) || $14>6 ||
            ($15!="-" && !cell($15)) || $16 !~ /^[012]$/ ||
            ($17!="-" && (($17!="0" && !mask($17)) || $17==$2 || $17==$3)) ||
            ($11=="foreign" && $17=="-") ||
            ($6=="held" && !$8) || ($8 && $8<=$13) || ($6=="ended" && (!$12 || $11=="-")) ||
            ($6=="due" && $11=="-") ||
            ($6=="recorded" ? $13!=0 : (!$13 && $6 !~ /^(due|ended)$/)) ||
            ($13 && $13<$1) || ($9 && $9<$13) || ($10 && $10<$13) ||
            (NF==18 && ($9 ? $18 !~ /^(unknown|refused)$/ : $18!="-")) { exit 1 }
        # R97a: attempts from a record with no read-back field may still be in flight.
        { line=$0; if (NF==17) line=line ($9 ? " unknown" : " -") }
        END { if (NR!=1) exit 1; print line }
        ' "$Q_DIR/record") || return 1
    read -r R_ID R_BASE R_CAND R_CELL R_BAND R_STEP R_TIER R_END R_BACK R_FIRST \
        R_WHY R_DONE R_SENT R_SLOT R_CLEAN R_SILENT R_OTHER R_BACK_RESULT <<EOF_ROW
$row
EOF_ROW
    candidate=$(lw_bands_without "$R_BASE" "$R_BAND") && [ "$candidate" = "$R_CAND" ]
}

quality_record_save() {
    {
        printf '%s %s %s %s %s %s %s %s ' \
            "$R_ID" "$R_BASE" "$R_CAND" "$R_CELL" "$R_BAND" "$R_STEP" "$R_TIER" "$R_END"
        printf '%s %s %s %s %s %s %s %s %s %s\n' \
            "$R_BACK" "$R_FIRST" "$R_WHY" "$R_DONE" "$R_SENT" \
            "$R_SLOT" "$R_CLEAN" "$R_SILENT" "$R_OTHER" "$R_BACK_RESULT"
    } | quality_save "$Q_DIR/record" || exit 1
}

# R97: break at committed boundaries so the next worker encounters the same state as after a kill.
quality_checkpoint() {
    [ "${LW_QUALITY_TEST_EXIT:-}" != "$1" ] || kill -KILL "$$"
}

quality_outcomes() {
    Q_OUTCOMES='0 0 0'
    quality_file "$Q_DIR/outcomes" || return 0
    local data
    data=$(awk -v now="$Q_NOW" '
        function number(s) { return s ~ /^(0|[1-9][0-9]*)$/ && length(s)<=9 }
        NR==1 {
            if (NF!=3 || !number($1) || $1>now || !number($2) || !number($3)) exit 1
            print; next
        }
        $1=="start" && NF==2 && number($2) && $2>0 && $2<=now && !starts[$2]++ {
            if (now-$2<86400) print
            next
        }
        $1=="cell" && NF==5 && number($2) && $2>0 && $2<=now && number($3) &&
            $3>$2 && $4 ~ /^[0-9]+\/[0-9]+$/ && $5 ~ /^[1-3]$/ && !cells[$4]++ {
            print; next
        }
        { exit 1 }
        ' "$Q_DIR/outcomes") && [ -n "$data" ] && Q_OUTCOMES=$data
    return 0
}

quality_auto_eligible() {
    local until
    quality_outcomes
    read -r _ until _ <<EOF_WAIT
$Q_OUTCOMES
EOF_WAIT
    Q_REASON='wait after exclusion'
    [ "$Q_NOW" -ge "$until" ] || return 1
    Q_REASON='daily limit'
    ! printf '%s\n' "$Q_OUTCOMES" | awk '$1=="start" {n++} END {exit !(n>=12)}'
}

quality_duration() {
    case $1 in 1) Q_DURATION=2700 ;; 2) Q_DURATION=7200 ;; 3) Q_DURATION=21600 ;; esac
}

quality_tier() {
    R_TIER=$(printf '%s\n' "$Q_OUTCOMES" | awk -v cell="$1" -v now="$Q_NOW" '
        $1=="cell" && $4==cell && now-$3<=43200 { tier=($5<3 ? $5+1 : 3) }
        END { print tier ? tier : 1 }')
    quality_duration "$R_TIER"
}

# R97g: replace the waits, counts and remembered cells together, keyed by the record's start.
quality_store_outcome() {
    [ "${Q_STORED_ID:-}" != "$R_ID" ] || return 0
    local id wait failed delay cell=''
    quality_outcomes
    read -r id wait failed <<EOF_OUTCOME
$Q_OUTCOMES
EOF_OUTCOME
    if [ "$id" = "$R_ID" ]; then Q_STORED_ID=$R_ID; return 0; fi
    delay=10800
    if [ "$R_END" = 0 ]; then
        failed=$((failed + 1))
        [ "$failed" -lt 2 ] || delay=86400
    else
        failed=0
        case $R_WHY in
            planned) delay=300; cell="cell $R_ID $R_END $R_CELL $R_TIER" ;;
            edge | session | silent) delay=21600 ;;
        esac
    fi
    delay=$((R_DONE + delay))
    [ "$wait" -ge "$delay" ] || wait=$delay
    quality_checkpoint before-outcome
    {
        printf '%s %s %s\nstart %s\n' "$R_ID" "$wait" "$failed" "$R_ID"
        [ -z "$cell" ] || printf '%s\n' "$cell"
        printf '%s\n' "$Q_OUTCOMES" | awk -v replaced="${cell:+$R_CELL}" -v n="${cell:+1}" '
            $1=="start" { print }
            $1=="cell" && $4!=replaced && n<64 { n++; print }'
    } | quality_save "$Q_DIR/outcomes" || exit 1
    Q_STORED_ID=$R_ID
    quality_checkpoint after-outcome
}

quality_end_reason() {
    case $R_WHY in
        refused) Q_END_TEXT='candidate refused' ;;
        unknown) Q_END_TEXT='candidate result unknown' ;;
        late) Q_END_TEXT='late candidate' ;;
        check) Q_END_TEXT='new cell did not pass' ;;
        session) Q_END_TEXT='session lost' ;;
        silent) Q_END_TEXT='two silent rounds' ;;
        slow) Q_END_TEXT='new cell slow' ;;
        planned) Q_END_TEXT='planned end' ;;
        edge) Q_END_TEXT='EDGE fallback' ;;
        restart) Q_END_TEXT='service restarted' ;;
        stop) Q_END_TEXT='service stopped' ;;
        foreign) Q_END_TEXT='foreign mask' ;;
        manual) Q_END_TEXT='baseline put back elsewhere' ;;
    esac
}

quality_finish_record() {
    if [ "$R_STEP" != ended ]; then
        quality_now || return 1
        R_STEP=ended R_WHY=$1 R_DONE=$Q_NOW_UP
        if [ "$1" = foreign ]; then R_OTHER=$LW_BANDS_NOW; fi
        quality_record_save
    fi
    if [ "$R_WHY" = foreign ]; then quality_foreign_mask "$R_OTHER"; fi
    quality_store_outcome
    quality_end_reason
    lw_log lw-quality "exclusion ended for cell $R_CELL B$R_BAND, $Q_END_TEXT"
    rm -f "$Q_DIR/record" || exit 1
    R_STEP=
}

quality_due() {
    quality_now || return 1
    R_STEP=due R_WHY=$1 R_DONE=$Q_NOW_UP
    quality_record_save
    if [ "$R_WHY" != planned ]; then quality_store_outcome; fi
}

quality_foreign_mask() {
    if ! quality_foreign && printf 'stopped\n' | quality_save "$Q_FOREIGN"; then
        lw_log lw-quality "mask set elsewhere, exclusions stopped (mask $1)"
    fi
}

quality_check_failed() {
    quality_due "$1"
    quality_end_reason
    lw_log lw-quality "check failed for cell $R_CELL B$R_BAND, $Q_END_TEXT"
}

quality_candidate_result() {
    case $LW_BANDS_NOW in
        '') R_STEP=unsure; quality_record_save ;;
        "$R_BASE")
            if [ "$1" = 0 ]; then
                quality_finish_record refused
            else
                quality_now || return 1
                R_STEP=unsure R_FIRST=$Q_NOW_UP
                quality_record_save
            fi
            ;;
        "$R_CAND")
            if [ "$1" = 0 ]; then
                R_STEP=checking
                quality_record_save
                quality_checkpoint checking
            else
                quality_due late
            fi
            ;;
        *) quality_finish_record foreign ;;
    esac
}

quality_send_allowed() {
    # R136a: no band change goes out while a USSD walk holds the link repair; the candidate waits for
    # the next verdict
    quality_now && [ "$Q_NOW" -lt "$candidate_deadline" ] &&
        [ "$Q_STOP" = no ] && quality_marks_clear && quality_lte && ! lw_data_off && ! lw_ussd_hold
}

quality_candidate_sending() {
    quality_send_allowed || return 1
    R_STEP=recorded
    quality_record_save
    quality_checkpoint recorded
    quality_send_allowed || return 1
    R_STEP=sending R_SENT=$Q_NOW_UP
    quality_record_save
    quality_send_allowed && return 0
    R_STEP=recorded R_SENT=0
    quality_record_save
    return 1
}

# R94b: a move can change the serving cell even when the write never answers.
quality_reset_measurement() {
    Q_HISTORY='' Q_HISTORY_CELL='' Q_PREV_RX='' Q_PREV_TX=''
}

quality_send_candidate() {
    local candidate_deadline="$3" rc=0
    R_ID=$Q_NOW R_BASE=$Q_BASE R_CELL=$1 R_BAND=$2
    R_CAND=$(lw_bands_without "$R_BASE" "$R_BAND") || return 1
    R_END=0 R_BACK=0 R_FIRST=0 R_WHY=- R_DONE=0 R_SENT=0 R_SLOT=0 R_CLEAN=- R_SILENT=0 R_OTHER=-
    R_BACK_RESULT=- Q_CHECK_PENDING=
    quality_tier "$R_CELL"
    lw_bands_write "$R_CAND" 10 nowait quality_candidate_sending || rc=$?
    case $rc in
        75) Q_REASON='AT lock busy'; return 1 ;;
        76) return 1 ;;
    esac
    quality_reset_measurement
    quality_checkpoint candidate-sent
    lw_log lw-quality "exclusion started for cell $R_CELL B$R_BAND family=$Q_FAMILY" \
        "$Q_SAMPLES length=$Q_DURATION"
    LW_BANDS_NOW=
    if [ "$Q_STOP" = no ]; then lw_bands_read 10 || :; fi
    quality_candidate_result "$rc"
    Q_MOVE_BIRTH=$Q_BIRTH Q_MOVE_PATH=$Q_FAMILY/$Q_DEVICE/$Q_PARENT
    Q_NEXT_STATUS=$((R_SENT + 10))
}

quality_auto_verdict() {
    Q_REASON='session changing or verdict expired'
    quality_fresh "$3" "$4" "$5" || return 1
    Q_REASON='band mask lock busy'
    lw_bands_lock 0 || return 1
    local rc=0
    if quality_file "$Q_DIR/record" && (quality_record_read); then
        Q_REASON='another exclusion is active'
        rc=1
    elif quality_eligible "$2" && quality_preflight "$@"; then
        quality_send_candidate "$1" "$2" "$5" || rc=$?
    else
        rc=1
    fi
    lw_bands_unlock
    return "$rc"
}

# R96b: the record's masks govern even if UCI was edited while it existed.
quality_classify_mask() {
    case $LW_BANDS_NOW in
        '') return 1 ;;
        "$R_BASE")
            if [ "$R_STEP" = unsure ] || [ "$R_STEP" = sending ]; then
                quality_now || return 1
                if [ "$R_FIRST" = 0 ]; then
                    R_FIRST=$Q_NOW_UP
                    quality_record_save
                elif [ "$((Q_NOW - R_FIRST))" -ge 60 ]; then
                    quality_finish_record unknown
                fi
            elif [ "$R_STEP" = due ] && [ "$R_BACK_RESULT" = unknown ]; then
                if [ "$R_WHY" = planned ] && [ -n "$1" ]; then
                    quality_finish_record "$1"
                else
                    quality_finish_record "$R_WHY"
                fi
            else
                if [ "$R_STEP" = recorded ]; then
                    quality_finish_record "${1:-restart}"
                else
                    quality_finish_record "${1:-manual}"
                fi
            fi
            ;;
        "$R_CAND")
            case $R_STEP in
                unsure | sending) quality_due late ;;
                recorded) quality_due "${1:-restart}" ;;
                checking | held) [ -z "$1" ] || quality_due "$1" ;;
                due)
                    if [ "$R_BACK_RESULT" = unknown ] && quality_now &&
                        [ "$((Q_NOW - R_BACK))" -ge 60 ]; then
                        # D354/D355: this fresh candidate rules out the expired restore attempt.
                        R_BACK_RESULT=refused
                        quality_record_save
                    fi
                    if [ "$R_WHY" = planned ] && [ -n "$1" ]; then quality_due "$1"; fi
                    ;;
            esac
            ;;
        *) quality_finish_record foreign ;;
    esac
}

quality_back_unknown() {
    local previous=0
    if quality_file "$Q_DIR/unknown-log"; then
        read -r previous <"$Q_DIR/unknown-log" || previous=0
        case $previous in '' | *[!0-9]* | 0?* | ??????????*) previous=0 ;; esac
    fi
    quality_now || return 1
    [ "$previous" = 0 ] || [ "$((Q_NOW - previous))" -ge 3600 ] || return 0
    printf '%s\n' "$Q_NOW" | quality_save "$Q_DIR/unknown-log" || return 1
    lw_log lw-quality "baseline write result unknown for cell $R_CELL B$R_BAND"
}

quality_baseline_sending() {
    # R136a: the return to the baseline waits for the end of the hold, and is tried again at the
    # next pass (the exclusion record stays as it is)
    ! lw_data_off && ! lw_ussd_hold || return 1
    quality_now && quality_marks_clear || return 1
    [ "$R_BACK" = 0 ] || [ "$((Q_NOW - R_BACK))" -ge 60 ] || return 1
    [ "$Q_STOP" = no ] || return 1
    local previous_at="$R_BACK" previous_result="$R_BACK_RESULT"
    R_BACK=$Q_NOW_UP R_BACK_RESULT=unknown
    quality_record_save
    # R96c: a guard may have appeared while the journal was written.
    if quality_now && [ "$Q_STOP" = no ] && quality_marks_clear; then return 0; fi
    R_BACK=$previous_at R_BACK_RESULT=$previous_result
    quality_record_save
    return 1
}

quality_restore_locked() {
    [ "$R_STEP" = due ] && [ "$LW_BANDS_NOW" = "$R_CAND" ] || return 0
    local rc=0
    lw_bands_write "$R_BASE" "$1" nowait quality_baseline_sending || rc=$?
    case $rc in 75 | 76) return 0 ;; esac
    quality_reset_measurement
    quality_checkpoint baseline-sent
    [ "$Q_STOP" = no ] || return 0
    if lw_bands_read "$1"; then
        if [ "$LW_BANDS_NOW" != "$R_CAND" ]; then
            quality_classify_mask ''
        elif [ "$rc" = 0 ]; then
            # R97/D354: a set with a lost answer may still take effect after this read.
            R_BACK_RESULT=refused
            quality_record_save
        else
            quality_classify_mask ''
            [ "$R_BACK_RESULT" != unknown ] || quality_back_unknown
        fi
    else
        quality_back_unknown
    fi
}

quality_record_pass() {
    [ -n "$R_STEP" ] && quality_at_ready && lw_bands_lock 0 || return 1
    local rc=0
    if [ "$R_STEP" = due ] && [ "$R_WHY" != planned ]; then quality_store_outcome; fi
    if [ "$R_STEP" = ended ]; then
        quality_finish_record "$R_WHY"
    elif lw_bands_read "$2"; then
        quality_classify_mask "$1"
        quality_restore_locked "$2"
    else
        rc=1
    fi
    lw_bands_unlock
    return "$rc"
}

# R95c/R97: preserve the end decision until the corresponding step can be journalled.
quality_locked_due() {
    local reason="${Q_HELD_PENDING:-$1}" rc=0
    [ "$reason" = planned ] || Q_HELD_PENDING=$reason
    if ! lw_bands_lock 0; then
        if [ -n "$Q_HELD_PENDING" ] && quality_now; then Q_NEXT=$((Q_NOW + 1)); fi
        return 1
    fi
    quality_due "$reason" || rc=$?
    [ "$rc" != 0 ] || Q_HELD_PENDING=
    lw_bands_unlock
    return "$rc"
}

# R97c: store the same outcome a restart would apply, then try once with time for three AT calls.
quality_stop() {
    trap '' TERM INT
    [ -n "$R_STEP" ] || return 0
    quality_now || return 0
    if [ "$R_STEP" = checking ] && [ -n "$Q_CHECK_PENDING" ]; then
        if ! quality_check_commit && [ "$Q_CHECK_PENDING" = passed ]; then
            quality_duration "$R_TIER"
            R_END=$((Q_CHECK_AT + Q_DURATION))
        fi
    fi
    if [ -n "$Q_HELD_PENDING" ]; then quality_locked_due "$Q_HELD_PENDING" || :; fi
    if [ "$R_STEP" != ended ]; then
        case $R_WHY in - | planned) R_WHY=stop R_DONE=$Q_NOW_UP ;; esac
        quality_store_outcome
    fi
    Q_STOP=no
    quality_record_pass stop 6 || :
}

quality_move_session() {
    local delta
    lw_probe_session "${1:-}"
    quality_birth || return 1
    Q_PARENT=$(_lw_pdev "$_lw_sw")
    delta=$((Q_BIRTH - Q_MOVE_BIRTH))
    [ "$delta" -ge -6 ] && [ "$delta" -le 6 ]
}

quality_active_fault() {
    if ! quality_lte; then Q_ACTIVE_REASON=edge
    elif ! quality_move_session; then Q_ACTIVE_REASON=session
    else return 1
    fi
}

quality_active_health() {
    [ "$Q_STOP" = no ] || return 1
    quality_active_fault || return 0
    if [ "$R_STEP" = checking ]; then
        Q_CHECK_PENDING=$Q_ACTIVE_REASON
        quality_check_commit || :
    else
        quality_locked_due "$Q_ACTIVE_REASON" || :
    fi
    return 1
}

quality_hold() {
    local id wait failed
    quality_duration "$R_TIER"
    R_STEP=held R_END=$(($1 + Q_DURATION))
    quality_record_save
    quality_outcomes
    read -r id wait failed <<EOF_PASSED
$Q_OUTCOMES
EOF_PASSED
    if [ "$failed" != 0 ]; then
        {
            printf '%s %s 0\n' "$id" "$wait"
            printf '%s\n' "$Q_OUTCOMES" | awk 'NR>1'
        } | quality_save "$Q_DIR/outcomes" || exit 1
    fi
    quality_checkpoint held
    lw_log lw-quality "check passed with planned end $R_END for cell $R_CELL B$R_BAND"
    Q_NEXT_MINUTE=$((R_SENT + 60))
    Q_HELD_RX='' Q_HELD_TX='' Q_HELD_AT=0 Q_HELD_QUIET=0 Q_HELD_SILENT=0
}

quality_check_probes() {
    local limit="$1" cell previous="$R_CLEAN"
    R_CLEAN=-
    quality_time_left "$limit" && [ "$Q_LEFT_CS" -ge "$Q_ROUND_BUDGET_CS" ] || return 0
    local Q_SLOT_END="$limit"
    local Q_FAMILY="${Q_MOVE_PATH%%/*}" Q_DEVICE="${Q_MOVE_PATH#*/}"
    Q_DEVICE=${Q_DEVICE%%/*}
    quality_pings || :
    [ "$Q_STOP" = no ] || return 0
    if [ "$Q_RESULT" = silent ]; then
        R_SILENT=$((R_SILENT + 1))
        [ "$R_SILENT" -lt 2 ] || return 0
    else
        R_SILENT=0
    fi
    cell=$(quality_cell "$limit") || return 0
    quality_time_left "$limit" && [ "$Q_LEFT_CS" -gt 0 ] || return 0
    cell=${cell% *}
    [ "$Q_RESULT" = clean ] && [ "$cell" != "$R_CELL" ] || return 0
    R_CLEAN=$cell
    [ "$previous" != "$cell" ] || Q_CHECK_PASSED=yes
}

# R95a/R97: keep a result reached in the slot while waiting to commit under the band lock.
quality_check_commit() {
    if ! lw_bands_lock 0; then
        quality_now || return 1
        Q_NEXT=$((Q_NOW + 1))
        return 1
    fi
    case $Q_CHECK_PENDING in
        slot) quality_record_save ;;
        passed) quality_hold "$Q_CHECK_AT" ;;
        *) quality_check_failed "$Q_CHECK_PENDING" ;;
    esac
    Q_CHECK_PENDING=
    lw_bands_unlock
    quality_now || return 1
    Q_NEXT=$Q_NOW
}

quality_check_slot() {
    local end=$(($1 + 10)) Q_CHECK_PASSED=no
    R_SLOT=$((R_SLOT + 1))
    quality_check_probes "$end"
    [ "$Q_STOP" = no ] && quality_now || return 0
    Q_CHECK_AT=$Q_NOW_UP
    if [ "$R_SILENT" = 2 ]; then
        Q_CHECK_PENDING=silent
    elif quality_active_fault; then
        Q_CHECK_PENDING=$Q_ACTIVE_REASON
    elif [ "$Q_CHECK_PASSED" = yes ]; then
        Q_CHECK_PENDING=passed
    else
        Q_CHECK_PENDING=slot
    fi
    quality_check_commit || :
}

quality_check_poll() {
    Q_NEXT_STATUS=$((Q_NOW + 10))
    quality_active_health || return 1
    # R95a: a mask read between probes gets only the time left before the next slot or deadline.
    if quality_at_budget "$1"; then quality_record_pass '' "$Q_BUDGET" || :; fi
    [ "$R_STEP" = checking ] && quality_now
}

quality_check_pass() {
    local deadline=$((R_SENT + 80)) slot=$((R_SENT + 15 + R_SLOT * 10)) next_probe
    if [ -n "$Q_CHECK_PENDING" ]; then quality_check_commit || :; return 0; fi
    if [ "$Q_NOW" -ge "$deadline" ]; then
        Q_CHECK_PENDING=check
        quality_check_commit || :
        return 0
    fi
    if [ "$R_SLOT" -lt 6 ] && [ "$Q_NOW" -ge "$slot" ]; then
        quality_active_health || return 0
        quality_check_slot "$slot"
        return 0
    fi
    next_probe=$deadline
    if [ "$R_SLOT" -lt 6 ]; then next_probe=$slot; fi
    if [ "$Q_NOW" -ge "$Q_NEXT_STATUS" ]; then quality_check_poll "$next_probe" || return 0; fi
    Q_NEXT=$Q_NEXT_STATUS
    [ "$next_probe" -ge "$Q_NEXT" ] || Q_NEXT=$next_probe
}

quality_held_traffic() {
    local elapsed=$((Q_NOW - Q_HELD_AT))
    quality_traffic "$Q_HELD_RX" "$Q_HELD_TX" "$elapsed"
    Q_HELD_AT=$Q_NOW Q_HELD_RX=$Q_RX Q_HELD_TX=$Q_TX
    if [ "$elapsed" = 10 ] && [ "$Q_QUIET_INTERVAL" = yes ]; then
        Q_HELD_QUIET=$((Q_HELD_QUIET + 1))
    else
        Q_HELD_QUIET=0
    fi
}

quality_monitoring() {
    [ "$R_STEP" = held ] || { [ "$R_STEP" = due ] && [ "$R_WHY" = planned ]; }
}

quality_held_status() {
    quality_active_health || return 1
    quality_now || return 1
    if [ "$Q_NOW" -ge "$Q_NEXT_STATUS" ]; then
        quality_held_traffic
        Q_NEXT_STATUS=$((Q_NOW + 10))
    fi
    if [ "$R_STEP" = due ]; then
        if [ "$Q_NOW" -ge "$Q_NEXT_DUE" ]; then
            Q_NEXT_DUE=$((Q_NOW + 10))
            quality_record_pass '' 10 || :
            quality_monitoring || return 1
        fi
        return 0
    fi
    if [ "$Q_NOW" -ge "$((R_END + 900))" ] ||
        { [ "$Q_NOW" -ge "$R_END" ] && [ "$Q_HELD_QUIET" -ge 3 ]; }; then
        quality_locked_due planned
        return 1
    fi
}

quality_held_round() {
    local result="$Q_RESULT"
    quality_active_health || return 1
    if [ "$R_STEP" = held ]; then quality_record_pass '' 10 || :; fi
    quality_monitoring || return 1
    if [ "$result" = silent ]; then
        Q_HELD_SILENT=$((Q_HELD_SILENT + 1))
        if [ "$Q_HELD_SILENT" -ge 2 ]; then quality_locked_due silent; return 1; fi
    else
        Q_HELD_SILENT=0
    fi
}

quality_held_pass() {
    quality_held_status || return 0
    if [ "$Q_NOW" -ge "$Q_NEXT_MINUTE" ]; then
        Q_NEXT_MINUTE=$((Q_NOW + 60))
        quality_minute
        [ -z "$Q_HELD_PENDING" ] && quality_monitoring || return 0
    fi
    Q_NEXT=$Q_NEXT_STATUS
    [ "$Q_NEXT_MINUTE" -ge "$Q_NEXT" ] || Q_NEXT=$Q_NEXT_MINUTE
    if [ "$R_STEP" = due ]; then
        [ "$Q_NEXT_DUE" -ge "$Q_NEXT" ] || Q_NEXT=$Q_NEXT_DUE
        return 0
    fi
    local end="$R_END"
    [ "$Q_NOW" -lt "$end" ] || end=$((end + 900))
    [ "$end" -ge "$Q_NEXT" ] || Q_NEXT=$end
}

# R97a: a restart resolves its own record before interpreting the configured baseline.
quality_recover() {
    local started="$Q_NOW" cadence=60
    case $R_STEP in unsure | sending | due) cadence=10 ;; esac
    if quality_record_pass restart 10; then cadence=10; fi
    Q_NEXT=$((started + cadence))
}

quality_try_due() {
    quality_now || return 1
    Q_NEXT=$((Q_NOW + 10)) Q_NEXT_DUE=$((Q_NOW + 10))
    quality_record_pass '' 10 || :
}

quality_active_pass() {
    Q_NEXT=$((Q_NOW + 10))
    if [ -n "$Q_HELD_PENDING" ]; then
        quality_locked_due "$Q_HELD_PENDING" || :
    elif [ "$R_STEP" = checking ]; then
        quality_check_pass
    elif quality_monitoring; then
        quality_held_pass
    else
        quality_record_pass '' 10 || :
    fi
}

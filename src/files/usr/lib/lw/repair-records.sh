# shellcheck shell=sh
# R110a and R112, under the wwan-recover cycle lock.
# shellcheck disable=SC2034,SC2154 # shared with wwan-recover and link-records.sh
RR_FIRST=/tmp/lw-link.first

rr_sample() {
    rr_now=$(lw_link_wall)
    rr_network=LTE
    [ "$mode" != edge ] || rr_network=EDGE
    rr_cpin=
    rr_pending=0
    if [ -f "$LW_LINK_CLOSING" ]; then
        if lw_write_atomic "$LW_LINK_OUTAGE" <"$LW_LINK_CLOSING"; then
            rm -f "$LW_LINK_CLOSING"
        else
            rr_pending=1
        fi
    fi
    # R112: an open record proves two cycles even if saving the ladder state was interrupted.
    if [ "$rr_pending" = 0 ] && [ "$cycles" -lt 2 ] &&
        [ "$(lw_link_get state "$LW_LINK_OUTAGE")" = open ]; then
        cycles=2
    fi
}

rr_first() {
    if [ "$rr_pending" = 0 ] && [ "$(lw_link_get state "$LW_LINK_OUTAGE")" = open ]; then
        rr_start=$(lw_link_get start "$LW_LINK_OUTAGE")
        rr_ntp=$(lw_link_get ntp "$LW_LINK_OUTAGE")
        rr_id=$(lw_link_get id "$LW_LINK_OUTAGE")
        return
    fi
    if [ -f "$RR_FIRST" ]; then
        read -r rr_start rr_ntp rr_id <"$RR_FIRST"
        return
    fi
    rr_start=$rr_now rr_ntp=0
    if [ "$cycles" -le 1 ] && lw_link_clock_ok; then rr_ntp=1; fi
    # R104t: two boots without NTP can assign the same epoch to different outages.
    rr_id="$rr_start-$(cat "$LW_LINK_BOOT_ID")-$up"
    printf '%s %s %s\n' "$rr_start" "$rr_ntp" "$rr_id" | lw_write_atomic "$RR_FIRST"
}

rr_open() {
    rr_first
    [ "$cycles" -ge 2 ] && [ "$rr_pending" = 0 ] || return 0
    [ "$(lw_link_get state "$LW_LINK_OUTAGE")" != open ] || return 0
    printf 'state=open\nstart=%s\nntp=%s\nid=%s\nrestarts=%s\n' \
        "$rr_start" "$rr_ntp" "$rr_id" "$reboots" | lw_write_atomic "$LW_LINK_OUTAGE"
}

rr_close_text() {
    rr_first
    rr_duration=$((cycles * LW_LINK_CYCLE))
    rr_approx=1
    if [ "$rr_ntp" = 1 ] && lw_link_clock_ok; then
        rr_duration=$((rr_now - rr_start))
        rr_approx=0
    fi
    [ "$rr_duration" -ge 0 ] || rr_duration=0
    printf 'state=closed\nstart=%s\nntp=%s\nid=%s\nrestarts=%s\n' \
        "$(lw_link_display_start "$rr_start" "$rr_ntp" "$cycles")" "$rr_ntp" "$rr_id" "$reboots"
    printf 'dur=%s\nstart_approx=%s\ndur_approx=%s\n' \
        "$rr_duration" "$((1 - rr_ntp))" "$rr_approx"
}

rr_close() {
    [ "$cycles" -ge 2 ] || return 0
    # R104k: freeze the ending time and counts before the ladder clears its state.
    # The next cycle retries this payload without counting a subsequent blip as this outage.
    rr_close_text | lw_write_atomic "$LW_LINK_CLOSING" || return 1
    lw_write_atomic "$LW_LINK_OUTAGE" <"$LW_LINK_CLOSING" && rm -f "$LW_LINK_CLOSING"
}

rr_status() {
    rr_result=offline
    [ "$online" != 1 ] || rr_result=online
    if [ "$cycles" -gt 0 ]; then rr_first; fi
    if [ "$class" = sim ] && [ -z "$rr_cpin" ]; then
        rr_cpin=$(lw_at 10 'AT+CPIN?') || :
    fi
    {
        printf 'time=%s\nresult=%s\nnetwork=%s\n' "$rr_now" "$rr_result" "$rr_network"
        printf 'radio=%s\n' "$radio"
        if [ "$cycles" -gt 0 ]; then printf 'first_offline=%s\n' "$rr_start"; fi
        if [ "$class" = sim ]; then
            printf 'cpin=%s\n' "$(printf '%s' "$rr_cpin" | tr '\n' ' ' | tr -cd ' -~')"
        fi
    } | lw_write_atomic "$LW_LINK_STATUS"
}

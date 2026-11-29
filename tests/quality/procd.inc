procd_open_instance() { echo open >>"$T/procd"; }
procd_set_param() {
    echo "$*" >>"$T/procd"
    if [ "$1" = command ]; then
        command_mode=$4 command_baseline=$5 command_skip=$6
    fi
}
procd_close_instance() { echo close >>"$T/procd"; }
run_configured() {
    /usr/sbin/lw-quality run "$command_mode" "$command_baseline" "$command_skip"
}
. /etc/init.d/lw-quality

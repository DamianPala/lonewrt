# R106: a failed steering change leaves no UCI delta for boot to commit and does not block setup.
# shellcheck source=tests/firstboot/fb-lib
. /fw/tests/firstboot/fb-lib
fb_prepare generic

cat > /etc/init.d/usteer <<'SH'
#!/bin/sh
[ "$1" != "$FAILURE" ]
SH
chmod +x /etc/init.d/usteer
sed "s/^P_WIFI_STEERING=.*/P_WIFI_STEERING='0'/" /etc/uci-defaults/zz-lw-config >/tmp/wifi-off

uci() {
    # A failed set or commit can leave earlier writes in the shared UCI delta.
    case "$FAILURE:$*" in
        read:'-q get usteer.@usteer[-1]' | read:'-q show usteer') return 1 ;;
        set:'set usteer.@usteer[-1].aggressiveness='*) return 1 ;;
        commit:'commit usteer') return 1 ;;
        *) command uci "$@" ;;
    esac
}

touch() {
    case "$FAILURE:$*" in
        create:/etc/config/usteer) return 1 ;;
        *) command touch "$@" ;;
    esac
}

check_failure() {
    FAILURE=$1
    export FAILURE
    script=/etc/uci-defaults/zz-lw-config
    case "$FAILURE" in
        disable | stop) script=/tmp/wifi-off ;;
    esac
    cat > /etc/config/usteer <<'UCI'
config usteer
    option network 'lan'
    option enabled '0'
    option aggressiveness '1'
UCI
    if [ "$FAILURE" = broken ]; then
        printf "option 'unterminated\n" >>/etc/config/usteer
    fi
    cp /etc/config/usteer /tmp/usteer-before
    [ "$FAILURE" != create ] || rm /etc/config/usteer
    uci set system.@system[0].hostname=before-flash
    uci commit system
    : >"$LW_TEST/syslog.prio"

    fb_uci_defaults "$script"
    # boot commits all remaining deltas even if a package's config cannot be loaded.
    uci commit || :
    fb_expect system.@system[0].hostname lte-router
    [ -f /etc/lw-firstboot.pending ] || lw_fail "$FAILURE: first-boot marker missing"
    [ ! -s /tmp/.uci/usteer ] || lw_fail "$FAILURE: usteer changes left staged"
    if [ "$FAILURE" = create ]; then
        [ ! -e /etc/config/usteer ] || lw_fail "$FAILURE: usteer config created"
    else
        cmp -s /etc/config/usteer /tmp/usteer-before ||
            lw_fail "$FAILURE: usteer changes committed"
    fi

    /etc/init.d/lw-firstboot start
    i=0
    while [ -f /etc/lw-firstboot.pending ] && [ "$i" -lt 10 ]; do
        sleep 1
        i=$((i + 1))
    done
    [ ! -f /etc/lw-firstboot.pending ] || lw_fail "$FAILURE: first-boot logging did not finish"
    warnings=$(grep -c '^daemon.notice lw-firstboot: warning: .*usteer' "$LW_TEST/syslog.prio" || :)
    lw_expect_eq "$warnings" 1 "$FAILURE: one first-boot warning"
}

[ "$#" -gt 0 ] || set -- enable disable stop broken create read set commit
for failure do
    check_failure "$failure"
done
echo ok

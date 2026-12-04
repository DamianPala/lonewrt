# R104t: when the message of an outage is in the queue (or sent) but the record cannot be written, the
# bot remembers the state in RAM: the "Internet back" and the "2G backup" message go out once, not
# at every pass, and the outage after it does not count as a continuation of the one whose record
# could not be closed. The rename of the record fails (the stand-in `mv` below; on the router it is a
# full overlay, tests/space/enospc.sh has the real file system).
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup ''
passes 2

rec_state() {
    printf 'cycles=%s\nreboots=%s\nclass=hang\npassive=%s\nuptime=900\n' "$1" "$2" "${3:-0}" \
        >/etc/wwan-recover.state
}
# the files of the bot directory besides the record are written as usual
mkdir -p "$T/bin"
cat >"$T/bin/mv" <<'EOF'
#!/bin/sh
case $* in *lw-notify/outage) exit 1 ;; esac
exec busybox mv "$@"
EOF
chmod 755 "$T/bin/mv"
full_on() { PATH=$T/bin:$PATH; export PATH; }
full_off() { PATH=${PATH#"$T/bin:"}; export PATH; }
queued() { find /etc/lw-notify/queue -type f 2>/dev/null | wc -l | tr -d ' '; }

# --- the 2G message: the mark of the record cannot be written, the message goes once
wall_set '2026-11-07 14:20'
rec_state 1 0
pass
wall_set '2026-11-07 14:25'
rec_state 2 0
pass
lw_expect_grep /etc/lw-notify/outage '^state=open'
: >/tmp/lw-edge
full_on
passes 20
expect_sent 1
case $(last_text) in *'Internet slow'*) ;; *) lw_fail "the one message is not the 2G message: $(last_text)" ;; esac
lw_expect_eq "$(grep -c '^edge=1' /etc/lw-notify/outage || :)" 0 "the mark of the record while the write fails"
full_off
passes 3
expect_sent 1
lw_expect_eq "$(grep -c '^edge=1' /etc/lw-notify/outage || :)" 1 "the mark of the record once it can be written"

# --- the end of the outage: the record cannot be closed, the message goes once
rm -f /tmp/lw-edge
wall_set '2026-11-07 14:32'
rm -f /etc/wwan-recover.state
full_on
passes 20
expect_sent 2
case $(last_text) in *'Internet back after 12 min'*) ;; *) lw_fail "the second message is not the end: $(last_text)" ;; esac
lw_expect_eq "$(queued)" 0 "the queue after the sends"
lw_expect_grep /etc/lw-notify/outage '^state=open'
old_start=$(sed -n 's/^start=//p' /etc/lw-notify/outage)

# --- the next outage while the old record is still open on flash: its own start and its own message
wall_set '2026-11-07 16:00'
rec_state 1 0
pass
wall_set '2026-11-07 16:05'
rec_state 2 0
full_off
pass
lw_expect_grep /etc/lw-notify/outage '^state=open'
new_start=$(sed -n 's/^start=//p' /etc/lw-notify/outage)
[ "$new_start" -gt "$old_start" ] || lw_fail "the new outage kept the start of the old record ($new_start, $old_start)"
wall_set '2026-11-07 16:20'
rm -f /etc/wwan-recover.state
passes 3
expect_sent 3
case $(last_text) in *'Down since today 16:00'*) ;; *) lw_fail "the third message is not the second outage: $(last_text)" ;; esac
lw_expect_grep /etc/lw-notify/outage '^state=closed'
echo ok

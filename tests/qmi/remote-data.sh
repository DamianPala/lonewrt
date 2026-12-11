# R148b: boot/retries stop before any modem access, with no network UCI change.
. /fw/tests/lib.sh
. /fw/tests/qmi/helpers.inc
qmi_fixture both-accepted
mkdir -p /etc/lw-data
echo off >/etc/lw-data/off
qmi_run setup ipv4v6 >/dev/null 2>&1 || :
[ ! -s "$QMI_STATE/uqmi.jsonl" ] || lw_fail 'R148b setup touched modem'
# netifd's proto_block_restart (action 4): no retry of the setup until an explicit ifup
lw_expect_eq "$(qmi_notify 4 .interface)" wwan 'R148b restart blocked'
rm -f /etc/lw-data/off
qmi_run setup ipv4v6 >/dev/null || lw_fail 'data on setup failed'
[ -s "$QMI_STATE/uqmi.jsonl" ] || lw_fail 'data on setup did nothing'
echo ok

#!/usr/bin/env bash
# R51a, D312: a TLS upload from the router stalls once the body is larger than about 33 KB, unless the
# send buffer is bigger (src/files/etc/sysctl.d/21-lw-tcp-wmem.conf). This reproduces it with the image's
# own nt_photo and the rootfs's real uclient-fetch (libustream-mbedtls) sending 150 KB over HTTPS to a
# slow server on 127.0.0.1 (tls-stall-server.py), each case in a user and network namespace of its
# own, because net.ipv4.tcp_wmem is per network namespace.
#
# MANUAL, not part of tests/run-all.sh or CI: it needs a host where an unprivileged user and network
# namespace may write net.ipv4.tcp_wmem (Ubuntu 24.04 and later: sudo sysctl
# kernel.apparmor_restrict_unprivileged_userns=0), and the stall depends on the kernel's TCP buffer
# autotuning, so a run that does not reproduce it says SKIP. Run it by hand after a change to the
# send buffer or to the upload code (docs/development.md).
#
#   control: 8 KB with tcp_wmem "4096 16384 1936960" (the router before the fix) must pass, so the
#            certificates, the namespace and the server work;
#   before:  150 KB with that setting must stall: the uploader's own timeout (uclient-fetch, exit 4)
#            and a server that got part of the body;
#   after:   150 KB with the value of the image's file must deliver the whole multipart payload.
# The loopback has an MTU of 1400 in the namespace, so the send buffer starts as small as over LTE (the
# 64 KB MTU of a plain loopback lets the autotuned buffer take the whole body at once). The throwaway
# CA and the server certificate are made at test time; the CA is bind-mounted into /etc/ssl/certs of the
# sandbox only, never into the rootfs or the host.
#
# SKIP (exit 0): a tool, the rootfs, bwrap or a namespace that may write tcp_wmem is missing, or 150 KB
# did not stall before the fix on this kernel. FAIL (exit 1): any other deviation once those hold:
# a case that could not be set up, a control that fails, a baseline that fails without being a stall,
# a tuned upload that does not deliver the whole payload.
# Usage: tests/manual/tls-upload.sh   (LW_WORK as for the rootfs tests)
set -euo pipefail

FW="$(cd "$(dirname "$0")/../.." && pwd)"
LW_WORK=${LW_WORK:-$FW/work}
ROOTFS=${LW_ROOTFS:-$LW_WORK/dl/x86/rootfs}
here=$FW/tests/manual
conf=$FW/src/files/etc/sysctl.d/21-lw-tcp-wmem.conf
before='4096 16384 1936960'
limit=6
big=150000

# --- one case, run inside the namespace: tls-upload.sh --case WMEM BYTES DIR. DIR is the scratch
# directory of this case alone; it ends with setup ("ok" or "fail ..."), client, server and sandbox
# (the exit status of bwrap) files.
if [ "${1:-}" = --case ]; then
    wmem=$2
    bytes=$3
    dir=$4
    pki=$5
    fail() {
        echo "fail $*" >"$dir/setup"
        exit 0
    }
    # shellcheck source=tests/rootfs/root.bash
    . "$FW/tests/rootfs/root.bash"
    root_args "$ROOTFS" "$dir" || fail "root_args"
    ip link set lo up || fail "ip link set lo up"
    ip link set lo mtu 1400 || fail "ip link set lo mtu 1400"
    echo "$wmem" >/proc/sys/net/ipv4/tcp_wmem || fail "writing tcp_wmem"
    [ "$(tr -s ' \t' ' ' </proc/sys/net/ipv4/tcp_wmem)" = "$wmem" ] || fail "tcp_wmem did not stick"
    mkdir -p "$dir/expect"
    head -c "$bytes" "$dir/../picture.bin" >"$dir/expect/file"
    [ "$(wc -c <"$dir/expect/file")" = "$bytes" ] || fail "the picture is not $bytes bytes"
    python3 -I "$here/tls-stall-server.py" "$dir/port" "$pki/server.crt" "$pki/server.key" \
        "$dir/expect/file" "$dir/server" 2>"$dir/server.err" &
    server_pid=$!
    for _ in $(seq 1 50); do
        [ -s "$dir/port" ] && break
        kill -0 "$server_pid" 2>/dev/null || break
        sleep 0.1
    done
    [ -s "$dir/port" ] || fail "the server did not start: $(wait "$server_pid" 2>&1 || true) $(cat "$dir/server.err")"
    echo ok >"$dir/setup"
    sandbox=0
    bwrap "${ROOT_ARGS[@]}" \
        --dev /dev --proc /proc --tmpfs /tmp \
        --ro-bind "$FW" /fw --ro-bind "$dir/expect" /expect \
        --ro-bind "$pki/ca.crt" /etc/ssl/certs/lw-test-ca.crt \
        --unshare-pid --die-with-parent \
        --clearenv --setenv PATH /fw/tests/stubs:/usr/sbin:/usr/bin:/sbin:/bin \
        --setenv HOME /root --setenv LW_TEST /lwtest --setenv PORT "$(cat "$dir/port")" \
        --setenv TOKEN '123456789:TESTtokq7x9-AAAAAAAAAAAAAAAAAAAAAAAAAAA' --setenv LIMIT "$limit" \
        /bin/sh /fw/tests/manual/tls-client.inc >"$dir/client" 2>&1 || sandbox=$?
    echo "$sandbox" >"$dir/sandbox"
    # the server stops by itself (one connection, or 40 s without one)
    wait "$server_pid" || true
    exit 0
fi

skip() {
    echo "SKIP: $*"
    exit 0
}
die() {
    echo "FAIL: $*" >&2
    exit 1
}
for tool in python3 bwrap openssl unshare; do
    command -v "$tool" >/dev/null || skip "no $tool"
done
[ -x "$ROOTFS/bin/busybox" ] || skip "no rootfs at $ROOTFS (./fetch-deps.sh)"
bwrap --ro-bind / / --unshare-user true 2>/dev/null || skip "bwrap cannot make a namespace here"
# the namespace must be able to write the send buffer setting, which a kernel or an AppArmor rule
# may forbid to an unprivileged user (Ubuntu 24.04+: kernel.apparmor_restrict_unprivileged_userns=1)
# shellcheck disable=SC2016  # the shell inside the namespace expands it
unshare -Urn sh -c 'echo "$(cat /proc/sys/net/ipv4/tcp_wmem)" >/proc/sys/net/ipv4/tcp_wmem' 2>/dev/null ||
    skip "a user and network namespace cannot write net.ipv4.tcp_wmem here (unshare -Urn fails; on Ubuntu 24.04+ sysctl kernel.apparmor_restrict_unprivileged_userns=0 allows it)"
# from here on the prerequisites hold: a deviation is a FAIL
[ -f "$conf" ] || die "no $conf"
after=$(grep -v '^#' "$conf" | sed -n 's/^net\.ipv4\.tcp_wmem=//p')
[ -n "$after" ] || die "no net.ipv4.tcp_wmem line in $conf"

TMP=$(mktemp -d)
export FW ROOTFS LW_WORK limit
trap 'rm -rf -- "$TMP"' EXIT
mkdir -p "$TMP/pki"
# a throwaway CA and a server certificate for localhost, valid two days
openssl ecparam -name prime256v1 -genkey -noout -out "$TMP/pki/ca.key" 2>/dev/null ||
    die "openssl cannot make a key"
openssl req -x509 -new -key "$TMP/pki/ca.key" -sha256 -days 2 -subj '/CN=lonewrt test CA' \
    -out "$TMP/pki/ca.crt" || die "openssl cannot make the CA"
openssl ecparam -name prime256v1 -genkey -noout -out "$TMP/pki/server.key" 2>/dev/null ||
    die "openssl cannot make a key"
openssl req -new -key "$TMP/pki/server.key" -subj '/CN=localhost' -out "$TMP/pki/server.csr" ||
    die "openssl cannot make the request"
printf 'subjectAltName=DNS:localhost,IP:127.0.0.1\nbasicConstraints=CA:FALSE\n' >"$TMP/pki/ext.cnf"
openssl x509 -req -in "$TMP/pki/server.csr" -CA "$TMP/pki/ca.crt" -CAkey "$TMP/pki/ca.key" \
    -CAcreateserial -days 2 -sha256 -extfile "$TMP/pki/ext.cnf" -out "$TMP/pki/server.crt" 2>/dev/null ||
    die "openssl cannot sign the server certificate"
head -c "$big" /dev/urandom >"$TMP/picture.bin"

ncase=0
# run_case WMEM BYTES: the case in a fresh namespace and a scratch directory of its own, in $CASE
run_case() {
    ncase=$((ncase + 1))
    CASE=$TMP/case-$ncase
    mkdir -p "$CASE"
    local rc=0
    unshare -Urn timeout 90 bash "$here/tls-upload.sh" --case "$1" "$2" "$CASE" "$TMP/pki" \
        >"$CASE/run.out" 2>&1 || rc=$?
    [ "$rc" = 0 ] || die "the namespace of case $ncase ($1, $2 bytes) ended with status $rc: $(tail -n 3 "$CASE/run.out" | tr '\n' ' ')"
    [ "$(cat "$CASE/setup" 2>/dev/null)" = ok ] ||
        die "case $ncase ($1, $2 bytes) could not be set up: $(cat "$CASE/setup" 2>/dev/null || echo 'no setup file') $(tail -n 3 "$CASE/run.out" | tr '\n' ' ')"
    [ "$(cat "$CASE/sandbox" 2>/dev/null)" = 0 ] ||
        die "the sandbox of case $ncase ended with status $(cat "$CASE/sandbox" 2>/dev/null || echo '?'): $(cat "$CASE/client" 2>/dev/null)"
    [ -s "$CASE/server" ] || die "case $ncase left no server result"
}
# delivered: the last case's upload went out and the server got the whole payload of $1 bytes or more
delivered() {
    grep -q '^rc=0 msgid=7 uploader=0 ' "$CASE/client" &&
        grep -Eq '^complete [0-9]+ payload ok$' "$CASE/server" &&
        [ "$(sed -n 's/^complete \([0-9]*\) .*/\1/p' "$CASE/server")" -ge "$1" ]
}
describe() { echo "client: $(tr '\n' ' ' <"$CASE/client") server: $(tr '\n' ' ' <"$CASE/server")"; }

run_case "$before" 8000
delivered 8000 || die "the control upload (8 KB, tcp_wmem '$before') failed: $(describe)"

run_case "$before" "$big"
if delivered "$big"; then
    skip "150 KB over HTTPS did not stall with tcp_wmem '$before' on this kernel's loopback (mtu 1400): $(describe)"
fi
# a stall is the uploader's own timeout after the full wait, with part of the body at the server
secs=$(sed -n 's/.* seconds=\([0-9]*\)$/\1/p' "$CASE/client")
if ! { grep -q '^rc=1 msgid= uploader=4 ' "$CASE/client" && [ "${secs:-0}" -ge $((limit - 1)) ] &&
    grep -Eq '^incomplete [1-9][0-9]* of [0-9]+$' "$CASE/server"; }; then
    die "150 KB with tcp_wmem '$before' failed, but not as a stall (uploader exit 4 after $limit s, a partial body at the server): $(describe)"
fi
stalled=$(describe)

run_case "$after" "$big"
delivered "$big" || die "150 KB stalls with tcp_wmem '$before' and the image's '$after' does not deliver it: $(describe)"
echo "ok: 150 KB over TLS stalls with tcp_wmem '$before' ($stalled) and arrives whole with '$after' ($(describe))"

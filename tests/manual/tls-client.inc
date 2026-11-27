# shellcheck shell=sh disable=SC2034,SC1091
# The client side of tests/manual/tls-upload.sh (not a test itself): run in the OpenWrt rootfs by
# busybox sh. The image's nt_photo sends /expect/file with the rootfs's real uclient-fetch
# (libustream-mbedtls, the TLS client of the router) over HTTPS to https://localhost:$PORT, whose
# certificate the CA in /etc/ssl/certs vouches for. Prints one line:
# "rc=<nt_photo status> msgid=<id> uploader=<exit status of uclient-fetch> seconds=<s>".
# uclient-fetch gives up by itself after LIMIT seconds with exit 4 (Connection timed out); the
# `timeout` around it in nt_post would end it two seconds later with 124, which is not a stall.
# Environment: PORT, TOKEN, LIMIT (seconds uclient-fetch waits), and /expect/file (the picture).
umask 077
LW_TG_API=https://localhost:$PORT
export LW_TG_API
. /fw/src/files/usr/lib/lw/common.sh
. /fw/src/files/usr/lib/lw/notify.sh
. /fw/src/files/usr/lib/lw/multipart.sh
NT_RUN=/tmp/lw-notify-proof
NT_DIR=$NT_RUN/flash
NT_TOKEN=$TOKEN
NT_CHAT=-1001234567890
NT_HTTP_LIMIT=$LIMIT
mkdir -p "$NT_RUN"
rc=0
t0=$(date +%s)
nt_photo /expect/file image/jpeg "caption" "" presence.jpg || rc=$?
echo "rc=$rc msgid=$NT_MSGID uploader=$NT_RC seconds=$(($(date +%s) - t0))"

#!/usr/bin/env bash
# R138b, D474, D482: compile the kept source (upstream plus the project's changes) with the pinned
# release SDK, offline without host HOME.
set -euo pipefail
FW="$(cd "$(dirname "$0")/.." && pwd)"
SDK_WORK=${LW_SMS_SDK_WORK:-${TMPDIR:-/var/tmp}/sdk}
LW_WORK=${LW_WORK:-$FW/work}
HOST_DEPS=${LW_SMS_HOST_DEPS:-$SDK_WORK/host-deps}
SDK_NAME=openwrt-sdk-25.12.6-ipq40xx-generic_gcc-14.3.0_musl_eabi.Linux-x86_64
SDK_SHA=72b2a064190a46b8026e192e29b8ff357dc040850eb3309573124509acbb8a05
COMMIT=6d84013450b17ed6567eab42c55d820b17e52e7e
SOURCE_SHA=ec087d9471b5c735c1ee2a34fc98f646b649f9278aadbaae7208f4183074969a
SOURCE_NAME=sms_tool-$COMMIT.tar.gz
PACKAGE=sms-tool-2026.11.13~6d840134-r2.apk
# The files the project changed (R138d to R138f, D482), listed in third_party/sms_tool.md; every
# other kept file must equal the pinned archive.
CHANGED="sms_main.c pdu_lib/pdu.c pdu_lib/pdu.h"

die() {
    echo "build-sms-tool: error: $*" >&2
    exit 1
}

# Refuse a damaged cache, just like fetch-deps.sh; never replace it silently.
fetch() {
    local name=$1 sum=$2 url=$3
    if [ ! -f "$SDK_WORK/downloads/$name" ]; then
        curl --fail --location --silent --show-error --retry 3 \
            --output "$SDK_WORK/downloads/$name.part" "$url" || die "download failed: $url"
        echo "$sum  $SDK_WORK/downloads/$name.part" | sha256sum --check --status ||
            die "sha256 mismatch: $name.part; move it aside and retry"
        mv "$SDK_WORK/downloads/$name.part" "$SDK_WORK/downloads/$name"
    fi
    echo "$sum  $SDK_WORK/downloads/$name" | sha256sum --check --status ||
        die "sha256 mismatch: $name; move it aside and retry"
}

# Only the SDK tree is writable on the host. No host home, credentials or network enter the build.
sandbox() {
    bwrap --ro-bind /usr /usr --ro-bind /bin /bin --ro-bind /lib /lib \
        --ro-bind /lib64 /lib64 --ro-bind /etc/ld.so.cache /etc/ld.so.cache \
        --ro-bind /etc/alternatives /etc/alternatives \
        --dev /dev --proc /proc --tmpfs /tmp \
        --bind "$SDK_WORK/$SDK_NAME" /sdk --ro-bind "$SOURCE" /source \
        --ro-bind "$HOST_DEPS" /host-deps \
        --unshare-all --die-with-parent --clearenv --setenv PATH /usr/bin:/bin \
        --setenv HOME /tmp --setenv LC_ALL C --setenv SOURCE_DATE_EPOCH 1794587727 \
        --setenv CPATH /host-deps/usr/include \
        --setenv LIBRARY_PATH /host-deps/usr/lib/x86_64-linux-gnu \
        --chdir /sdk "$@"
}

for tool in curl sha256sum tar zstd bwrap make diff flock rg; do
    command -v "$tool" >/dev/null || die "missing $tool; install it before rebuilding"
done
mkdir -p "$SDK_WORK/downloads" "$LW_WORK/dl/extra" "$HOST_DEPS"
[ -f /usr/include/ncurses.h ] || [ -f "$HOST_DEPS/usr/include/ncurses.h" ] ||
    die "SDK needs ncurses.h; install libncurses-dev or set LW_SMS_HOST_DEPS to its unpacked tree"
HOST_DEPS=$(realpath "$HOST_DEPS")
SDK_WORK=$(realpath "$SDK_WORK")
exec 9>"$SDK_WORK/build.lock"
flock 9
fetch "$SDK_NAME.tar.zst" "$SDK_SHA" \
    "https://downloads.openwrt.org/releases/25.12.6/targets/ipq40xx/generic/$SDK_NAME.tar.zst"
fetch "$SOURCE_NAME" "$SOURCE_SHA" "https://github.com/obsy/sms_tool/archive/$COMMIT.tar.gz"
UPSTREAM=$(mktemp -d "$SDK_WORK/upstream.XXXXXX")
tar -xzf "$SDK_WORK/downloads/$SOURCE_NAME" --strip-components=1 -C "$UPSTREAM"
diff_args=()
for f in $CHANGED; do
    diff_args+=(-x "${f##*/}")
    # Apache License 2.0, section 4: a changed file says so (R138b)
    rg -q 'Changed by lonewrt' "$FW/third_party/sms_tool/$f" ||
        die "$f is a changed file and lacks its 'Changed by lonewrt' notice (R138b)"
done
diff -r "${diff_args[@]}" "$UPSTREAM" "$FW/third_party/sms_tool" ||
    die "kept source differs from $COMMIT beyond $CHANGED; restore it before rebuilding (D474, D482)"
# The sandbox compiles a snapshot of the kept tree (checked above), never the upstream archive: the
# r2 package was once built from the archive and held none of the project's changes.
SOURCE=$(mktemp -d "$SDK_WORK/source.XXXXXX")
cp -a "$FW/third_party/sms_tool/." "$SOURCE/"
if [ ! -d "$SDK_WORK/$SDK_NAME" ]; then
    # Unpack aside, so an interrupted run never leaves a partial tree that passes for the SDK.
    unpack=$(mktemp -d "$SDK_WORK/unpack.XXXXXX")
    tar --zstd -xf "$SDK_WORK/downloads/$SDK_NAME.tar.zst" -C "$unpack"
    mv "$unpack/$SDK_NAME" "$SDK_WORK/$SDK_NAME"
    rmdir "$unpack"
fi
mkdir -p "$SDK_WORK/$SDK_NAME/package/sms-tool"
cp "$FW/tools/sms-tool/Makefile" "$SDK_WORK/$SDK_NAME/package/sms-tool/Makefile"
# No feed checkout is needed: the package has no dependencies beyond the SDK's libc.
cat >"$SDK_WORK/$SDK_NAME/.config" <<'CONFIG'
CONFIG_ALL=n
CONFIG_ALL_KMODS=n
CONFIG_ALL_NONSHARED=n
CONFIG_SIGNED_PACKAGES=n
CONFIG_PACKAGE_sms-tool=m
CONFIG
# The release SDK emits missing-feed and Kconfig warnings with no feeds installed.
# D474 keeps the SDK unchanged; those unrelated packages are not built.
sandbox make defconfig
sandbox make package/sms-tool/clean
sandbox make -j"${LW_JOBS:-2}" package/sms-tool/compile V=s BUILD_USER=builder BUILD_HOST=lonewrt
mapfile -t packages < <(rg --files "$SDK_WORK/$SDK_NAME/bin/packages" -g "$PACKAGE")
[ "${#packages[@]}" = 1 ] || die "expected one $PACKAGE in SDK bin/packages, found ${#packages[@]}"
# The package must hold the kept source's changes: unpack it with the SDK's own apk and look for the
# marker of the changed code, which the upstream archive lacks (R138d to R138f).
check=$(mktemp -d "$SDK_WORK/check.XXXXXX")
"$SDK_WORK/$SDK_NAME/staging_dir/host/bin/apk" extract --allow-untrusted --destination "$check" "${packages[0]}" >/dev/null
rg -a -q -F '"epoch"' "$check/usr/bin/sms_tool" ||
    die "the built sms_tool lacks the \"epoch\" field: it was not built from the kept source"
rm -rf -- "$check"
cp "${packages[0]}" "$LW_WORK/dl/extra/$PACKAGE"
(cd "$LW_WORK/dl/extra" && sha256sum "$PACKAGE") >"$SDK_WORK/$PACKAGE.sha256"
cat "$SDK_WORK/$PACKAGE.sha256"
echo "build-sms-tool: package $LW_WORK/dl/extra/$PACKAGE; checksum $SDK_WORK/$PACKAGE.sha256"

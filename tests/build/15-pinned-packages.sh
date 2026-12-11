#!/usr/bin/env bash
# SPEC R2a: the third-party .apk files reach the ImageBuilder only as deps.lst pins them. A scratch
# work folder with a stand-in ImageBuilder (a Makefile that does nothing) and small fake packages
# shows that an altered, a missing and an unlisted file, and two pins of one package, stop the build
# with the file's name before anything in packages/ changes; that earlier versions of the pinned
# packages are removed by exact package name and nothing else (modemband-5g is not modemband,
# libx-10.42 is not libx-16); and that the pinned set is copied. A good run ends at "produced no
# sysupgrade image", which proves the copy step passed.
# shellcheck source=tests/build/lib.bash
source "$(dirname "$0")/lib.bash"
scratch pinned
W=$SCRATCH/work
P=$SCRATCH/profiles
I=$SCRATCH/image
EXTRA=$W/dl/extra
PKG=$W/ib/packages
make_profiles "$P"
mkdir -p "$EXTRA" "$PKG" "$I"
fake_make_image >"$W/ib/Makefile"
# the build also derives qmi.sh from the uqmi package (R12d): a stand-in apk and package file
fake_qmi_ib "$W/ib"
export FAKE_QMI_SH=$FIX/fake-qmi.sh
fake_wc_pins
fake_odhcpd_pin

PINNED=(foo-2.0-r1.apk luci-app-foo-1.5-r3.apk modemband-20260806-r1.apk libx-16-10.42-r1.apk)
for f in "${PINNED[@]}"; do printf 'fake %s\n' "$f" >"$EXTRA/$f"; done
sum() { sha256sum "$1" | cut -d' ' -f1; }
{
    echo '# a comment line'
    echo 'ib 0000000000000000000000000000000000000000000000000000000000000000 dl/not-used.tar.zst https://example.invalid/x'
    echo
    for f in "${PINNED[@]}"; do echo "extra $(sum "$EXTRA/$f") dl/extra/$f https://example.invalid/$f"; done
} >"$SCRATCH/deps.lst"

# files the ImageBuilder ships, other packages whose names only start like a pinned one, and
# earlier versions of the pinned packages
STAY=(base-files-1718.apk foo-bar-1.0.apk foo-extra-1.0-r1.apk modemband-5g-1.0-r1.apk
    kmod-modemband-5.4-r1.apk libx-10.42-r1.apk README.md packages.adb)
GONE=(luci-app-foo-1.0-r1.apk foo-1.0-r1.apk foo-1.9-r2.apk modemband-20250101-r1.apk
    libx-16-9.0-r1.apk)
for f in "${STAY[@]}" "${GONE[@]}"; do printf 'ib %s\n' "$f" >"$PKG/$f"; done

# the pin of the qmi.sh derivation (R12e) is the sha256 of the package file of the run, as the
# tests' knob LW_QMI_SHA256 takes it; QMI_PIN_FILE names another file to pin
build() {
    LW_QMI_SHA256=${QMI_PIN-$(sum "${QMI_PIN_FILE:-$FIX/fake-qmi.sh}")} LW_WORK=$W LW_ROOTFS=$FW/work/dl/x86/rootfs LW_DEPS_LIST=${DEPS:-$SCRATCH/deps.lst} \
        LW_PROFILES=$P LW_IMAGE=$I "$FW/build.sh" generic
}

before=$(listing "$PKG")

# an altered file: named, and nothing in packages/ touched
cp -p "$EXTRA/foo-2.0-r1.apk" "$SCRATCH/foo.good"
printf 'x' >>"$EXTRA/foo-2.0-r1.apk"
expect_fail_with "foo-2.0-r1.apk does not match its sha256" build
[ "$(listing "$PKG")" = "$before" ] || fail "an altered package changed packages/"
cp -p "$SCRATCH/foo.good" "$EXTRA/foo-2.0-r1.apk"

# a missing file
mv "$EXTRA/luci-app-foo-1.5-r3.apk" "$SCRATCH/luci.good"
expect_fail_with "luci-app-foo-1.5-r3.apk is missing" build
[ "$(listing "$PKG")" = "$before" ] || fail "a missing package changed packages/"
mv "$SCRATCH/luci.good" "$EXTRA/luci-app-foo-1.5-r3.apk"

# a file that deps.lst does not list
printf 'stray\n' >"$EXTRA/stray-9.apk"
expect_fail_with "stray-9.apk is not listed in deps.lst" build
[ "$(listing "$PKG")" = "$before" ] || fail "a stray package changed packages/"
rm -f -- "$EXTRA/stray-9.apk"

# two pins of one package: an error that names both files, nothing changed
cp "$SCRATCH/deps.lst" "$SCRATCH/deps-twice.lst"
printf 'extra %s dl/extra/foo-2.1-r1.apk https://example.invalid/x\n' "$(sum "$EXTRA/foo-2.0-r1.apk")" \
    >>"$SCRATCH/deps-twice.lst"
err=$(DEPS=$SCRATCH/deps-twice.lst build 2>&1 || true)
grep -qF "pins foo twice: foo-2.0-r1.apk and foo-2.1-r1.apk" <<<"$err" ||
    fail "two pins of foo did not stop the build with both names: $err"
[ "$(listing "$PKG")" = "$before" ] || fail "two pins changed packages/"
# a pinned name that does not read as name-version is refused too
cp "$SCRATCH/deps.lst" "$SCRATCH/deps-odd.lst"
printf 'extra %s dl/extra/odd.apk https://example.invalid/x\n' "$(sum "$EXTRA/foo-2.0-r1.apk")" \
    >>"$SCRATCH/deps-odd.lst"
err=$(DEPS=$SCRATCH/deps-odd.lst build 2>&1 || true)
grep -qF "odd.apk in deps.lst does not read as name-version.apk" <<<"$err" ||
    fail "an unreadable pinned name was accepted: $err"

# R12d: a package file without the scan line stops the build before packages/ changes, with no image
grep -v -e --network-scan "$FIX/fake-qmi.sh" >"$SCRATCH/no-scan.sh"
FAKE_QMI_SH=$SCRATCH/no-scan.sh QMI_PIN_FILE=$SCRATCH/no-scan.sh expect_fail_with "qmi.sh of uqmi-1.0-r1.apk has 0 lines with --network-scan" build
[ "$(listing "$PKG")" = "$before" ] || fail "a missing scan line changed packages/"
[ -z "$(find "$I" -name '*.bin')" ] || fail "a missing scan line left an image"

# R148b: a missing setup anchor must stop the real build path, even with a matching pin.
sed 's/proto_qmi_setup()/proto_renamed_setup()/' "$FIX/fake-qmi.sh" >"$SCRATCH/no-setup.sh"
FAKE_QMI_SH=$SCRATCH/no-setup.sh QMI_PIN_FILE=$SCRATCH/no-setup.sh \
    expect_fail_with "has 0 lines equal to the anchor setup function" build
[ -z "$(find "$I" -name '*.bin')" ] || fail "a missing setup anchor left an image"

# R12e: a package file that is not the reviewed one (another sha256 than the pin) stops the build the
# same way, and so does a missing anchor of the edits (R12d)
FAKE_QMI_SH=$SCRATCH/no-scan.sh expect_fail_with "qmi.sh of uqmi-1.0-r1.apk has sha256 " build
[ "$(listing "$PKG")" = "$before" ] || fail "a package file of another sha256 changed packages/"
[ -z "$(find "$I" -name '*.bin')" ] || fail "a package file of another sha256 left an image"
grep -vxF $'\techo "Setting up $ifname"' "$FIX/fake-qmi.sh" >"$SCRATCH/no-anchor.sh"
FAKE_QMI_SH=$SCRATCH/no-anchor.sh QMI_PIN_FILE=$SCRATCH/no-anchor.sh \
    expect_fail_with "has 0 lines equal to the anchor end of the negotiation" build
[ "$(listing "$PKG")" = "$before" ] || fail "a missing anchor changed packages/"
[ -z "$(find "$I" -name '*.bin')" ] || fail "a missing anchor left an image"
QMI_PIN=0000000000000000000000000000000000000000000000000000000000000000 \
    expect_fail_with "the edits were reviewed against 0000" build

# R12g, D205: the knobs of the pins work only under the test suite. A build run any other way
# (LW_TESTS unset) with one of them set stops naming the variable, before packages/ changes and with
# no image, whatever the value, an empty one included; with none set the same build gets as far as the
# pin of the real package file
outside() {
    (
        unset LW_TESTS LW_QMI_SHA256 LW_WATCHCAT_SHA256 LW_WATCHCAT_INIT_SHA256 LW_ODHCPD_INIT_SHA256
        [ "$1" = - ] || export "$1=$2"
        shift 2
        LW_WORK=$W LW_ROOTFS=$FW/work/dl/x86/rootfs LW_DEPS_LIST=$SCRATCH/deps.lst LW_PROFILES=$P \
            LW_IMAGE=$I "$FW/build.sh" "$@"
    )
}
for knob in LW_QMI_SHA256 LW_WATCHCAT_SHA256 LW_WATCHCAT_INIT_SHA256 LW_ODHCPD_INIT_SHA256; do
    for value in "$(sum "$FIX/fake-qmi.sh")" ""; do
        expect_fail_with "$knob is set" outside "$knob" "$value" generic
        expect_fail_with "SPEC R12g" outside "$knob" "$value" generic
        [ "$(listing "$PKG")" = "$before" ] || fail "R12g: a build with $knob outside the tests changed packages/"
        [ -z "$(find "$I" -name '*.bin')" ] || fail "R12g: a build with $knob outside the tests left an image"
    done
done
expect_fail_with "LW_QMI_SHA256 is set" outside LW_QMI_SHA256 x --render-only generic "$SCRATCH/ro"
[ ! -e "$SCRATCH/ro" ] || fail "R12g: a refused build rendered an overlay"
expect_fail_with "the edits were reviewed against 073b855c" outside - - generic

# the right set: earlier versions of the pinned packages go by exact package name, the rest stays
expect_fail_with "ImageBuilder produced no sysupgrade image" build
for f in "${PINNED[@]}"; do
    cmp -s "$EXTRA/$f" "$PKG/$f" || fail "$f was not copied into packages/"
done
for f in "${GONE[@]}"; do
    [ ! -e "$PKG/$f" ] || fail "earlier version $f is still in packages/"
done
for f in "${STAY[@]}"; do
    [ "$(cat "$PKG/$f")" = "ib $f" ] || fail "the ImageBuilder's $f was removed or changed"
done
want=$((${#PINNED[@]} + ${#STAY[@]}))
[ "$(listing "$PKG" | wc -l)" = "$want" ] || fail "packages/ holds unexpected files: $(listing "$PKG" | tr '\n' ' ')"

# R12f: after make image, a pristine package file that is not the one the build derived from (the
# feed changed between the fetch and make image) stops the build, with no image
sed 's/sleep 3/sleep 4/' "$FIX/fake-qmi.sh" >"$SCRATCH/other-orig.sh"
FAKE_QMI_ORIG=$SCRATCH/other-orig.sh expect_fail_with "the package's file has sha256 " build
[ -z "$(find "$I" -name '*.bin')" ] || fail "a changed package file left an image"

# The installed stock odhcpd init must also match before the build can publish.
printf 'changed stock init\n' >"$SCRATCH/other-odhcpd-init"
FAKE_ODHCPD_INIT=$SCRATCH/other-odhcpd-init \
    expect_fail_with "stock /etc/init.d/odhcpd has sha256" build
[ -z "$(find "$I" -name '*.bin')" ] || fail "a changed odhcpd init left an image"

# the real list: every file it pins for the group is a plain name under dl/extra that reads as
# name-version, and no package is pinned twice
names=()
while read -r group _ path _; do
    [ "$group" = extra ] || continue
    [[ $path == dl/extra/*.apk ]] || fail "deps.lst pins $path in the group extra outside dl/extra"
    names+=("$(bash -c 'source "$1"; apk_name "$2"' _ "$FW/pinned-packages.sh" "$path")")
done < <(grep -v '^[[:space:]]*#' "$FW/deps.lst")
for nm in "${names[@]}"; do [ -n "$nm" ] || fail "deps.lst pins an .apk whose name does not parse"; done
[ "$(printf '%s\n' "${names[@]}" | sort | uniq -d | wc -l)" = 0 ] || fail "deps.lst pins a package twice"
echo ok

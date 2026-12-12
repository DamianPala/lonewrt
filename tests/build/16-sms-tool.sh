#!/usr/bin/env bash
# R138b, R2a: the project asset is pinned, and a verified cache works before publication.
# The release tag names the source and the package release (sms-tool-6d84013-r2, D482).
# shellcheck source=tests/build/lib.bash
source "$(dirname "$0")/lib.bash"
scratch sms-tool
mapfile -t rows < <(awk '$1 == "extra" && $3 ~ /\/sms-tool-/ {print}' "$FW/deps.lst")
[ "${#rows[@]}" = 1 ] || fail "R138b: expected one sms-tool extra pin"
read -r _ sum path url <<<"${rows[0]}"
file=${path##*/}
[ "$file" = 'sms-tool-2026.11.13~6d840134-r2.apk' ] || fail "R138b: expected the package release r2, got $file"
# GitHub stores an uploaded asset with the ~ of its name turned into a dot
[ "$url" = "https://github.com/DamianPala/lonewrt/releases/download/sms-tool-6d84013-r2/${file//\~/.}" ] ||
    fail "R138b: sms-tool must use the project release asset"
[ "$(sha256sum "$LW_WORK/$path" | cut -d' ' -f1)" = "$sum" ] ||
    fail "R138b: cached sms-tool differs from deps.lst (run tools/build-sms-tool.sh)"
# D482: the cached package holds the kept source's changes, not the upstream archive's code. Its binary
# is unpacked with the ImageBuilder's own apk and must carry the string of R138f; r2 was once built
# from the upstream archive, and only this check tells the two apart.
apk_tool=$LW_WORK/ib/staging_dir/host/bin/apk
[ -x "$apk_tool" ] || fail "R138f: no $apk_tool to unpack the package with (run ./fetch-deps.sh ib)"
mkdir -p "$SCRATCH/unpacked"
"$apk_tool" extract --allow-untrusted --destination "$SCRATCH/unpacked" "$LW_WORK/$path" >/dev/null 2>&1 ||
    fail "R138f: cannot unpack $path"
grep -aFq -- '"epoch"' "$SCRATCH/unpacked/usr/bin/sms_tool" ||
    fail "R138f: the sms_tool of $path has no \"epoch\" field: it was not built from third_party/sms_tool"
mkdir -p "$SCRATCH/bin" "$SCRATCH/work/dl/extra"
cp "$LW_WORK/$path" "$SCRATCH/work/$path"
printf '%s\n' "${rows[0]}" >"$SCRATCH/deps.lst"
cat >"$SCRATCH/bin/curl" <<'STUB'
#!/bin/sh
echo 'unexpected network download' >&2
exit 99
STUB
chmod +x "$SCRATCH/bin/curl"
fetch() {
    PATH="$SCRATCH/bin:$PATH" LW_WORK=$SCRATCH/work LW_DEPS_LIST=$SCRATCH/deps.lst \
        "$FW/fetch-deps.sh" extra
}
out=$(fetch 2>&1) || fail "R138b: cached package tried to download: $out"
[[ $out == *'1 present, 0 fetched'* ]] || fail "R138b: cache was not reused: $out"
printf 'altered' >>"$SCRATCH/work/$path"
expect_fail_with 'sha256 mismatch' fetch
# A missing, unpublished asset must fail rather than quietly using the feed's old version.
mv "$SCRATCH/work/$path" "$SCRATCH/altered.apk"
expect_fail_with 'download failed' fetch
echo "ok: sms-tool cache matches pin; offline hit, altered and missing asset checked"

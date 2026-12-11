#!/usr/bin/env bash
# R138b, R2a: the project asset is pinned, and a verified cache works before publication.
# shellcheck source=tests/build/lib.bash
source "$(dirname "$0")/lib.bash"
scratch sms-tool
mapfile -t rows < <(awk '$1 == "extra" && $3 ~ /\/sms-tool-/ {print}' "$FW/deps.lst")
[ "${#rows[@]}" = 1 ] || fail "R138b: expected one sms-tool extra pin"
read -r _ sum path url <<<"${rows[0]}"
file=${path##*/}
# GitHub stores an uploaded asset with the ~ of its name turned into a dot
[ "$url" = "https://github.com/DamianPala/lonewrt/releases/download/sms-tool-6d84013/${file//\~/.}" ] ||
    fail "R138b: sms-tool must use the project release asset"
[ "$(sha256sum "$LW_WORK/$path" | cut -d' ' -f1)" = "$sum" ] ||
    fail "R138b: cached sms-tool differs from deps.lst (run tools/build-sms-tool.sh)"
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

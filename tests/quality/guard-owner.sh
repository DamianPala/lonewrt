. /fw/tests/quality/helpers.inc
mkdir -p "$Q"
if ! chown 65534 "$Q" 2>/dev/null; then
    mkdir -p "$T/bin"
    printf '#!/bin/sh\necho "drwx------ 2 65534 0 0 Nov 29 00:00 %s"\n' "$Q" >"$T/bin/ls"
    chmod +x "$T/bin/ls"
    export PATH="$T/bin:$PATH"
fi
slow
run 3
moves 0
[ -z "$(/bin/ls -A "$Q")" ]
echo ok

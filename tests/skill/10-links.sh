#!/usr/bin/env bash
# SPEC R59d, R59f, R59: the agent skill is skills/lonewrt/SKILL.md with the frontmatter name lonewrt
# and a description, README.md and AGENTS.md link to it, and it keeps the commands and rules the
# spec asks for (the gates of a flash, the secret handed to GitHub on stdin, the 0600 copy). The check
# is also run on damaged scratch copies and must fail naming the culprit. R62: the porting guide
# docs/porting.md exists and README.md and AGENTS.md link to it.
# shellcheck source=tests/build/lib.bash
source "$(dirname "$0")/../build/lib.bash"
scratch skilllinks
SKILL=skills/lonewrt/SKILL.md

# check_tree DIR: the checks, against the files of DIR; prints the first problem and returns 1
check_tree() {
    local d=$1 f=$1/$SKILL phrase
    [ -f "$f" ] || { echo "R59d: $SKILL is missing"; return 1; }
    [ "$(sed -n 1p "$f")" = '---' ] || { echo "R59d: $SKILL does not start with frontmatter"; return 1; }
    local front
    front=$(awk 'NR == 1 { next } /^---$/ { exit } { print }' "$f")
    grep -qx 'name: lonewrt' <<<"$front" || { echo "R59d: frontmatter lacks 'name: lonewrt'"; return 1; }
    grep -qE '^description: ".{40,}' <<<"$front" || { echo "R59d: frontmatter has no description"; return 1; }
    grep -qF "](${SKILL})" "$d/README.md" || { echo "R59d: README.md does not link to $SKILL"; return 1; }
    grep -qF "](${SKILL})" "$d/AGENTS.md" || { echo "R59f: AGENTS.md does not link to $SKILL"; return 1; }
    grep -qF 'agent skill' "$d/AGENTS.md" || { echo "R59f: AGENTS.md does not name the agent skill"; return 1; }
    # the rules and commands of R59 to R59g that an agent must find in the file
    # shellcheck disable=SC2016  # the backticks are text of the skill, not a command
    for phrase in 'install -m 0600' './fetch-deps.sh' './build.sh <name>' 'explicit yes' 'sysupgrade -b' \
        'scp -O' 'sysupgrade -T' 'sysupgrade -n' 'someone is at the router' 'gh secret set LW_PROFILE' \
        'gh repo create' '--template DamianPala/lonewrt-build' '--private' 'ssh-keygen -R' \
        'Never set the `test` input' 'No secret value ever reaches the chat' 'file-reading tool' \
        'Recovery'; do
        grep -qF -- "$phrase" "$f" || { echo "R59: $SKILL lacks '$phrase'"; return 1; }
    done
    # R147, R147a: the guard's page is linked from the README, and the skill makes a change over SSH under the guard
    grep -qF '](docs/guard.md)' "$d/README.md" || { echo "R147: README.md does not link to docs/guard.md"; return 1; }
    [ -f "$d/docs/guard.md" ] || { echo "R147: docs/guard.md is missing"; return 1; }
    for phrase in 'lw-guard start' 'lw-guard ok' 'ControlPath=none' '`apk`'; do
        grep -qF -- "$phrase" "$f" || { echo "R147a: $SKILL lacks '$phrase'"; return 1; }
    done
    for phrase in 'ControlPath=none' 'lw-guard undo' 'apk'; do
        grep -qF -- "$phrase" "$d/docs/guard.md" || { echo "R147: docs/guard.md lacks '$phrase'"; return 1; }
    done
    # R59h: the Tailscale archive carries the presence history; R59i: the flash question warns about it
    grep -qF 'echo etc/lw-presence)' "$f" || { echo "R59h: $SKILL lacks the presence history in the Tailscale archive"; return 1; }
    grep -qF 'erases the presence history and the home or guest settings' "$f" || { echo "R59i: $SKILL lacks the presence warning of the flash question"; return 1; }
    # R59j: enabling paid remote commands needs an explanation and the person's yes.
    # shellcheck disable=SC2016  # the backticks are literal skill text
    for phrase in 'Before setting `SMS_REMOTE_SIM` to `1`' \
        "set it only after the person's yes" 'forges an admin number' '30 SMS a day'; do
        grep -qF -- "$phrase" "$f" || { echo "R59j: $SKILL lacks '$phrase'"; return 1; }
    done
    # a secret is never given in an argument of the secret command
    ! grep -qE 'gh secret set LW_PROFILE.*(--body|-b )' "$f" || { echo "R59g: the skill sends the secret in an argument"; return 1; }
    return 0
}

out=$(check_tree "$FW") || fail "$out"

# R59h: both copies of the archive command use the same optional files and directories.
for f in "$SKILL" docs/tailscale.md; do
    archive=$(awk '/tar -czf "\$archive" -C \/ etc\/tailscale/,/&&$/ { print }' "$FW/$f")
    for entry in f:root/.ash_history d:etc/lw-presence f:etc/config/lw_state \
        f:etc/lw-notify/devnames f:etc/lw-notify/names f:etc/lw-notify/data-since \
        f:etc/lw-notify/no-2g f:etc/lw-notify/started d:etc/nlbwmon f:root/openwrt.log d:root/log d:root/sms-archive; do
        path=${entry#*:}
        grep -qF "\$(test -${entry%:*} /$path && echo $path)" <<<"$archive" ||
            fail "R59h: $f lacks the optional archive member $path"
    done
    grep -qxF "ssh root@<router> 'nlbw -c commit >/dev/null 2>&1 || :" "$FW/$f" ||
        fail "R59h: $f must attempt a database commit before archiving"
done

# R62: the porting guide exists, and README.md and AGENTS.md link to it
[ -f "$FW/docs/porting.md" ] || fail "R62: docs/porting.md is missing"
for f in README.md AGENTS.md; do
    grep -qF '](docs/porting.md)' "$FW/$f" || fail "R62: $f does not link to docs/porting.md"
done

# expect_refused TREE-CHANGE MESSAGE: a copy of the three files with one change must fail the check
mkdir -p "$SCRATCH/t/skills/lonewrt" "$SCRATCH/t/docs"
refused=0
damaged() { # damaged MESSAGE FILE SED-ARGS...
    local message=$1 file=$2 got
    shift 2
    cp "$FW/README.md" "$FW/AGENTS.md" "$SCRATCH/t/"
    cp "$FW/$SKILL" "$SCRATCH/t/$SKILL"
    cp "$FW/docs/guard.md" "$SCRATCH/t/docs/guard.md"
    sed -i "$@" "$SCRATCH/t/$file"
    refused=$((refused + 1))
    if got=$(check_tree "$SCRATCH/t"); then fail "the check passed although '$message' was expected"; fi
    grep -qF -- "$message" <<<"$got" || fail "the check said '$got', not '$message'"
}
damaged "frontmatter lacks 'name: lonewrt'" "$SKILL" 's/^name: lonewrt$/name: other/'
damaged "README.md does not link" README.md 's|](skills/lonewrt/SKILL.md)|](docs/x.md)|g'
damaged "AGENTS.md does not link" AGENTS.md 's|](skills/lonewrt/SKILL.md)|](docs/x.md)|g'
damaged "lacks 'sysupgrade -T'" "$SKILL" 's/sysupgrade -T/sysupgrade -X/g'
damaged "lacks 'someone is at the router'" "$SKILL" 's/someone is at the router/anyone/g'
damaged "sends the secret in an argument" "$SKILL" 's|gh secret set LW_PROFILE --repo <owner>/<repo> <|gh secret set LW_PROFILE --body x <|'
damaged "R147: README.md does not link" README.md 's|](docs/guard.md)|](docs/x.md)|g'
damaged "R147a: $SKILL lacks 'ControlPath=none'" "$SKILL" 's/ControlPath=none/ControlPath=yes/g'
damaged "R147a: $SKILL lacks 'lw-guard start'" "$SKILL" 's/lw-guard start/lw-guard begin/g'
damaged "R147a: $SKILL lacks 'lw-guard ok'" "$SKILL" 's/lw-guard ok/lw-guard yes/g'
damaged "R147a: $SKILL lacks '\`apk\`'" "$SKILL" 's/`apk`/the package tool/g'
damaged "R59h:" "$SKILL" 's|echo etc/lw-presence)|echo etc/lw-presence-x)|'
damaged "R59i:" "$SKILL" 's/erases the presence history and the home or guest settings/erases a history/'
# shellcheck disable=SC2016  # the backticks are literal skill text
damaged "R59j:" "$SKILL" '/Before setting `SMS_REMOTE_SIM` to `1`/,/Try the commands once at the router/d'
damaged "R59j:" "$SKILL" "s/set it only after the person's yes/set it automatically/"
echo "skill file, links and rules ok; $refused damaged copies refused"

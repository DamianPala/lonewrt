. /fw/tests/quality/auto.inc
case $1 in
    negotiation) attempt=1140; prior_writes=''; prior_state='0 -' ;;
    reservation)
        attempt=1200; prior_writes=1140; prior_state='1140 refused'
        echo error >"$T/baseline-answer"
        ;;
esac
export LW_JOURNAL_MARK="$1" LW_JOURNAL_AT="$attempt"
cat >"$T/tick-hook" <<'HOOK'
if [ "$now" = 1140 ]; then uci set network.wwan.modes=all; fi
HOOK
mkdir -p "$T/bin"
cat >"$T/bin/mv" <<'MOVE'
#!/bin/sh
for dest do :; done
/bin/mv "$@" || exit "$?"
[ "$dest" = /var/run/lw-quality/record ] || exit 0
[ ! -f "$LW_TEST/journal-mark" ] || exit 0
if awk -v attempt="$LW_JOURNAL_AT" '$6=="due" && $9==attempt {found=1}
    END {exit !found}' "$dest"; then
    case $LW_JOURNAL_MARK in
        negotiation) mark=/var/run/lw-family/negotiating ;;
        reservation) mark=/var/run/lw-linkwatch/v4reserve ;;
    esac
    mkdir -p "${mark%/*}"
    printf '%s\n' "$((LW_JOURNAL_AT + 40))" >"$mark"
    : >"$LW_TEST/journal-mark"
fi
MOVE
chmod +x "$T/bin/mv"
export PATH="$T/bin:$PATH"

auto_run "$((attempt + 10))"
[ -f "$T/journal-mark" ] || lw_fail 'mark was never published during journalling'
lw_expect_eq "$(baseline)" "$prior_writes" 'no send when a mark appeared during the journal write'
has_record
lw_expect_eq "$(awk '{print $9, $18}' "$Q/record")" "$prior_state" 'prior attempt state preserved'
if [ "$1" = reservation ]; then rm "$T/baseline-answer"; fi
auto_run "$((attempt + 60))"
lw_expect_eq "$(baseline | tail -n 1)" "$((attempt + 40))" 'first pass after the mark expired'
lw_expect_eq "$(baseline | wc -l)" "$([ -n "$prior_writes" ] && echo 2 || echo 1)" 'restore count'
no_record
mask_is 80004
echo ok

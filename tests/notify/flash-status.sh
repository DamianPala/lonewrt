# R104l, R39c: /status gives the free space of the overlay in the Tech line, in both languages, and a
# short line of its own only when less than 384 KiB are free and the guard's cleaning has left it so
# (its marker in RAM says how much was free after the cleaning). Every figure comes from df.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc
notify_setup 7.50
lw_uptime_set 1140
lw_net up down
sig_line -86dBm 4.6dB
wifi_set 2 1
passes 2

status() {
    tg_push "$TG_CHAT" /status
    pass
    last_text
}
tech_of() { printf '%s\n' "$1" | grep -m 1 '^<blockquote>Tech:' | sed 's/^.*handshake [^·]*· //; s/<\/blockquote>$//'; }
has_low() { printf '%s\n' "$1" | grep -c '💾' || :; }
LOW_EN='💾 The router'"'"'s storage is almost full, even after clearing old logs. Remove programs you installed yourself.'

# the figure: megabytes with one decimal from 1 MB up, kilobytes below, unknown without a df
lw_df_free 3300
lw_expect_eq "$(tech_of "$(status)")" "free flash 3.2 MB" "3300 KiB"
lw_df_free 1024
lw_expect_eq "$(tech_of "$(status)")" "free flash 1.0 MB" "1024 KiB"
lw_df_free 1023
lw_expect_eq "$(tech_of "$(status)")" "free flash 1023 KB" "1023 KiB"
lw_df_free 612
lw_expect_eq "$(tech_of "$(status)")" "free flash 612 KB" "612 KiB"
for a in fail garbage empty; do
    lw_df_free "$a"
    lw_expect_eq "$(tech_of "$(status)")" "free flash unknown" "df '$a'"
done

# the line of its own: under 384 KiB now, and the guard's marker says it stayed so after cleaning
lw_df_free 300
s=$(status)
lw_expect_eq "$(has_low "$s")" 0 "300 KiB and no marker: the guard has not cleaned yet"
echo "900 300" >/tmp/lw-space.cooldown
s=$(status)
lw_expect_eq "$(has_low "$s")" 1 "300 KiB after the cleaning"
lw_expect_eq "$(printf '%s\n' "$s" | grep '💾')" "$LOW_EN" "the line"
# it stands above the "Up" line and under the lines of the data, as the other optional lines
lw_expect_eq "$(printf '%s\n' "$s" | sed -n '/💾/{n;p}' | grep -c '^⏱ Up')" 1 "the Up line follows"
lw_df_free 400
lw_expect_eq "$(has_low "$(status)")" 0 "400 KiB now, 300 in the marker"
lw_df_free 300
echo "900 500" >/tmp/lw-space.cooldown
lw_expect_eq "$(has_low "$(status)")" 0 "300 KiB now, 500 after the cleaning"
echo "900 383" >/tmp/lw-space.cooldown
lw_df_free 383
lw_expect_eq "$(has_low "$(status)")" 1 "383 KiB"
lw_df_free 384
echo "900 384" >/tmp/lw-space.cooldown
lw_expect_eq "$(has_low "$(status)")" 0 "384 KiB is not low"
lw_df_free fail
lw_expect_eq "$(has_low "$(status)")" 0 "no reading, no line"
echo "garbage" >/tmp/lw-space.cooldown
lw_df_free 300
lw_expect_eq "$(has_low "$(status)")" 0 "a marker that is no number"
rm -f /tmp/lw-space.cooldown

# Polish: the same figures and the line in Polish
[ -e /etc/config/lw_state ] || (umask 077 && : >/etc/config/lw_state)
uci -q set lw_state.settings=settings
uci -q set lw_state.settings.lang=pl
uci -q commit lw_state
pass
lw_df_free 3300
lw_expect_eq "$(tech_of "$(status)")" "wolny flash 3.2 MB" "pl: 3300 KiB"
lw_df_free 612
lw_expect_eq "$(tech_of "$(status)")" "wolny flash 612 KB" "pl: 612 KiB"
lw_df_free fail
lw_expect_eq "$(tech_of "$(status)")" "wolny flash brak danych" "pl: no reading"
lw_df_free 300
echo "900 300" >/tmp/lw-space.cooldown
lw_expect_eq "$(status | grep '💾')" "💾 Pamięć routera jest prawie pełna, mimo czyszczenia starych logów. Usuń programy doinstalowane ręcznie." "pl: the line"
lw_df_free 4000
lw_expect_eq "$(has_low "$(status)")" 0 "pl: no line with room"
echo ok

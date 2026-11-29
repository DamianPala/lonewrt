. /fw/tests/quality/helpers.inc
run 1500
lw_expect_eq "$(wc -l <"$Q/rounds")" 1440 "bounded rounds"
lw_expect_eq "$(head -n 1 "$Q/rounds" | cut -d' ' -f1)" 4600 "oldest retained round"
lw_expect_eq "$(tail -n 1 "$Q/rounds" | cut -d' ' -f1)" 90940 "latest round"
echo ok

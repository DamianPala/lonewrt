# R12, R95, R96a: build, normalize and subtract from a 64-bit band mask.
. /fw/tests/lib.sh
. /fw/tests/modem/helpers.inc
modem_setup
. /usr/lib/lw/bands.sh

lw_expect_eq "$(lw_bands_mask 1,3,8,20,28,32)" 88080085 "profile mask"
lw_expect_eq "$(lw_bands_mask 01,64)" 8000000000000001 "range endpoints"
lw_expect_eq "$(lw_bands_mask '08, 20')" 80080 "mask with spaces and zeros"
lw_expect_eq "$(lw_bands_mask 64)" 8000000000000000 "band 64"
for invalid in '' ',,' 0 65 1.5 -1 1,b 999999999999999999999; do
    ! lw_bands_mask "$invalid" || lw_fail "accepted invalid band list '$invalid'"
done

lw_expect_eq "$(lw_bands_norm 000aBc)" ABC "normalized mask"
lw_expect_eq "$(lw_bands_norm 0000)" 0 "zero mask"
for invalid in '' 88080085,x zz ' abc' 'a b'; do
    ! lw_bands_norm "$invalid" || lw_fail "accepted invalid mask '$invalid'"
done

lw_expect_eq "$(lw_bands_without 88080085 32)" 8080085 "without band 32"
lw_expect_eq "$(lw_bands_without 8000000000000001 64)" 1 "without band 64"
lw_expect_eq "$(lw_bands_without 8000000000000001 1)" 8000000000000000 "without band 1"
! lw_bands_without 5 2 || lw_fail "accepted absent band"
! lw_bands_without 4 3 || lw_fail "removed last band"
echo ok

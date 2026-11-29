. /fw/tests/quality/helpers.inc
mkdir -p /tmp/elsewhere /var/run
ln -s /tmp/elsewhere "$Q"
slow
run 3
moves 0
[ -z "$(ls -A /tmp/elsewhere)" ]
echo ok

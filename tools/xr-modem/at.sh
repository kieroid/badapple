#!/bin/sh
# at.sh DEV CMD...: send AT commands on one fd, print replies
d=$1; shift
exec 3<>$d || exit 1
cat <&3 > /tmp/at.out 2>&1 & p=$!
for c in "$@"; do printf '%s\r' "$c" >&3; sleep 1; done
sleep 1; kill $p; exec 3>&-; cat -v /tmp/at.out

#!/bin/sh
# Remove the pre-NetworkManager FCC unlock hook, keeping the dispatcher.
#
#   sudo sh uninstall-boot-unlock.sh
#
# Restores /etc/rc.d/rc.M from /etc/rc.d/rc.M.orig-wwanfcc and deletes
# /etc/rc.d/rc.wwanfcc.  The ModemManager dispatcher is not touched; use
# restore-fcc.sh to put the stock dispatcher back as well.

set -eu

RC=/etc/rc.d/rc.wwanfcc
RCMM=/etc/rc.d/rc.M
BAK="$RCMM.orig-wwanfcc"

[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }

if [ -f "$BAK" ]; then
    cp -p "$BAK" "$RCMM"
    chmod 0755 "$RCMM"
    echo "restored $RCMM from $BAK"
else
    echo "no $BAK; leaving $RCMM unchanged"
fi

rm -f "$RC"
echo "removed $RC"

sh -n "$RCMM" && echo "$RCMM syntax OK"

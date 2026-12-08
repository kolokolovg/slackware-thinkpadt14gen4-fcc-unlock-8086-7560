#!/bin/sh
# Restore the stock 8086:7560 FCC dispatcher from the .orig backup made by
# install-boot-unlock.sh (or by the previous setup).
# Run as root:  sudo sh restore-fcc.sh
FCC=/etc/ModemManager/fcc-unlock.d/8086:7560
set -e
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
[ -f "$FCC.orig" ] || { echo "no backup at $FCC.orig"; exit 1; }
install -m 0755 -o root -g root "$FCC.orig" "$FCC"
echo "restored $FCC from $FCC.orig"
pkill -x ModemManager || true
sleep 2
mmcli -L 2>&1 || true

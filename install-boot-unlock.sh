#!/bin/sh
# Install the pre-NetworkManager FCC unlock hook (Slackware SysV rc.d).
#
#   sudo sh install-boot-unlock.sh
#
# Installs:
#   /etc/ModemManager/fcc-unlock.d/8086:7560   dispatcher with at+cfun=1 and
#                                               a configurable AT timeout
#   /etc/rc.d/rc.wwanfcc                        boot-time unlock hook
#   /etc/rc.d/rc.M                              call the hook before
#                                               NetworkManager starts
#
# The original rc.M is saved as /etc/rc.d/rc.M.orig-wwanfcc and can be put
# back with uninstall-boot-unlock.sh.

set -eu

SRC=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
FCC=/etc/ModemManager/fcc-unlock.d/8086:7560
RC=/etc/rc.d/rc.wwanfcc
RCMM=/etc/rc.d/rc.M
MARK='rc.wwanfcc'

[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
[ -f "$SRC/fcc-unlock.d/8086:7560" ] || { echo "missing $SRC/fcc-unlock.d/8086:7560"; exit 1; }
[ -f "$SRC/rc.wwanfcc" ] || { echo "missing $SRC/rc.wwanfcc"; exit 1; }
[ -f "$RCMM" ] || { echo "$RCMM not found; this is not a SysV Slackware system"; exit 1; }

# 1. Dispatcher: same Lenovo sequence, now with FCC_AT_TIMEOUT support.
if [ -f "$FCC" ] && [ ! -f "$FCC.orig" ]; then
    cp -p "$FCC" "$FCC.orig"
    echo "saved existing dispatcher as $FCC.orig"
fi
install -m 0755 -o root -g root "$SRC/fcc-unlock.d/8086:7560" "$FCC"
echo "installed $FCC"

# 2. Boot-time hook.
install -m 0755 -o root -g root "$SRC/rc.wwanfcc" "$RC"
echo "installed $RC"

# 3. Call the hook from rc.M, directly before NetworkManager.
if grep -q "$MARK" "$RCMM"; then
    echo "$RCMM is already hooked"
else
    # Back up the current rc.M, not an older copy: a Slackware update may have
    # replaced it since the previous install.
    cp -p "$RCMM" "$RCMM.orig-wwanfcc"
    awk '
        /^# Start wicd or networkmanager:/ && !done {
            print "# Unlock the WWAN FCC lock before any daemon powers the modem up."
            print "if [ -x /etc/rc.d/rc.wwanfcc ]; then"
            print "  /etc/rc.d/rc.wwanfcc start"
            print "fi"
            print ""
            done = 1
        }
        { print }
    ' "$RCMM.orig-wwanfcc" > "$RCMM"
    chmod 0755 "$RCMM"
    if ! grep -q "$MARK" "$RCMM"; then
        echo "$RCMM does not contain the expected '# Start wicd or networkmanager:' anchor." >&2
        echo "The stock rc.M may have changed; restoring it from backup." >&2
        echo "Add the hook manually before NetworkManager, or update the anchor in this script." >&2
        cp -p "$RCMM.orig-wwanfcc" "$RCMM"
        exit 1
    fi
    echo "hooked $RCMM (backup: $RCMM.orig-wwanfcc)"
fi

# 4. Sanity check.
sh -n "$RC" || { echo "$RC has a syntax error"; exit 1; }
sh -n "$RCMM" || { echo "$RCMM has a syntax error"; exit 1; }
echo
echo "dispatcher:"
sha256sum "$FCC"
echo "rc.M hook:"
grep -n -B1 -A3 "$MARK" "$RCMM"
echo
echo "Done. Reboot and check the modem with:"
echo "  mmcli -L && mmcli -m 0"

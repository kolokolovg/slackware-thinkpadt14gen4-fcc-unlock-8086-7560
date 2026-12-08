#!/bin/sh
#
# check-wwan-fix.sh
#
# Verify that the WWAN FCC unlock fix is intact after Slackware package or
# kernel updates.  Safe to run as a normal user, but root can read more logs.
#
#   sh check-wwan-fix.sh
#
# Exit status: 0 if every required check passed, 1 otherwise.

PATH=/sbin:/usr/sbin:/bin:/usr/bin
FCC=/etc/ModemManager/fcc-unlock.d/8086:7560
RC=/etc/rc.d/rc.wwanfcc
RCMM=/etc/rc.d/rc.M
EXPECTED_FCC_SHA=b2f69648c5a509480cbdc7680176813ec19f61c6d77e2f45932900594b99da82
FAIL=0

ok()   { printf 'PASS  %s\n' "$*"; }
bad()  { printf 'FAIL  %s\n' "$*"; FAIL=$((FAIL + 1)); }
warn() { printf 'WARN  %s\n' "$*"; }

echo "== versions =="
printf 'kernel: '; uname -r
if [ -r /etc/slackware-version ]; then
    printf 'slackware: '; cat /etc/slackware-version
fi
if command -v mmcli >/dev/null 2>&1; then
    printf 'modemmanager: '; mmcli --version 2>&1 | head -1
fi

echo
echo "== modem and iosm driver =="
MODEM_FOUND=0
for dev in /sys/bus/pci/devices/*; do
    [ -e "$dev" ] || continue
    [ "$(cat "$dev/vendor" 2>/dev/null)" = 0x8086 ] || continue
    [ "$(cat "$dev/device" 2>/dev/null)" = 0x7560 ] || continue
    MODEM_FOUND=1
    drv="$(readlink -f "$dev/driver" 2>/dev/null)"
    if [ "$drv" = /sys/bus/pci/drivers/iosm ]; then
        ok "modem $dev is bound to iosm"
    else
        bad "modem $dev driver is '${drv:-none}', expected iosm"
    fi
done
[ "$MODEM_FOUND" = 1 ] || bad "Intel 8086:7560 modem not found"

echo
echo "== wwan ports =="
AT_FOUND=''
for typefile in /sys/class/wwan/*/type; do
    [ -e "$typefile" ] || continue
    name="${typefile%/type}"
    name="${name##*/}"
    printf '  %s: %s\n' "$name" "$(cat "$typefile" 2>/dev/null)"
    [ "$(cat "$typefile" 2>/dev/null)" = AT ] && [ -z "$AT_FOUND" ] && AT_FOUND="$name"
done
[ -n "$AT_FOUND" ] && ok "AT port present: $AT_FOUND" || bad "no wwan AT port"

echo
echo "== FCC dispatcher =="
if [ -x "$FCC" ]; then
    ok "$FCC is installed and executable"
else
    bad "$FCC is missing or not executable; run install-boot-unlock.sh"
fi
if grep -q 'at+cfun=1' "$FCC" 2>/dev/null; then
    ok "dispatcher contains the vendor at+cfun=1 step"
else
    bad "dispatcher is stock (no at+cfun=1); run install-boot-unlock.sh"
fi
if grep -q 'FCC_AT_TIMEOUT' "$FCC" 2>/dev/null; then
    ok "dispatcher supports FCC_AT_TIMEOUT"
else
    warn "dispatcher has no FCC_AT_TIMEOUT support (older version)"
fi
ACTUAL_FCC_SHA="$(sha256sum "$FCC" 2>/dev/null | cut -d' ' -f1)"
if [ "$ACTUAL_FCC_SHA" = "$EXPECTED_FCC_SHA" ]; then
    ok "dispatcher sha256 matches the expected patched version"
else
    bad "dispatcher sha256 is ${ACTUAL_FCC_SHA:-unreadable}, expected $EXPECTED_FCC_SHA; run install-boot-unlock.sh"
fi

echo
echo "== boot hook =="
if [ -x "$RC" ]; then
    ok "$RC is installed and executable"
else
    bad "$RC is missing or not executable; run install-boot-unlock.sh"
fi
if grep -q 'find_ports' "$RC" 2>/dev/null; then
    ok "boot hook discovers wwan ports dynamically"
else
    warn "boot hook does not use find_ports(); older version, re-run install-boot-unlock.sh"
fi
if grep -q 'rc.wwanfcc' "$RCMM" 2>/dev/null; then
    ok "rc.M calls rc.wwanfcc before NetworkManager"
else
    bad "rc.M hook is missing; run install-boot-unlock.sh"
fi
if sh -n "$RCMM" 2>/dev/null; then
    ok "rc.M syntax is valid"
else
    bad "rc.M has a syntax error"
fi
[ -f "$RCMM.orig-wwanfcc" ] && ok "rc.M backup exists: $RCMM.orig-wwanfcc" \
    || warn "no $RCMM.orig-wwanfcc backup"
if [ -f "$RCMM.new" ]; then
    warn "$RCMM.new exists (from a sysvinit-scripts update); do not copy it over rc.M without re-running install-boot-unlock.sh"
fi

echo
echo "== rfkill =="
RADIO_FOUND=0
for d in /sys/class/rfkill/rfkill*; do
    [ -e "$d" ] || continue
    [ "$(cat "$d/type" 2>/dev/null)" = wwan ] || continue
    RADIO_FOUND=1
    soft="$(cat "$d/soft" 2>/dev/null)"
    hard="$(cat "$d/hard" 2>/dev/null)"
    if [ "$soft" = 0 ] && [ "$hard" = 0 ]; then
        ok "wwan rfkill is unblocked"
    else
        bad "wwan rfkill is blocked (soft=$soft hard=$hard)"
    fi
done
[ "$RADIO_FOUND" = 1 ] || warn "no wwan rfkill switch found"

echo
echo "== ModemManager =="
if timeout 10 mmcli -L >/dev/null 2>&1; then
    ok "ModemManager is reachable"
    STATE="$(timeout 10 mmcli -m 0 2>/dev/null | sed -n 's/.*state: *//p' | head -1 | sed 's/\x1b\[[0-9;]*m//g')"
    if [ -n "$STATE" ]; then
        case "$STATE" in
            disabled) bad "modem state is disabled" ;;
            failed)   bad "modem state is failed" ;;
            *)        ok "modem state is $STATE" ;;
        esac
    else
        warn "could not read modem state"
    fi
else
    warn "ModemManager is not running (normal before login?); cannot check modem state"
fi

echo
echo "== last boot-hook log line =="
LINE="$(grep -h 'wwan-fcc: FCC unlock succeeded' /var/log/messages /var/log/syslog 2>/dev/null | tail -1)"
if [ -n "$LINE" ]; then
    ok "$LINE"
else
    warn "no 'wwan-fcc: FCC unlock succeeded' line in readable logs (run as root to read /var/log/messages)"
fi

echo
if [ "$FAIL" -eq 0 ]; then
    echo "RESULT: all required checks passed"
    exit 0
fi
echo "RESULT: $FAIL required check(s) failed"
exit 1

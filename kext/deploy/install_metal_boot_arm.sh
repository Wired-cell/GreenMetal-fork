#!/bin/bash
# Installs the bounded boot-time Metal-plugin arm helper. Run as root.
set -u
D=$(cd "$(dirname "$0")" && pwd)
HELPER=/Library/PrivilegedHelperTools/local.maxwell.arm-metal-at-boot
PLIST=/Library/LaunchDaemons/local.maxwell.arm-metal-at-boot.plist
LABEL=system/local.maxwell.arm-metal-at-boot

[ "$(id -u)" -eq 0 ] || { echo "needs root (sudo)"; exit 2; }
[ -f "$D/arm_metal_at_boot.sh" ] && [ -f "$D/local.maxwell.arm-metal-at-boot.plist" ] || {
  echo "missing boot-arm helper or LaunchDaemon plist beside $0"; exit 1;
}
install -d -o root -g wheel -m 755 /Library/PrivilegedHelperTools /Library/LaunchDaemons
install -o root -g wheel -m 755 "$D/arm_metal_at_boot.sh" "$HELPER" || exit 1
install -o root -g wheel -m 644 "$D/local.maxwell.arm-metal-at-boot.plist" "$PLIST" || exit 1
/usr/bin/plutil -lint "$PLIST" || exit 1
/bin/launchctl enable "$LABEL" >/dev/null 2>&1 || true
/bin/launchctl bootout system "$PLIST" >/dev/null 2>&1 || true
/bin/launchctl bootstrap system "$PLIST" || {
  echo "could not bootstrap $LABEL (files remain installed)"; exit 1;
}
echo "Installed $LABEL. It waits up to 300 seconds for NVAccel or nvAccelerator,"
echo "arms only the Metal plugin, and never restarts WindowServer."
echo "Log: /var/log/greenmetal-metal-arm.log"

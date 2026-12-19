#!/bin/bash
set -u
PLIST=/Library/LaunchDaemons/local.maxwell.metal-desktop-at-boot.plist
[ "$(id -u)" -eq 0 ] || { echo "needs root (sudo)"; exit 2; }
/bin/launchctl bootout system "$PLIST" >/dev/null 2>&1 || true
rm -f "$PLIST" /usr/local/libexec/maxwell/metal_desktop_at_boot.sh /usr/local/libexec/maxwell/5_metal_windowserver.sh
echo "Removed the boot-time Metal desktop job. Current WindowServer state is unchanged."

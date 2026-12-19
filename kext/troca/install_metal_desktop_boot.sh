#!/bin/bash
# Install one-shot legacy Metal WindowServer activation at boot. Run after stage two/update.
set -u
D=$(cd "$(dirname "$0")" && pwd)
DEST=/usr/local/libexec/maxwell
PLIST=/Library/LaunchDaemons/local.maxwell.metal-desktop-at-boot.plist
LABEL=system/local.maxwell.metal-desktop-at-boot
[ "$(id -u)" -eq 0 ] || { echo "needs root (sudo)"; exit 2; }
[ -f "$D/metal_desktop_at_boot.sh" ] && [ -f "$D/5_metal_windowserver.sh" ] && [ -f "$D/local.maxwell.metal-desktop-at-boot.plist" ] || {
  echo "missing boot compositor helper, switch script or plist"; exit 1;
}
install -d -o root -g wheel -m 755 "$DEST" /Library/LaunchDaemons
install -o root -g wheel -m 755 "$D/metal_desktop_at_boot.sh" "$DEST/metal_desktop_at_boot.sh" || exit 1
install -o root -g wheel -m 755 "$D/5_metal_windowserver.sh" "$DEST/5_metal_windowserver.sh" || exit 1
install -o root -g wheel -m 644 "$D/local.maxwell.metal-desktop-at-boot.plist" "$PLIST" || exit 1
/usr/bin/plutil -lint "$PLIST" || exit 1
/bin/launchctl enable "$LABEL" >/dev/null 2>&1 || true
/bin/launchctl bootout system "$PLIST" >/dev/null 2>&1 || true
/bin/launchctl bootstrap system "$PLIST" || {
  echo "could not bootstrap $LABEL (files remain installed)"; exit 1;
}
echo "Installed $LABEL. On the next boot it waits for NVAccel + MaxwellFB to be open"
echo "by WindowServer, then performs one legacy Metal compositor switch."
echo "It does not enable IOPresentment/zero-copy and will not retry a failed WindowServer restart."
echo "Log: /var/log/greenmetal-desktop-boot.log"

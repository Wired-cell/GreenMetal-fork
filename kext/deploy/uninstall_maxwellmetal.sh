#!/bin/bash
# Remove MaxwellMetal and restore the prior AuxKC and prior plugin bundle.
set -euo pipefail
KC=/Library/KernelCollections/AuxiliaryKernelExtensions.kc
GB=/Library/GPUBundles
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo." >&2; exit 2; }
PLIST=/Library/LaunchDaemons/local.maxwell.arm-metal-at-boot.plist
launchctl bootout system "$PLIST" >/dev/null 2>&1 || true
rm -f "$PLIST" /Library/PrivilegedHelperTools/local.maxwell.arm-metal-at-boot
sysctl -w debug.maxwell_metal=0 >/dev/null 2>&1 || true
rm -rf /Library/Extensions/MaxwellMetal.kext "$GB/NVMTLDriver.bundle"
if [ -d "$GB/NVMTLDriver.bundle.pre-greenmetal" ]; then
  mv "$GB/NVMTLDriver.bundle.pre-greenmetal" "$GB/NVMTLDriver.bundle"
elif [ -d "$GB/NVMTLDriver.bundle.pre-lib" ]; then
  mv "$GB/NVMTLDriver.bundle.pre-lib" "$GB/NVMTLDriver.bundle"
fi
if [ -f "$KC.maxwell-backup" ]; then
  cp -p "$KC.maxwell-backup" "$KC"
  echo "Original AuxKC restored."
else
  echo "STOP: no AuxKC backup found; the current AuxKC was not changed."
  exit 1
fi

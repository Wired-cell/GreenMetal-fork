#!/bin/bash
# Safe Stage 1 installer. Installs only MaxwellMetal + NVMTLDriver user-space stack.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
DEPLOY="$ROOT/kext/deploy"
BUNDLES="$ROOT/kext/gpubundles"
die(){ echo "STOP: $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "Run with sudo: sudo ./install-stage1.sh"
[ "$(uname -m)" = "x86_64" ] || die "This package is for Intel x86_64 macOS only."
major="$(/usr/bin/sw_vers -productVersion | /usr/bin/cut -d. -f1)"
[ "$major" = "26" ] || die "Expected macOS 26 Tahoe; found $(/usr/bin/sw_vers -productVersion)."
[ -d "$DEPLOY/MaxwellMetal.kext" ] || die "MaxwellMetal.kext missing from package."
[ -x "$DEPLOY/install_maxwellmetal.sh" ] || die "Stage 1 installer script missing."
[ -x "$DEPLOY/allowlist_install.sh" ] || die "Allow-list installer missing."
[ -x "$DEPLOY/uninstall_maxwellmetal.sh" ] || die "Rollback script missing."
[ -x "$BUNDLES/install_gpubundles.sh" ] || die "GPU bundle installer missing."
for f in \
  "$BUNDLES/NVMTLDriver.bundle/Contents/Info.plist" \
  "$BUNDLES/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver" \
  "$BUNDLES/NVMTLDriver.bundle/Contents/MacOS/air-runtime/libLLVM.dylib" \
  "$BUNDLES/nvmtl/libnvmtl_translate.dylib" \
  "$BUNDLES/nvmtl/libvulkan_nouveau.dylib"; do
  [ -f "$f" ] || die "Required user-space component missing: ${f#"$ROOT"/}"
done
/usr/bin/plutil -lint "$BUNDLES/NVMTLDriver.bundle/Contents/Info.plist" >/dev/null || die "Invalid plugin Info.plist"
/usr/bin/codesign --verify --deep --strict "$BUNDLES/NVMTLDriver.bundle" >/dev/null 2>&1 || die "NVMTLDriver bundle signature invalid."
for f in "$BUNDLES/NVMTLDriver.bundle/Contents/MacOS/air-runtime/libLLVM.dylib" "$BUNDLES/nvmtl/libnvmtl_translate.dylib" "$BUNDLES/nvmtl/libvulkan_nouveau.dylib"; do
  /usr/bin/codesign --verify --strict "$f" >/dev/null 2>&1 || die "Invalid code signature: ${f#"$ROOT"/}"
done
/usr/bin/kmutil showloaded --list-only 2>/dev/null | /usr/bin/grep -q 'com.nvidia.web.NVDAResmanWeb' || die "NVDAResmanWeb is not loaded. Keep OCLP/NVIDIA baseline intact and fix this first."
/usr/bin/csrutil status 2>/dev/null | /usr/bin/grep -q 'Kext Signing: disabled' || die "SIP Kext Signing must be disabled before installing."
# Do not allow a Stage 2 payload to be smuggled into this Stage 1 installer.
for k in MaxwellAccel MaxwellFB MaxwellAGDC; do
  [ ! -e "$DEPLOY/$k.kext" ] || die "Stage 1 package unexpectedly contains $k.kext; refusing."
done
echo "Preflight passed. This will install MaxwellMetal and the Stage 1 user-space Metal stack only."
echo "It will not replace GeForceWeb, MaxwellAccel, MaxwellFB, MaxwellAGDC, or WindowServer settings."
"$DEPLOY/install_maxwellmetal.sh"
"$DEPLOY/allowlist_install.sh"
echo
echo "Stage 1 installation completed. Reboot, then run:"
echo "  $DEPLOY/pos_boot.sh"
echo "To roll back:"
echo "  sudo $ROOT/uninstall-stage1.sh"

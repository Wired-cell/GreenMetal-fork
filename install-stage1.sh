#!/bin/bash
# Safe Stage 1 installer. Installs only MaxwellMetal + NVMTLDriver user-space stack.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
DEPLOY="$ROOT/kext/deploy"
BUNDLES="$ROOT/kext/gpubundles"
die(){ echo "STOP: $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "Run with sudo: sudo bash ./install-stage1.sh"
[ "$(uname -m)" = "x86_64" ] || die "This package is for Intel x86_64 macOS only."
major="$(/usr/bin/sw_vers -productVersion | /usr/bin/cut -d. -f1)"
[ "$major" = "26" ] || die "Expected macOS 26 Tahoe; found $(/usr/bin/sw_vers -productVersion)."
[ -d "$DEPLOY/MaxwellMetal.kext" ] || die "MaxwellMetal.kext missing from package."
for f in install_maxwellmetal.sh allowlist_install.sh uninstall_maxwellmetal.sh pos_boot.sh arm_metal_at_boot.sh install_metal_boot_arm.sh nvmtl-allow.txt mtlprobe; do
  [ -f "$DEPLOY/$f" ] || die "Stage 1 deployment file missing: $f"
done
[ -f "$DEPLOY/local.maxwell.arm-metal-at-boot.plist" ] || die "Boot helper LaunchDaemon plist missing."
[ -f "$DEPLOY/mtlprobe" ] || die "Metal compute probe missing."\nchmod 755 "$DEPLOY/mtlprobe"\n[ -x "$DEPLOY/mtlprobe" ] || die "Metal compute probe could not be made executable."
/usr/bin/lipo "$DEPLOY/mtlprobe" -verify_arch x86_64 >/dev/null 2>&1 || die "Metal compute probe is not x86_64."
/usr/bin/codesign --verify --strict "$DEPLOY/mtlprobe" >/dev/null 2>&1 || die "Metal compute probe signature invalid."
[ -f "$BUNDLES/install_gpubundles.sh" ] || die "GPU bundle installer missing."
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
for k in MaxwellAccel MaxwellFB MaxwellAGDC; do
  [ ! -e "$DEPLOY/$k.kext" ] || die "Stage 1 package unexpectedly contains $k.kext; refusing."
done
# GitHub ZIP extraction does not reliably preserve executable bits. Set them only after
# the complete payload has passed validation.
chmod 755 "$DEPLOY"/*.sh "$BUNDLES/install_gpubundles.sh"
echo "Preflight passed. Installing Stage 1 only; the NVIDIA display path is left in place."
if ! bash "$DEPLOY/install_maxwellmetal.sh"; then
  echo "STOP: Stage 1 kext/runtime install failed." >&2
  if [ -f /Library/KernelCollections/AuxiliaryKernelExtensions.kc.maxwell-backup ]; then
    echo "Attempting automatic rollback..." >&2
    bash "$ROOT/uninstall-stage1.sh" || echo "WARNING: automatic rollback incomplete; use RECUPERACAO.txt." >&2
  fi
  exit 1
fi
if ! bash "$DEPLOY/allowlist_install.sh"; then
  echo "STOP: allow-list installation failed; rolling Stage 1 back." >&2
  bash "$ROOT/uninstall-stage1.sh" || echo "WARNING: automatic rollback incomplete; use RECUPERACAO.txt." >&2
  exit 1
fi
echo
echo "Stage 1 installation completed. Reboot, then run:"
echo "  bash $DEPLOY/pos_boot.sh"
echo "To roll back:"
echo "  sudo bash $ROOT/uninstall-stage1.sh"

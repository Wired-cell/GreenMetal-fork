#!/bin/bash
# Install the Stage 1 user-space runtime while preserving any previous GPUBundles.
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"
GB=/Library/GPUBundles
die() { echo "STOP: $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "Run with sudo."
for f in NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver NVMTLDriver.bundle/Contents/MacOS/air-runtime/libLLVM.dylib nvmtl/libnvmtl_translate.dylib nvmtl/libvulkan_nouveau.dylib; do
  [ -f "$D/$f" ] || die "Missing $f"
done
codesign --verify --deep --strict "$D/NVMTLDriver.bundle" || die "Metal plugin signature invalid."
for f in "$D/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver" "$D/NVMTLDriver.bundle/Contents/MacOS/air-runtime/libLLVM.dylib" "$D/nvmtl/libnvmtl_translate.dylib" "$D/nvmtl/libvulkan_nouveau.dylib"; do
  codesign --verify --strict "$f" || die "Signature invalid: $f"
done
install -d -o root -g wheel -m 755 "$GB"
# Keep one untouched copy of the pre-Stage-1 payload for a reliable rollback.
[ ! -d "$GB/NVMTLDriver.bundle" ] || [ -d "$GB/NVMTLDriver.bundle.pre-greenmetal" ] || ditto "$GB/NVMTLDriver.bundle" "$GB/NVMTLDriver.bundle.pre-greenmetal"
[ ! -d "$GB/nvmtl" ] || [ -d "$GB/nvmtl.pre-greenmetal" ] || ditto "$GB/nvmtl" "$GB/nvmtl.pre-greenmetal"
NVNEW="$GB/.nvmtl.stage1-new.$$"
BNEW="$GB/.bundle.stage1-new.$$"
trap 'rm -rf "$NVNEW" "$BNEW"' EXIT
ditto "$D/nvmtl" "$NVNEW"
chown -R root:wheel "$NVNEW"
chmod 755 "$NVNEW" "$NVNEW"/*.dylib
ditto "$D/NVMTLDriver.bundle" "$BNEW"
chown -R root:wheel "$BNEW"
chmod -R go-w,a+rX "$BNEW"
# Publish only after the complete new copies have been staged.
rm -rf "$GB/.nvmtl.stage1-old.$$" "$GB/.bundle.stage1-old.$$"
[ ! -d "$GB/nvmtl" ] || mv "$GB/nvmtl" "$GB/.nvmtl.stage1-old.$$"
if ! mv "$NVNEW" "$GB/nvmtl"; then
  [ ! -d "$GB/.nvmtl.stage1-old.$$" ] || mv "$GB/.nvmtl.stage1-old.$$" "$GB/nvmtl"
  die "Could not publish NVK runtime."
fi
[ ! -d "$GB/NVMTLDriver.bundle" ] || mv "$GB/NVMTLDriver.bundle" "$GB/.bundle.stage1-old.$$"
if ! mv "$BNEW" "$GB/NVMTLDriver.bundle"; then
  rm -rf "$GB/NVMTLDriver.bundle"
  [ ! -d "$GB/.bundle.stage1-old.$$" ] || mv "$GB/.bundle.stage1-old.$$" "$GB/NVMTLDriver.bundle"
  die "Could not publish Metal plugin."
fi
rm -rf "$GB/.nvmtl.stage1-old.$$" "$GB/.bundle.stage1-old.$$"
codesign --verify --deep --strict "$GB/NVMTLDriver.bundle" || die "Installed plugin failed signature verification."
codesign --verify --strict "$GB/nvmtl/libvulkan_nouveau.dylib" || die "Installed NVK failed signature verification."
echo "Stage 1 user-space runtime installed. Previous files, if any, are preserved as *.pre-greenmetal."

#!/bin/bash
# Stage the known-good x86_64 user-space runtime from GreenMetal 0.1.0-alpha.
# The fork's kexts are always rebuilt from this branch; only the unchanged
# upstream-tested plugin/NVK/translator/LLVM payload is reused.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/build/stage1}"
CACHE="${GREENMETAL_CACHE_DIR:-$ROOT/.cache/greenmetal}"
ARCHIVE="$CACHE/GreenMetal-0.1.0-alpha.tar.gz"
STAGE="$ROOT/build/prebuilt-greenmetal-alpha"
URL="https://github.com/Johncall20/GreenMetal/releases/download/v0.1.0-alpha/GreenMetal-0.1.0-alpha.tar.gz"
SHA256="3396fd6747ae3c64dfc58fb8421feaf512f089f9eb06651e3ff32d6182af16e6"
die(){ echo "STOP: $*" >&2; exit 1; }

mkdir -p "$CACHE" "$ROOT/build"
if [ ! -f "$ARCHIVE" ]; then
  echo "Downloading pinned GreenMetal 0.1.0-alpha runtime archive"
  curl -fL --retry 3 --retry-delay 2 -o "$ARCHIVE.tmp" "$URL"
  mv "$ARCHIVE.tmp" "$ARCHIVE"
fi
echo "$SHA256  $ARCHIVE" | shasum -a 256 -c - || die "prebuilt archive checksum mismatch"

rm -rf "$STAGE"
mkdir -p "$STAGE"
tar -xzf "$ARCHIVE" -C "$STAGE"
DIST="$STAGE/GreenMetal-0.1.0-alpha"
BUNDLE="$DIST/kext/gpubundles/NVMTLDriver.bundle"
NVK="$DIST/kext/gpubundles/nvmtl/libvulkan_nouveau.dylib"
XLATE="$DIST/kext/gpubundles/nvmtl/libnvmtl_translate.dylib"
LLVM="$BUNDLE/Contents/MacOS/air-runtime/libLLVM.dylib"

[ -f "$BUNDLE/Contents/MacOS/NVMTLDriver" ] || die "prebuilt Metal plugin missing"
[ -f "$LLVM" ] || die "prebuilt private LLVM runtime missing"
[ -f "$NVK" ] || die "prebuilt NVK missing"
[ -f "$XLATE" ] || die "prebuilt shader translator missing"
[ ! -e "$OUT/NVMTLDriver.bundle" ] || die "$OUT already contains a payload; remove it before staging"

# Verify upstream signatures and architecture before copying. Never reuse the
# original release's kexts: all GreenMetal kexts are built from this fork below.
codesign --verify --deep --strict "$BUNDLE" || die "upstream Metal bundle signature invalid"
for binary in "$BUNDLE/Contents/MacOS/NVMTLDriver" "$LLVM" "$NVK" "$XLATE"; do
  lipo "$binary" -verify_arch x86_64 || die "not x86_64: $binary"
  codesign --verify --strict "$binary" || die "signature invalid: $binary"
done
plutil -lint "$BUNDLE/Contents/Info.plist"

mkdir -p "$OUT"
ditto "$BUNDLE" "$OUT/NVMTLDriver.bundle"
mkdir -p "$OUT/nvmtl" "$OUT/licenses"
ditto "$NVK" "$OUT/nvmtl/libvulkan_nouveau.dylib"
ditto "$XLATE" "$OUT/nvmtl/libnvmtl_translate.dylib"
cp "$DIST/LICENSES/third-party/Mesa-license.rst" "$OUT/licenses/Mesa-license.rst"
cp "$DIST/LICENSES/third-party/LLVM-LICENSE.txt" "$OUT/licenses/LLVM-LICENSE.txt"
cp "$DIST/LICENSES/third-party/translator-LGPL-3.0.txt" "$OUT/licenses/translator-LGPL-3.0.txt"
cp "$DIST/LICENSES/third-party/translator-GPL-3.0.txt" "$OUT/licenses/translator-GPL-3.0.txt"
cp "$DIST/LICENSES/third-party/NullMoth-NOTICE.txt" "$OUT/licenses/NullMoth-NOTICE.txt"

echo "Staged verified x86_64 user-space runtime from GreenMetal 0.1.0-alpha"
shasum -a 256 "$OUT/nvmtl/"*.dylib "$OUT/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver" "$OUT/NVMTLDriver.bundle/Contents/MacOS/air-runtime/libLLVM.dylib"

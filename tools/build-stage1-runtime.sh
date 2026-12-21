#!/bin/bash
# Build the complete x86_64 Stage 1 user-space payload from pinned public sources.
# Run on macOS with Xcode CLT, Homebrew, Meson, Ninja, CMake, Rust and Python installed.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="${1:-$ROOT/build/stage1}"
REF="$ROOT/ref"
MESA="$ROOT/nvk/mesa"
HOST="$ROOT/nvk/build-host"
CROSS="$ROOT/nvk/build-x86"
NULLMOTH="$REF/nullmoth"
LLVMROOT="$REF/llvm-21.1.8"
JOBS="${JOBS:-$(sysctl -n hw.ncpu)}"
die(){ echo "STOP: $*" >&2; exit 1; }
command -v brew >/dev/null || die "Homebrew is required"
command -v meson >/dev/null || die "Meson is required"
command -v ninja >/dev/null || die "Ninja is required"
command -v cmake >/dev/null || die "CMake is required"
command -v cargo >/dev/null || die "Rust/Cargo is required"
command -v rustup >/dev/null || die "rustup is required"
command -v xcrun >/dev/null || die "Xcode Command Line Tools are required"
mkdir -p "$REF" "$OUT"
[ ! -e "$OUT/NVMTLDriver.bundle" ] || die "$OUT already contains a payload; remove it before rebuilding"
rustup target add x86_64-apple-darwin

echo "== 1. Prepare pinned Mesa/NVK and NullMoth source"
# CI prepares this tree in the preceding header-validation step. Reuse it only
# when it is a complete patched tree; otherwise prepare it once here.
if [ -f "$MESA/meson.build" ] &&
   [ -f "$MESA/src/nouveau/vulkan/nvkmd/nvrm/nvrm387.c" ] &&
   [ -f "$MESA/src/nouveau/vulkan/nvkmd/nvrm/nvrm387.h" ]; then
  echo "Reusing already prepared Mesa tree: $MESA"
else
  [ ! -e "$MESA" ] || die "Mesa path exists but is not a complete prepared tree: $MESA"
  bash "$ROOT/nvk/preparar_mesa.sh" "$MESA"
fi
[ -d "$NULLMOTH/translator/wrapper" ] || die "NullMoth v2.7.2 translator source missing"
[ -f "$NULLMOTH/translator/LICENSE" ] && [ -f "$NULLMOTH/translator/COPYING" ] || die "translator LGPL/GPL notices missing"

echo "== 2. Build native Mesa host tools"
export PATH="$(brew --prefix llvm)/bin:$(brew --prefix libclc)/bin:$(brew --prefix spirv-llvm-translator)/bin:$(brew --prefix glslang)/bin:$PATH"
meson setup "$HOST" "$MESA" -Dbuildtype=release \
  -Dvulkan-drivers= -Dgallium-drivers= -Dplatforms= -Dglx=disabled -Degl=disabled -Dgbm=disabled \
  -Dopengl=false -Dgles1=disabled -Dgles2=disabled -Dllvm=enabled \
  -Dmesa-clc=enabled -Dinstall-mesa-clc=true -Dprecomp-compiler=enabled -Dinstall-precomp-compiler=true \
  -Dbuild-tests=false -Dzstd=disabled -Dexpat=disabled -Dvalgrind=disabled -Dlibunwind=disabled
ninja -C "$HOST" -j"$JOBS"
mkdir -p "$ROOT/nvk/hosttools"
ln -sf "$HOST/src/compiler/clc/mesa_clc" "$ROOT/nvk/hosttools/mesa_clc"
ln -sf "$HOST/src/compiler/spirv/vtn_bindgen2" "$ROOT/nvk/hosttools/vtn_bindgen2"

echo "== 3. Cross-build x86_64 NVK"
PATH="$ROOT/nvk/hosttools:$PATH" meson setup "$CROSS" "$MESA" \
  --cross-file "$ROOT/nvk/cross-x86_64-darwin.ini" -Dbuildtype=debugoptimized \
  -Dvulkan-drivers=nouveau -Dgallium-drivers= -Dplatforms= -Degl=disabled -Dglx=disabled -Dglvnd=disabled \
  -Dgbm=disabled -Dopengl=false -Dgles1=disabled -Dgles2=disabled -Dllvm=disabled \
  -Dmesa-clc=system -Dprecomp-compiler=system -Dvulkan-layers= -Dtools= -Dbuild-tests=false \
  -Dexpat=disabled -Dzstd=disabled -Dlibunwind=disabled -Dlmsensors=disabled -Dvalgrind=disabled \
  -Dgallium-rusticl=false -Dspirv-tools=disabled
ninja -C "$CROSS" -j"$JOBS" src/nouveau/vulkan/libvulkan_nouveau.dylib
NVK="$CROSS/src/nouveau/vulkan/libvulkan_nouveau.dylib"
[ -f "$NVK" ] || die "NVK dylib was not produced"
if nm -m "$NVK" | grep '(undefined)' | grep -v weak | grep -q 'dynamically looked up'; then
  nm -m "$NVK" | grep '(undefined)' | grep -v weak | grep 'dynamically looked up'
  die "NVK has unresolved strong dynamic symbols"
fi

echo "== 4. Build the pinned NullMoth AIR-to-SPIR-V translator"
cargo build --release --locked --target x86_64-apple-darwin \
  --manifest-path "$NULLMOTH/translator/wrapper/Cargo.toml" \
  --target-dir "$ROOT/build/translator-target"
XLATE="$ROOT/build/translator-target/x86_64-apple-darwin/release/libnvmtl_translate.dylib"
[ -f "$XLATE" ] || die "AIR translator dylib missing"

echo "== 5. Build private LLVM AIR bitcode runtime (LLVM 21.1.8)"
LLVM_TARBALL="$REF/llvm-project-21.1.8.src.tar.xz"
if [ ! -f "$LLVM_TARBALL" ]; then
  curl -fL --retry 3 -o "$LLVM_TARBALL" \
    https://github.com/llvm/llvm-project/releases/download/llvmorg-21.1.8/llvm-project-21.1.8.src.tar.xz
fi
mkdir -p "$LLVMROOT"
if [ ! -f "$LLVMROOT/llvm/CMakeLists.txt" ]; then
  tar -xJf "$LLVM_TARBALL" -C "$LLVMROOT" --strip-components=1
fi
[ -f "$LLVMROOT/llvm/CMakeLists.txt" ] || die "LLVM source archive layout unexpected"
[ -f "$ROOT/tools/air_runtime.exports" ] || die "AIR runtime export list missing"
LLVM_BUILD="$ROOT/build/llvm-air-runtime"
cmake -G Ninja -S "$LLVMROOT/llvm" -B "$LLVM_BUILD" \
  -DCMAKE_BUILD_TYPE=Release -DCMAKE_C_COMPILER="$(xcrun --find clang)" -DCMAKE_CXX_COMPILER="$(xcrun --find clang++)" \
  -DCMAKE_MAKE_PROGRAM="$(command -v ninja)" -DCMAKE_OSX_ARCHITECTURES=x86_64 -DCMAKE_OSX_DEPLOYMENT_TARGET=15.0 \
  -DLLVM_BUILD_LLVM_DYLIB=ON -DLLVM_LINK_LLVM_DYLIB=OFF \
  '-DLLVM_DYLIB_COMPONENTS=core;irreader;bitreader;bitwriter;passes' \
  -DLLVM_DYLIB_EXPORTED_SYMBOL_FILE="$ROOT/tools/air_runtime.exports" \
  -DLLVM_TARGETS_TO_BUILD= -DLLVM_ENABLE_PROJECTS= -DLLVM_ENABLE_BINDINGS=OFF \
  -DLLVM_INCLUDE_TESTS=OFF -DLLVM_INCLUDE_BENCHMARKS=OFF -DLLVM_INCLUDE_EXAMPLES=OFF -DLLVM_BUILD_TOOLS=OFF \
  -DLLVM_ENABLE_ASSERTIONS=OFF -DLLVM_ENABLE_ZLIB=OFF -DLLVM_ENABLE_ZSTD=OFF \
  -DLLVM_ENABLE_LIBXML2=OFF -DLLVM_ENABLE_LIBEDIT=OFF
cmake --build "$LLVM_BUILD" --target LLVM --parallel "$JOBS"
LLVM_DYLIB="$LLVM_BUILD/lib/libLLVM.dylib"
[ -f "$LLVM_DYLIB" ] || die "private LLVM dylib missing"

echo "== 6. Assemble and sign Stage 1 user-space bundle"
mkdir -p "$OUT/NVMTLDriver.bundle/Contents/MacOS/air-runtime" "$OUT/NVMTLDriver.bundle/Contents/Resources/air-runtime" "$OUT/nvmtl" "$OUT/licenses"
cp "$ROOT/metal/out-lib/NVMTLDriver" "$OUT/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver" 2>/dev/null || true
# Build the release-flavour plugin directly; do not ship the diagnostic/dev flavour.
(
  cd "$ROOT/metal/plugin-lib"
  xcrun clang -arch x86_64 -mmacosx-version-min=26.0 -bundle -fobjc-arc -O1 -DNVMTL_RELEASE=1 \
    -Wno-protocol -Wno-incomplete-implementation \
    -I"$MESA/include" -o "$OUT/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver" NVMTLDevice.m \
    -framework Foundation -framework Metal -framework IOSurface -framework MetalFX -framework IOKit \
    2>"$OUT/plugin-build.err"
)
cp "$XLATE" "$OUT/nvmtl/libnvmtl_translate.dylib"
cp "$NVK" "$OUT/nvmtl/libvulkan_nouveau.dylib"
cp "$LLVM_DYLIB" "$OUT/NVMTLDriver.bundle/Contents/MacOS/air-runtime/libLLVM.dylib"
cp "$NULLMOTH/translator/LICENSE" "$OUT/licenses/metal2vulkan-LGPL-3.0.txt"
cp "$NULLMOTH/translator/COPYING" "$OUT/licenses/metal2vulkan-GPL-3.0.txt"
cp "$LLVMROOT/llvm/LICENSE.TXT" "$OUT/licenses/LLVM-LICENSE.txt"
cp "$LLVMROOT/llvm/LICENSE.TXT" "$OUT/NVMTLDriver.bundle/Contents/Resources/air-runtime/LLVM-LICENSE.txt"
[ -f "$MESA/docs/license.rst" ] && cp "$MESA/docs/license.rst" "$OUT/licenses/Mesa-license.rst"
cat > "$OUT/NVMTLDriver.bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.nullmoth.NVMTLDriver</string>
<key>CFBundleName</key><string>NVMTLDriver</string>
<key>CFBundleExecutable</key><string>NVMTLDriver</string>
<key>CFBundlePackageType</key><string>BNDL</string>
<key>CFBundleVersion</key><string>0.1</string>
</dict></plist>
PLIST
install_name_tool -id @rpath/libnvmtl_translate.dylib "$OUT/nvmtl/libnvmtl_translate.dylib"
install_name_tool -id @rpath/libvulkan_nouveau.dylib "$OUT/nvmtl/libvulkan_nouveau.dylib"
install_name_tool -id @loader_path/libLLVM.dylib "$OUT/NVMTLDriver.bundle/Contents/MacOS/air-runtime/libLLVM.dylib"
for f in "$OUT/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver" \
         "$OUT/NVMTLDriver.bundle/Contents/MacOS/air-runtime/libLLVM.dylib" \
         "$OUT/nvmtl/libnvmtl_translate.dylib" "$OUT/nvmtl/libvulkan_nouveau.dylib"; do
  codesign -f -s - "$f"
  codesign --verify --strict "$f"
done
plutil -lint "$OUT/NVMTLDriver.bundle/Contents/Info.plist"
codesign -f -s - --deep "$OUT/NVMTLDriver.bundle"
codesign --verify --deep --strict "$OUT/NVMTLDriver.bundle"
lipo -verify_arch x86_64 "$OUT/NVMTLDriver.bundle/Contents/MacOS/NVMTLDriver" \
  "$OUT/NVMTLDriver.bundle/Contents/MacOS/air-runtime/libLLVM.dylib" \
  "$OUT/nvmtl/libnvmtl_translate.dylib" "$OUT/nvmtl/libvulkan_nouveau.dylib"
echo "Stage 1 user-space payload built at $OUT"
find "$OUT" -type f -maxdepth 8 -print

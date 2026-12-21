#!/bin/bash
# Post-reboot validation: arm the plugin and execute a real GTX 960 Metal compute test.
set -u
D="$(cd "$(dirname "$0")" && pwd)"
die() { echo "STOP: $*" >&2; exit 1; }
[ -x "$D/mtlprobe" ] || die "mtlprobe missing; reinstall a complete Stage 1 package."
echo "== 1. MaxwellMetal kext loaded?"
kmutil showloaded --list-only 2>/dev/null | grep -i maxwell || kextstat 2>/dev/null | grep -i maxwell || die "MaxwellMetal did not load."
sysctl debug.maxwell_metal >/dev/null 2>&1 || die "debug.maxwell_metal sysctl is absent."
echo "== 2. Arm the Metal plugin"
sudo sysctl -w debug.maxwell_metal=1 || die "Could not arm the Metal plugin."
ioreg -r -c nvAccelerator -d 1 | grep -E 'MetalPlugin' || echo "WARNING: no MetalPlugin property was printed by ioreg."
echo "== 3. Real Metal compute test (runs as $(id -un), uid $(id -u))"
NVMTL_LOG_PATH="$D/nvmtl-posboot.log" "$D/mtlprobe"
rc=$?
echo "mtlprobe exit=$rc; log: $D/nvmtl-posboot.log"
if [ "$rc" -eq 0 ]; then
  echo "PASS: Metal device creation, shader compilation, GPU execution and readback succeeded."
else
  echo "FAIL: Do not install Stage 2. Keep OCLP/NVIDIA Web Driver intact and share the probe output/log."
fi
exit "$rc"

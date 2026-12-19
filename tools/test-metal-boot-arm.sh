#!/bin/bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
HELPER="$ROOT/kext/deploy/arm_metal_at_boot.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

cat > "$T/sysctl" <<'SH'
#!/bin/bash
[ "${1:-}" = "-w" ] && [ "${2:-}" = "debug.maxwell_metal=1" ] && : > "$STATE_FILE"
exit 0
SH
cat > "$T/ioreg" <<'SH'
#!/bin/bash
case "$*" in
  *"-c NVAccel"*)
    if [ "${MODE:-}" = custom ]; then
      printf '%s\n' '"MetalPluginName" = "NVMTLDriver"' '"MetalPluginClassName" = "NVMTLDevice"'
    fi
    ;;
  *"-c nvAccelerator"*)
    if [ "${MODE:-}" = timeout ]; then exit 0; fi
    if [ -f "$STATE_FILE" ]; then
      printf '%s\n' '+-o nvAccelerator' '"MetalPluginName" = "NVMTLDriver"' '"MetalPluginClassName" = "NVMTLDevice"'
    else
      printf '%s\n' '+-o nvAccelerator'
    fi
    ;;
esac
SH
chmod +x "$T/sysctl" "$T/ioreg"
export GREENMETAL_SYSCTL_BIN="$T/sysctl"
export GREENMETAL_IOREG_BIN="$T/ioreg"
export GREENMETAL_SLEEP_BIN=/usr/bin/true
export GREENMETAL_ARM_MAX_WAIT=2
export GREENMETAL_ARM_POLL_INTERVAL=1
export STATE_FILE="$T/armed"

# Stage one: the helper must arm the NVIDIA Web Driver's nvAccelerator.
MODE=stage1 bash "$HELPER"
test -f "$STATE_FILE"

# Stage two: MaxwellAccel's IOKit personality already publishes the properties.
rm -f "$STATE_FILE"
MODE=custom bash "$HELPER"
test ! -e "$STATE_FILE"

# Missing accelerator: bounded timeout, nonzero status, no sysctl write.
rm -f "$STATE_FILE"
GREENMETAL_ARM_MAX_WAIT=0 MODE=timeout bash "$HELPER" && {
  echo "expected timeout failure" >&2
  exit 1
}
test ! -e "$STATE_FILE"

echo "boot-time Metal arm tests passed"

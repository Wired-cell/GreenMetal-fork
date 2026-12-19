#!/bin/bash
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
HELPER="$ROOT/kext/troca/metal_desktop_at_boot.sh"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT

cat > "$T/ioreg" <<'SH'
#!/bin/bash
case "$*" in
  *"-c NVAccel"*)
    if [ "${MODE:-ready}" = ready ]; then
      printf '%s\n' '"MetalPluginName" = "NVMTLDriver"' '"MetalPluginClassName" = "NVMTLDevice"'
    fi
    ;;
  *"-c MaxwellFB -d 1"*)
    if [ "${MODE:-ready}" = ready ]; then printf '%s\n' '+-o MaxwellFB'; fi
    ;;
  *"-c MaxwellFB -d 2"*)
    if [ "${MODE:-ready}" = ready ]; then printf '%s\n' 'IOFramebufferUserClient'; fi
    ;;
esac
SH
cat > "$T/sysctl" <<'SH'
#!/bin/bash
case "${1:-}" in
  -n)
    case "${2:-}" in
      debug.nvaccelfb) echo 1 ;;
      debug.nvaccel_iop) echo 0 ;;
      *) exit 1 ;;
    esac
    ;;
  *) exit 1 ;;
esac
SH
cat > "$T/pgrep" <<'SH'
#!/bin/bash
if [ -f "$SWITCH_MARKER" ]; then echo 200; else echo 100; fi
SH
cat > "$T/switch" <<'SH'
#!/bin/bash
: > "$SWITCH_MARKER"
SH
chmod +x "$T/ioreg" "$T/sysctl" "$T/pgrep" "$T/switch"
export GREENMETAL_IOREG_BIN="$T/ioreg"
export GREENMETAL_SYSCTL_BIN="$T/sysctl"
export GREENMETAL_PGREP_BIN="$T/pgrep"
export GREENMETAL_SLEEP_BIN=/usr/bin/true
export GREENMETAL_SWITCH_BIN="$T/switch"
export GREENMETAL_DESKTOP_MAX_WAIT=2
export GREENMETAL_DESKTOP_POLL_INTERVAL=1
export SWITCH_MARKER="$T/switched"

MODE=ready bash "$HELPER"
test -f "$SWITCH_MARKER"

rm -f "$SWITCH_MARKER"
GREENMETAL_DESKTOP_MAX_WAIT=0 MODE=missing bash "$HELPER" && {
  echo "expected readiness timeout" >&2
  exit 1
}
test ! -e "$SWITCH_MARKER"

echo "boot-time desktop activation tests passed"

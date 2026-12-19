#!/bin/bash
# Arm NVMTLDriver as soon as the NVIDIA accelerator path is published.
# This is deliberately separate from the WindowServer compositor transition.
set -u

SYSCTL_BIN=${GREENMETAL_SYSCTL_BIN:-/usr/sbin/sysctl}
IOREG_BIN=${GREENMETAL_IOREG_BIN:-/usr/sbin/ioreg}
SLEEP_BIN=${GREENMETAL_SLEEP_BIN:-/bin/sleep}
MAX_WAIT=${GREENMETAL_ARM_MAX_WAIT:-300}
POLL_INTERVAL=${GREENMETAL_ARM_POLL_INTERVAL:-2}

log() { printf '%s greenmetal-metal-arm: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
has_plugin() {
  printf '%s\n' "$1" | grep -Fq 'MetalPluginName' &&
  printf '%s\n' "$1" | grep -Fq 'NVMTLDriver' &&
  printf '%s\n' "$1" | grep -Fq 'MetalPluginClassName' &&
  printf '%s\n' "$1" | grep -Fq 'NVMTLDevice'
}

case "$MAX_WAIT:$POLL_INTERVAL" in
  *[!0-9:]*|:*) log "invalid wait configuration"; exit 2 ;;
esac
[ "$POLL_INTERVAL" -gt 0 ] || { log "poll interval must be greater than zero"; exit 2; }
[ "$(id -u)" -eq 0 ] || { log "must run as root"; exit 2; }

elapsed=0
while [ "$elapsed" -le "$MAX_WAIT" ]; do
  # In stage two, MaxwellAccel publishes these properties directly from its IOKit
  # personality. In stage one, the NVIDIA Web Driver's nvAccelerator receives
  # them through debug.maxwell_metal.
  custom_accel=$("$IOREG_BIN" -r -c NVAccel -d 1 -l 2>/dev/null || true)
  if has_plugin "$custom_accel"; then
    log "NVAccel already advertises NVMTLDriver; no sysctl arm needed"
    exit 0
  fi

  nvidia_accel=$("$IOREG_BIN" -r -c nvAccelerator -d 1 -l 2>/dev/null || true)
  if [ -n "$nvidia_accel" ]; then
    if has_plugin "$nvidia_accel"; then
      log "nvAccelerator already advertises NVMTLDriver"
      exit 0
    fi
    if "$SYSCTL_BIN" -w debug.maxwell_metal=1 >/dev/null 2>&1; then
      nvidia_accel=$("$IOREG_BIN" -r -c nvAccelerator -d 1 -l 2>/dev/null || true)
      if has_plugin "$nvidia_accel"; then
        log "NVMTLDriver armed on nvAccelerator"
        exit 0
      fi
      log "sysctl accepted but plugin properties are not visible yet; retrying"
    fi
  fi

  [ "$elapsed" -ge "$MAX_WAIT" ] && break
  "$SLEEP_BIN" "$POLL_INTERVAL"
  elapsed=$((elapsed + POLL_INTERVAL))
done

log "timed out after ${MAX_WAIT}s waiting for a usable NVIDIA accelerator; desktop settings were not changed"
exit 1

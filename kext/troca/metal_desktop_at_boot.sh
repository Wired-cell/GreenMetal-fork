#!/bin/bash
# One-shot boot activation of the legacy Metal WindowServer compositor.
# Waits for NVAccel, MaxwellFB and WindowServer's framebuffer client, then uses
# the already-tested 5_metal_windowserver.sh path (no IOPresentment/zero-copy).
set -u

IOREG_BIN=${GREENMETAL_IOREG_BIN:-/usr/sbin/ioreg}
SYSCTL_BIN=${GREENMETAL_SYSCTL_BIN:-/usr/sbin/sysctl}
PGREP_BIN=${GREENMETAL_PGREP_BIN:-/usr/bin/pgrep}
SLEEP_BIN=${GREENMETAL_SLEEP_BIN:-/bin/sleep}
SWITCH_BIN=${GREENMETAL_SWITCH_BIN:-/usr/local/libexec/maxwell/5_metal_windowserver.sh}
MAX_WAIT=${GREENMETAL_DESKTOP_MAX_WAIT:-600}
POLL_INTERVAL=${GREENMETAL_DESKTOP_POLL_INTERVAL:-2}

log() { printf '%s greenmetal-desktop-boot: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }
has_plugin() {
  printf '%s\n' "$1" | grep -Fq 'MetalPluginName' &&
  printf '%s\n' "$1" | grep -Fq 'NVMTLDriver' &&
  printf '%s\n' "$1" | grep -Fq 'MetalPluginClassName' &&
  printf '%s\n' "$1" | grep -Fq 'NVMTLDevice'
}
has_fb() { printf '%s\n' "$1" | grep -Fq '+-o MaxwellFB'; }
fb_open() { printf '%s\n' "$1" | grep -Fq 'IOFramebufferUserClient'; }

case "$MAX_WAIT:$POLL_INTERVAL" in
  *[!0-9:]*|:*) log "invalid wait configuration"; exit 2 ;;
esac
[ "$POLL_INTERVAL" -gt 0 ] || { log "poll interval must be greater than zero"; exit 2; }
[ "$(id -u)" -eq 0 ] || { log "must run as root"; exit 2; }
[ -x "$SWITCH_BIN" ] || { log "missing executable compositor switch: $SWITCH_BIN"; exit 2; }

elapsed=0
while [ "$elapsed" -le "$MAX_WAIT" ]; do
  accel=$("$IOREG_BIN" -r -c NVAccel -d 1 -l 2>/dev/null || true)
  fb=$("$IOREG_BIN" -r -c MaxwellFB -d 1 2>/dev/null || true)
  opened=$("$IOREG_BIN" -r -c MaxwellFB -d 2 2>/dev/null || true)
  fb_sysctl=$("$SYSCTL_BIN" -n debug.nvaccelfb 2>/dev/null || true)
  iop_sysctl=$("$SYSCTL_BIN" -n debug.nvaccel_iop 2>/dev/null || true)
  ws=$("$PGREP_BIN" -x WindowServer 2>/dev/null | head -1 || true)

  if has_plugin "$accel" && has_fb "$fb" && fb_open "$opened" &&
     [ -n "$fb_sysctl" ] && [ -n "$iop_sysctl" ] && [ -n "$ws" ]; then
    break
  fi
  [ "$elapsed" -ge "$MAX_WAIT" ] && break
  "$SLEEP_BIN" "$POLL_INTERVAL"
  elapsed=$((elapsed + POLL_INTERVAL))
done

if ! has_plugin "$accel" || ! has_fb "$fb" || ! fb_open "$opened" ||
   [ -z "$fb_sysctl" ] || [ -z "$iop_sysctl" ] || [ -z "$ws" ]; then
  log "timed out after ${MAX_WAIT}s waiting for NVAccel, MaxwellFB user client, sysctls and WindowServer; no compositor switch attempted"
  exit 1
fi

old_pid=$ws
log "prerequisites ready after ${elapsed}s (WindowServer pid $old_pid); enabling legacy Metal compositor"
"$SWITCH_BIN" || { log "5_metal_windowserver.sh failed"; exit 1; }

new_pid=""
elapsed=0
while [ "$elapsed" -le 30 ]; do
  new_pid=$("$PGREP_BIN" -x WindowServer 2>/dev/null | head -1 || true)
  if [ -n "$new_pid" ] && [ "$new_pid" != "$old_pid" ]; then break; fi
  [ "$elapsed" -ge 30 ] && break
  "$SLEEP_BIN" 1
  elapsed=$((elapsed + 1))
done
[ -n "$new_pid" ] && [ "$new_pid" != "$old_pid" ] || {
  log "WindowServer did not present a new pid after the one-shot compositor switch"
  exit 1
}

elapsed=0
while [ "$elapsed" -le 30 ]; do
  opened=$("$IOREG_BIN" -r -c MaxwellFB -d 2 2>/dev/null || true)
  ws=$("$PGREP_BIN" -x WindowServer 2>/dev/null | head -1 || true)
  if fb_open "$opened" && [ -n "$ws" ]; then
    log "Metal compositor switch issued; WindowServer pid $ws reopened MaxwellFB"
    exit 0
  fi
  [ "$elapsed" -ge 30 ] && break
  "$SLEEP_BIN" 1
  elapsed=$((elapsed + 1))
done

log "WindowServer restarted but did not reopen MaxwellFB within 30s; no repeated restart will be attempted"
exit 1

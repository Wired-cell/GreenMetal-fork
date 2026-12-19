#!/bin/bash
# greenmetal-desktop-status: read-only snapshot of the native Metal desktop path.
# Run on the target Mac after boot; no root required and no settings are changed.
# Output is intended for diagnostics. It does not print serial numbers or hardware UUIDs.
set -u

ok()   { printf '[ok] %s\n' "$*"; }
info() { printf '[--] %s\n' "$*"; }
bad()  { printf '[!!] %s\n' "$*"; }

sysctl_value() {
  sysctl -n "$1" 2>/dev/null || printf 'unavailable'
}
has_service() {
  ioreg -r -c "$1" -d 1 2>/dev/null | grep -q '+-o '
}
echo "== WindowServer"
ws=$(pgrep -x WindowServer 2>/dev/null | head -1)
if [ -n "$ws" ]; then ok "WindowServer running (pid $ws)"; else bad "WindowServer not running"; fi
if launchctl print system/com.apple.WindowServer >/dev/null 2>&1; then ok "WindowServer launchd service registered"; else info "could not inspect WindowServer launchd service"; fi

echo "== GreenMetal services"
for c in MaxwellMetal NVAccel MaxwellFB; do
  if has_service "$c"; then ok "$c service present"; else info "$c service not found"; fi
done
if ioreg -r -c NVAccel -d 1 -l 2>/dev/null | grep -q 'MetalPluginName'; then
  ioreg -r -c NVAccel -d 1 -l 2>/dev/null | awk -F'= ' '/MetalPluginName/ {print "[ok] MetalPluginName = " $2; found=1} END {if (!found) print "[--] MetalPluginName property not published"}'
else
  info "NVAccel has not published MetalPluginName (or NVAccel is absent)"
fi
if ioreg -r -c MaxwellFB -d 2 2>/dev/null | grep -q 'IOFramebufferUserClient'; then
  ok "a framebuffer user client has opened MaxwellFB"
else
  info "no MaxwellFB IOFramebufferUserClient found; WindowServer may not have opened it"
fi

echo "== Activation sysctls"
for n in debug.nvaccelfb debug.nvaccel_scanout debug.nvaccel_iop debug.nvaccel_surfshare debug.nvaccel_iop_flip debug.nvrmfb_agdc debug.nvrmfb_agdc_k5; do
  v=$(sysctl_value "$n")
  [ "$v" = unavailable ] && info "$n unavailable" || info "$n = $v"
done
for n in debug.nvaccel_iop_ok debug.nvaccel_iop_fail debug.nvaccel_iop_empty debug.nvaccel_iop_blank debug.mxflip_count debug.mxflip_stuck debug.nvaccel_wide_pageoff; do
  v=$(sysctl_value "$n")
  [ "$v" = unavailable ] || info "$n = $v"
done

echo "== WindowServer preferences and allow-list"
for key in useMetal useIOP; do
  v=$(defaults read /Library/Preferences/com.apple.CoreDisplay "$key" 2>/dev/null) || v="(unset)"
  info "CoreDisplay $key = $v"
done
ALLOW=/Library/GPUBundles/nvmtl-allow.txt
if [ -f "$ALLOW" ]; then
  if grep -Eq '^!?WindowServer$' "$ALLOW"; then
    grep -E '^!?WindowServer$' "$ALLOW" | while read -r rule; do info "allow-list WindowServer rule: $rule"; done
  else
    bad "allow-list exists but has no WindowServer rule"
  fi
else
  info "$ALLOW not present"
fi

echo "== Related launchd jobs"
if [ -f /Library/LaunchDaemons/local.maxwell.metal-desktop-at-boot.plist ]; then
  ok "default-on Metal WindowServer boot job installed"
  launchctl print system/local.maxwell.metal-desktop-at-boot >/dev/null 2>&1 && info "Metal desktop boot job is loaded" || info "Metal desktop boot job is enabled for next boot or not currently loaded"
else
  info "Metal WindowServer boot job not installed"
fi
if [ -f /Library/LaunchDaemons/local.maxwell.arm-metal-at-boot.plist ]; then
  ok "stage-one Metal plugin boot arm job installed"
fi
if [ -f /Library/LaunchDaemons/local.maxwell.mxfb-ws.plist ]; then
  ok "MaxwellFB late-publication helper installed"
  launchctl print system/local.maxwell.mxfb-ws >/dev/null 2>&1 && info "local.maxwell.mxfb-ws is loaded" || info "local.maxwell.mxfb-ws is not loaded"
else
  info "local.maxwell.mxfb-ws helper not installed"
fi

echo
echo "Read-only snapshot complete. Interpret together with WindowServer and kernel logs;"
echo "a published Metal device or nonzero flip counter alone does not prove correct desktop composition."
exit 0

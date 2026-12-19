#!/bin/bash
# Switch WindowServer to the ordinary Metal compositor (legacy framebuffer flip; no IOPresentment).
# Called automatically once at boot by metal_desktop_at_boot.sh, or manually after stage two.
set -u
[ "$(id -u)" -eq 0 ] || { echo "precisa de root (sudo)"; exit 1; }

sysctl debug.nvaccelfb >/dev/null 2>&1 || { echo "PARADA: MaxwellAccel nao carregado"; exit 1; }
sysctl debug.nvaccel_iop >/dev/null 2>&1 || { echo "PARADA: IOPresentment control ausente"; exit 1; }
plugin=$(/usr/sbin/ioreg -r -c NVAccel -d 1 -l 2>/dev/null || true)
printf '%s\n' "$plugin" | grep -q 'NVMTLDriver' || {
  echo "PARADA: NVAccel nao publica NVMTLDriver; o plugin nao esta armado"; exit 1;
}
arm=$(/usr/sbin/sysctl -n debug.nvaccelfb 2>/dev/null || echo 0)
case "$arm" in ''|*[!0-9]*) arm=0;; esac
[ "$arm" -ge 1 ] || { echo "PARADA: Metal ainda nao esta armado (debug.nvaccelfb=$arm)"; exit 1; }

# The compositor must use the legacy scanout path first. Zero-copy IOPresentment remains a separate experiment.
sysctl -w debug.nvaccel_iop=0 >/dev/null || { echo "PARADA: nao consegui desligar IOPresentment"; exit 1; }
sysctl -w debug.nvaccelfb=3 >/dev/null || { echo "PARADA: nao consegui habilitar o scanout"; exit 1; }
scanout=$(/usr/sbin/sysctl -n debug.nvaccel_scanout 2>/dev/null || echo 0)
[ "$scanout" = 1 ] || { echo "PARADA: o gate de scanout nao abriu (debug.nvaccel_scanout=$scanout)"; exit 1; }

old=$(/usr/bin/pgrep -x WindowServer 2>/dev/null | /usr/bin/head -1)
[ -n "$old" ] || { echo "PARADA: WindowServer nao esta rodando; nao vou kickstart um servidor ausente"; exit 1; }
echo "MetalPluginName: NVMTLDriver; debug.nvaccelfb=$arm; debug.nvaccel_scanout=$scanout; IOPresentment=0"
echo "reiniciando WindowServer uma vez para carregar o Metal compositor..."
/bin/launchctl kickstart -k system/com.apple.WindowServer >/dev/null 2>&1 &
elapsed=0
while [ "$elapsed" -lt 30 ]; do
  /bin/sleep 1
  new=$(/usr/bin/pgrep -x WindowServer 2>/dev/null | /usr/bin/head -1)
  if [ -n "$new" ] && [ "$new" != "$old" ]; then
    echo "WindowServer voltou com pid $new"
    exit 0
  fi
  elapsed=$((elapsed + 1))
done
echo "PARADA: WindowServer nao apresentou um novo pid em 30 s; nenhum segundo restart sera tentado"
exit 1

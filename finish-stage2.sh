#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
TROCA="$ROOT/kext/troca"
KC=/Library/KernelCollections/AuxiliaryKernelExtensions.kc
die(){ echo "STOP: $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "Run with root: sudo ./finish-stage2.sh"
[ "$(uname -m)" = x86_64 ] || die "This package is for Intel x86_64 only."
args="$(nvram boot-args 2>/dev/null | cut -f2- || true)"
case " $args " in *" nvaccel=1 "*) ;; *) die "OpenCore boot-args must contain nvaccel=1. Nothing changed.";; esac
kmutil showloaded --list-only 2>/dev/null | grep -q 'local.maxwell.MaxwellAccel' || die "MaxwellAccel is not loaded. Do not continue; run kext/troca/3_conferir.sh and share its output."
sysctl debug.nvaccelfb >/dev/null 2>&1 || die "Stage 2 accelerator sysctl is absent. Nothing changed."
for f in MaxwellMetal MaxwellAccel MaxwellFB MaxwellAGDC; do
  [ -d "$TROCA/$f.kext" ] || die "Missing $TROCA/$f.kext"
  [ -f "$TROCA/$f.kext/Contents/Info.plist" ] || die "Missing Info.plist for $f"
  plutil -lint "$TROCA/$f.kext/Contents/Info.plist" >/dev/null || die "Invalid Info.plist for $f"
done
[ -f "$TROCA/install_metal_desktop_boot.sh" ] || die "Missing WindowServer boot helper."
[ -f "$TROCA/metal_desktop_at_boot.sh" ] || die "Missing WindowServer boot script."
[ -f "$TROCA/5_metal_windowserver.sh" ] || die "Missing compositor switch script."
[ -f "$TROCA/local.maxwell.metal-desktop-at-boot.plist" ] || die "Missing LaunchDaemon plist."
[ -f "$KC" ] || die "Current Auxiliary Kernel Collection not found."
kmutil inspect -a x86_64 -A "$KC" >/dev/null 2>&1 || die "Cannot inspect current AuxKC."
T="$(mktemp -d /private/var/tmp/greenmetal-stage2.XXXXXX)"
BACKUP="/Library/KernelCollections/GreenMetal-Stage2-backup-$(date +%Y%m%d-%H%M%S)"
mkdir -p "$BACKUP"
cleanup(){ rm -rf "$T"; }
trap cleanup EXIT

echo "Stage 2 accelerator is running. Preparing framebuffer and AGDC kexts."
echo "Current AuxKC will be backed up before a replacement is attempted."
for f in MaxwellFB MaxwellAGDC; do
  dest="/Library/Extensions/$f.kext"
  if [ -e "$dest" ]; then
    ditto "$dest" "$BACKUP/$f.kext.previous"
  fi
  rm -rf "$dest"
  ditto "$TROCA/$f.kext" "$dest"
  chown -R root:wheel "$dest"
  chmod -R 755 "$dest"
done

echo "Building a trial AuxKC from the currently installed collection plus MaxwellFB/AGDC."
P=()
while IFS=$'\t' read -r id ver path rest; do
  [[ "$id" == *.* && -n "${path:-}" && "$id" != *" "* ]] || continue
  case "$id" in local.maxwell.MaxwellFB|local.maxwell.MaxwellAGDC) continue;; esac
  [ -d "$path" ] || die "Kext path missing for $id: $path"
  P+=(-p "$path")
done < <(kmutil inspect -a x86_64 -A "$KC" 2>/dev/null)
P+=(-p /Library/Extensions/MaxwellFB.kext -p /Library/Extensions/MaxwellAGDC.kext)
KARG=(--allow-missing-kdk)
[ -f /System/Library/Kernels/kernel ] && KARG+=(--kernel /System/Library/Kernels/kernel)
kmutil create -n aux --volume-root / "${KARG[@]}" -B /System/Library/KernelCollections/BootKernelExtensions.kc -S /System/Library/KernelCollections/SystemKernelExtensions.kc "${P[@]}" -x -A "$T/aux.kc" -z >"$T/kmutil.log" 2>&1 || {
  tail -60 "$T/kmutil.log"
  die "Trial AuxKC build failed. The live AuxKC was not replaced; previous kext copies are in $BACKUP."
}
[ -s "$T/aux.kc" ] || die "Trial AuxKC is empty."
for id in local.maxwell.MaxwellMetal local.maxwell.MaxwellAccel local.maxwell.MaxwellFB local.maxwell.MaxwellAGDC; do
  kmutil inspect -a x86_64 -A "$T/aux.kc" 2>/dev/null | grep -Fq "$id" || die "Trial AuxKC is missing $id; live collection unchanged."
done

cp -p "$KC" "$BACKUP/AuxiliaryKernelExtensions.kc.pre-stage2-finish"
cp "$T/aux.kc" "$KC.new"
chown root:wheel "$KC.new"
chmod 744 "$KC.new"
mv -f "$KC.new" "$KC"
echo "AuxKC updated; original collection saved at $BACKUP."

echo "Installing the one-shot legacy Metal WindowServer transition (IOPresentment remains OFF)."
/bin/bash "$TROCA/install_metal_desktop_boot.sh"
echo
echo "Stage 2 post-boot components staged. Reboot once to load MaxwellFB/AGDC."
echo "If the display is black or unstable, use SSH and run:"
echo "  sudo $TROCA/9_voltar.sh"
echo "The full pre-switch OCLP system-volume state is not contained in this package; keep your bootable clone and tested EFI USB available."
echo "Do not enable IOPresentment/zero-copy in this stage."

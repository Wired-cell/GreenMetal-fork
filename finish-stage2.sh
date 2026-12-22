#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
TROCA="$ROOT/kext/troca"
KC=/Library/KernelCollections/AuxiliaryKernelExtensions.kc
die(){ echo "STOP: $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "Run with sudo: sudo ./finish-stage2.sh"
args="$(nvram boot-args 2>/dev/null | cut -f2- || true)"
case " $args " in *" nvaccel=1 "*) ;; *) die "OpenCore boot-args must contain nvaccel=1. Do not continue.";; esac
kmutil showloaded --list-only 2>/dev/null | grep -q 'local.maxwell.MaxwellAccel' || die "MaxwellAccel is not loaded. Do not install framebuffer/AGDC yet; run kext/troca/3_conferir.sh and share output."
sysctl debug.nvaccelfb >/dev/null 2>&1 || die "Stage 2 accelerator sysctl is absent."
for f in MaxwellFB MaxwellAGDC; do [ -d "$TROCA/$f.kext" ] || die "Missing $f.kext"; done
[ -f "$TROCA/install_metal_desktop_boot.sh" ] || die "Missing WindowServer boot helper."
echo "Stage 2 accelerator is loaded. Installing framebuffer and AGDC kexts, preserving the current AuxKC."
for f in MaxwellFB MaxwellAGDC; do
  rm -rf "/Library/Extensions/$f.kext"
  ditto "$TROCA/$f.kext" "/Library/Extensions/$f.kext"
  chown -R root:wheel "/Library/Extensions/$f.kext"
  chmod -R 755 "/Library/Extensions/$f.kext"
done
T="$(mktemp -d /private/var/tmp/greenmetal-stage2.XXXXXX)"
trap 'rm -rf "$T"' EXIT
kmutil inspect -a x86_64 -A "$KC" > "$T/current.tsv" 2>/dev/null || die "Cannot inspect current AuxKC."
P=()
while IFS=$'\t' read -r id ver path rest; do
  [[ "$id" == *.* && -n "\${path:-}" && "$id" != *" "* ]] || continue
  case "$id" in local.maxwell.MaxwellFB|local.maxwell.MaxwellAGDC) continue;; esac
  [ -d "$path" ] || die "Kext path missing for $id: $path"
  P+=(-p "$path")
done < "$T/current.tsv"
P+=(-p /Library/Extensions/MaxwellFB.kext -p /Library/Extensions/MaxwellAGDC.kext)
KARG=(--allow-missing-kdk)
[ -f /System/Library/Kernels/kernel ] && KARG+=(--kernel /System/Library/Kernels/kernel)
kmutil create -n aux --volume-root / "\${KARG[@]}" -B /System/Library/KernelCollections/BootKernelExtensions.kc -S /System/Library/KernelCollections/SystemKernelExtensions.kc "\${P[@]}" -x -A "$T/aux.kc" -z >"$T/kmutil.log" 2>&1 || { tail -60 "$T/kmutil.log"; die "AuxKC build failed; live collection was not replaced."; }
for id in local.maxwell.MaxwellMetal local.maxwell.MaxwellAccel local.maxwell.MaxwellFB local.maxwell.MaxwellAGDC; do
  kmutil inspect -a x86_64 -A "$T/aux.kc" 2>/dev/null | grep -q "$id" || die "Trial AuxKC is missing $id; live collection unchanged."
done
cp -p "$KC" "$KC.pre-stage2-finish"
cp "$T/aux.kc" "$KC.new"
chown root:wheel "$KC.new"; chmod 744 "$KC.new"; mv -f "$KC.new" "$KC"
echo "AuxKC updated. Installing the one-shot legacy Metal WindowServer transition (IOPresentment remains OFF)."
/bin/bash "$TROCA/install_metal_desktop_boot.sh"
echo "Finished. Reboot once. If the desktop is black or unstable, use SSH and:"
echo "  sudo $TROCA/9_voltar.sh"
echo "Do not enable IOPresentment/zero-copy in this stage."

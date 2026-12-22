#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
TROCA="$ROOT/kext/troca"
die(){ echo "STOP: $*" >&2; exit 1; }
[ "$(id -u)" -eq 0 ] || die "Run with sudo: sudo ./install-stage2.sh"
[ "$(uname -m)" = x86_64 ] || die "This package is for Tahoe Intel x86_64 only."
case "$(sw_vers -productVersion)" in 26.*) ;; *) die "macOS Tahoe 26.x is required.";; esac
for f in 1_preparar.sh 2_trocar.sh 9_voltar.sh 3_conferir.sh; do
  [ -f "$TROCA/$f" ] || die "Package is incomplete: $TROCA/$f"
done
for k in MaxwellAccel MaxwellFB MaxwellAGDC; do
  [ -f "$TROCA/$k.kext/Contents/Info.plist" ] || die "Missing $k.kext"
done
kmutil showloaded --list-only 2>/dev/null | grep -q 'local.maxwell.MaxwellMetal' || die "Stage 1 MaxwellMetal is not loaded."
kmutil showloaded --list-only 2>/dev/null | grep -q 'com.nvidia.web.NVDAResmanWeb' || die "NVIDIA Web Driver RM is not loaded."
[ -d /Applications/OpenCore-Patcher.app ] || die "OpenCore Legacy Patcher app not found; rollback would not be available."
csrutil status 2>/dev/null | grep -q 'Kext Signing: disabled' || die "Kext Signing must be disabled in SIP for this experimental kext stack."
nc -z -w1 127.0.0.1 22 || die "Enable Remote Login (SSH) before Stage 2. It is the recovery path if the display goes black."
diskutil apfs listSnapshots / | grep -q 'com.apple.os.update-' || die "No sealed macOS update snapshot found; cannot prepare the Stage 2 AuxKC."
echo "Detected Stage 1 and NVIDIA RM. WARNING: 2_trocar.sh blesses the sealed Apple snapshot, removing ALL OCLP system-volume patches (not only graphics patches). It also changes the AuxKC and disables OCLP auto-patching."
echo "A bootable system clone, a tested USB EFI, and a second computer for SSH recovery are mandatory."
read -r -p "Confirm you have all three recovery paths. Type RECOVERY-READY: " answer
[ "$answer" = "RECOVERY-READY" ] || die "Cancelled; no changes made."
echo
echo "== Step 1/2: prepare a separate Stage 2 AuxKC (does not publish it)"
/bin/bash "$TROCA/1_preparar.sh"
echo
echo "== Step 2/2: switch boot collection and remove OCLP Non-Metal patches"
echo "This can leave the display black until rollback over SSH or restoring your clone."
read -r -p "Type I-UNDERSTAND-ALL-OCLP-SYSTEM-PATCHES-WILL-BE-REMOVED to continue: " answer
[ "$answer" = "I-UNDERSTAND-ALL-OCLP-SYSTEM-PATCHES-WILL-BE-REMOVED" ] || die "Cancelled after preparation. Current boot collection remains unchanged."
/bin/bash "$TROCA/2_trocar.sh"
echo
echo "Stage 2 collection prepared and published. Do NOT reboot until you add nvaccel=1 to OpenCore boot-args."
echo "Keep this extracted folder: it contains 9_voltar.sh and the backup data."
echo "After editing OpenCore, reboot once, then run:"
echo "  sudo $ROOT/finish-stage2.sh"

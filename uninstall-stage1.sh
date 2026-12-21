#!/bin/bash
# Stage 1 rollback. Never removes OCLP root patches or NVIDIA Web Driver kexts.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
GB=/Library/GPUBundles
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo: sudo bash ./uninstall-stage1.sh" >&2; exit 2; }
bash "$ROOT/kext/deploy/uninstall_maxwellmetal.sh"
# Restore prior translator/NVK runtime and allow-list, or remove only Stage 1 files.
rm -rf "$GB/nvmtl"
if [ -d "$GB/nvmtl.pre-greenmetal" ]; then mv "$GB/nvmtl.pre-greenmetal" "$GB/nvmtl"; fi
rm -f "$GB/nvmtl-allow.txt"
if [ -f "$GB/nvmtl-allow.txt.pre-greenmetal" ]; then mv "$GB/nvmtl-allow.txt.pre-greenmetal" "$GB/nvmtl-allow.txt"; fi
echo "Stage 1 removed; previous GPUBundles and AuxKC restored where backups existed. Reboot now."

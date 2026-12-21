#!/bin/bash
# Stage 1 rollback. Does not touch OCLP root patches or Stage 2 components.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo: sudo bash ./uninstall-stage1.sh" >&2; exit 2; }
bash "$ROOT/kext/deploy/uninstall_maxwellmetal.sh"
rm -f /Library/GPUBundles/nvmtl-allow.txt
rm -rf /Library/GPUBundles/nvmtl
echo "Stage 1 files removed/restored. Reboot before testing the original display path."

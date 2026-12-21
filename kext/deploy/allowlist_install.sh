#!/bin/bash
# Install the Stage 1 allow-list, preserving any pre-existing user configuration.
set -euo pipefail
D="$(cd "$(dirname "$0")" && pwd)"
GB=/Library/GPUBundles
[ "$(id -u)" -eq 0 ] || { echo "Run with sudo." >&2; exit 2; }
install -d -o root -g wheel -m 755 "$GB"
if [ -f "$GB/nvmtl-allow.txt" ] && [ ! -f "$GB/nvmtl-allow.txt.pre-greenmetal" ]; then
  cp -p "$GB/nvmtl-allow.txt" "$GB/nvmtl-allow.txt.pre-greenmetal"
fi
install -o root -g wheel -m 644 "$D/nvmtl-allow.txt" "$GB/nvmtl-allow.txt"
echo "Stage 1 allow-list installed; any previous file is backed up."

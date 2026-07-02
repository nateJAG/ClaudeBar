#!/bin/bash
# Regenerates Resources/AppIcon.icns from scripts/gen-icon.swift.
# Run from the project root: ./scripts/gen-icon.sh
set -euo pipefail

TMP="$(mktemp -d)/AppIcon.iconset"
swift scripts/gen-icon.swift "$TMP"
mkdir -p Resources
iconutil -c icns "$TMP" -o Resources/AppIcon.icns
rm -rf "$(dirname "$TMP")"
echo "Wrote Resources/AppIcon.icns"

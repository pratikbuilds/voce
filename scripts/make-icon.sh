#!/bin/sh
# Makes assets/AppIcon.icns, the app's icon, from the drawing in
# scripts/make-icon.swift. The result is kept in the repository, so this only
# needs running again when the drawing changes.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"
mkdir -p assets build/AppIcon.iconset

swift scripts/make-icon.swift assets/AppIcon.png

# An .icns file holds the same picture at several sizes. `sips` scales the
# picture and `iconutil` packs a folder of sizes with these exact names.
for size in 16 32 128 256 512; do
    double=$((size * 2))
    sips -z "$size" "$size" assets/AppIcon.png --out "build/AppIcon.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$double" "$double" assets/AppIcon.png --out "build/AppIcon.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o assets/AppIcon.icns
echo "made assets/AppIcon.icns"

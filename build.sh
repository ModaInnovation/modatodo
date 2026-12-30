#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release --disable-automatic-resolution
bin=$(swift build -c release --show-bin-path)
app=.build/modaTodo.app
resources="$app/Contents/Resources"
icons=.build/modaTodo.iconset
rm -rf "$app" "$icons"
mkdir -p "$app/Contents/MacOS" "$resources" "$icons"
install -m 755 "$bin/modaTodo" "$app/Contents/MacOS/"
cp Resources/Info.plist "$app/Contents/"
cp Resources/modaTodo-menu.svg "$resources/"
ditto "$bin/ModaKit_ModaDesign.bundle" "$resources/ModaKit_ModaDesign.bundle"

for size in 16 32 128 256 512; do
    name="$icons/icon_${size}x${size}"
    sips -z "$size" "$size" Resources/modaTodo.png --out "$name.png" >/dev/null
    pixels=$((size * 2))
    sips -z "$pixels" "$pixels" Resources/modaTodo.png --out "$name@2x.png" >/dev/null
done
iconutil -c icns "$icons" -o "$resources/modaTodo.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "$app"

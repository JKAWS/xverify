#!/bin/bash
# Builds Declutter.app — a double-clickable macOS app bundle — in the repo root.
set -euo pipefail
cd "$(dirname "$0")/.."

echo "Building release binary…"
swift build -c release

APP=Declutter.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Declutter "$APP/Contents/MacOS/Declutter"

# Generate the icon once; reuse it on later builds.
if [ ! -f Scripts/AppIcon.icns ]; then
    echo "Rendering app icon…"
    ICONSET="$(mktemp -d)/AppIcon.iconset"
    mkdir -p "$ICONSET"
    swift Scripts/render-icon.swift "$ICONSET"
    iconutil -c icns "$ICONSET" -o Scripts/AppIcon.icns
fi
cp Scripts/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>Declutter</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.johnkenyon.declutter</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>Declutter</string>
    <key>CFBundleDisplayName</key>
    <string>Declutter</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

codesign --force -s - "$APP"
echo "Built $(pwd)/$APP"

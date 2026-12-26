#!/bin/bash
# Builds dist/My Cat Cursor.app. With --install, also copies it to /Applications and opens it.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
bin=.build/release/CatCursor
app="dist/My Cat Cursor.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/CatCursor"

icons="$(mktemp -d)/AppIcon.iconset"
mkdir "$icons"
for s in 16 32 128 256 512; do
  "$bin" --icon "$s" "$icons/icon_${s}x${s}.png"
  "$bin" --icon "$((s * 2))" "$icons/icon_${s}x${s}@2x.png"
done
iconutil -c icns "$icons" -o "$app/Contents/Resources/AppIcon.icns"

cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>My Cat Cursor</string>
  <key>CFBundleDisplayName</key><string>My Cat Cursor</string>
  <key>CFBundleIdentifier</key><string>dev.zaniah.my-cat-cursor</string>
  <key>CFBundleExecutable</key><string>CatCursor</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$app"
echo "Built $app"

if [[ "${1:-}" == "--install" ]]; then
  osascript -e 'if application id "dev.zaniah.my-cat-cursor" is running then tell application id "dev.zaniah.my-cat-cursor" to quit' 2>/dev/null || true
  sleep 0.5
  rm -rf "/Applications/My Cat Cursor.app"
  cp -R "$app" /Applications/
  open "/Applications/My Cat Cursor.app"
  echo "Installed and opened."
fi

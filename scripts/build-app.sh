#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
export CLANG_MODULE_CACHE_PATH="${TMPDIR:-/tmp}/devhub-clang"
export SWIFTPM_MODULECACHE_OVERRIDE="${TMPDIR:-/tmp}/devhub-swift"
python3 scripts/package-icon.py
mkdir -p .build/release
swiftc -parse-as-library -swift-version 5 -module-cache-path "$CLANG_MODULE_CACHE_PATH" -O Sources/DevHub/*.swift -o .build/release/DevHub
APP="$PWD/dist/DevHub.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Assets/DevHub-logo.png "$APP/Contents/Resources/DevHub-logo.png"
cp .build/release/DevHub "$APP/Contents/MacOS/DevHub"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DevHub</string>
<key>CFBundleIdentifier</key><string>com.andreslicona.devhub</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>DevHub</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.5.1</string>
<key>CFBundleVersion</key><string>6</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSAppleEventsUsageDescription</key><string>DevHub opens project browser windows and runs your configured commands in Terminal.</string>
</dict></plist>
PLIST
# Keep the designated requirement stable so Accessibility grants survive local rebuilds.
codesign --force --sign - --identifier com.andreslicona.devhub \
    --requirements '=designated => identifier "com.andreslicona.devhub"' "$APP"
touch "$APP"
printf 'Built %s\n' "$APP"

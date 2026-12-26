#!/bin/bash
# Builds OffAir.app into build/.
#
#   scripts/make-app.sh            build and bundle
#   scripts/make-app.sh --install  also copy the app to /Applications and link the `offair` command
#
# The app is signed ad hoc, which is enough to run it on the Mac that built it.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(sed -n 's/^let offairVersion = "\(.*\)"$/\1/p' Sources/OffAirApp/CommandLine.swift)"
BUNDLE_ID="io.github.remyuu.offair"
APP="build/OffAir.app"

swift build -c release --product offair
BIN="$(swift build -c release --show-bin-path)/offair"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/OffAir"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# Empty language folders tell macOS which languages the app speaks, so system dialogs follow along.
for lang in en zh-Hans ja; do mkdir -p "$APP/Contents/Resources/$lang.lproj"; done

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleName</key><string>OffAir</string>
  <key>CFBundleDisplayName</key><string>OffAir</string>
  <key>CFBundleExecutable</key><string>OffAir</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
PLIST

codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
echo "built $APP ($VERSION)"

if [[ "${1:-}" == "--install" ]]; then
  rm -rf "/Applications/OffAir.app"
  cp -R "$APP" "/Applications/OffAir.app"
  echo "installed /Applications/OffAir.app"
  for dir in /opt/homebrew/bin /usr/local/bin; do
    if [[ -d "$dir" && -w "$dir" ]]; then
      ln -sf "/Applications/OffAir.app/Contents/MacOS/OffAir" "$dir/offair"
      echo "linked $dir/offair"
      break
    fi
  done
fi

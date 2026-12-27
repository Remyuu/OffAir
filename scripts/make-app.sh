#!/bin/bash
# Builds the app into build/.
#
#   scripts/make-app.sh            build and bundle
#   scripts/make-app.sh --install  also copy the app to /Applications and link the command
#   scripts/make-app.sh --release  stage a distribution build separately in build/release/
#
# The name and the icon that the system shows for the app are yours to choose:
#
#   OFFAIR_APP_NAME   the name of the app, its bundle and its executable. Default: OffAir
#   OFFAIR_ICON       an .icns file. Default: Resources/AppIcon.icns
#   OFFAIR_BUNDLE_ID  the bundle identifier. Default: io.github.remyuu.offair
#   OFFAIR_COMMAND    the name of the command that --install links. Default: offair
#
#   OFFAIR_APP_NAME="Scratchpad" OFFAIR_ICON=~/scratchpad.icns scripts/make-app.sh
#
# The name and the icon must be your own: not those of a macOS system process, and not those of
# another company's software. The script refuses what it can recognise, and --install replaces
# only what an earlier run of this script put there. See "Name and icon" in the README.
#
# The app is signed ad hoc, which is enough to run it on the Mac that built it.
set -euo pipefail
cd "$(dirname "$0")/.."
shopt -s nocasematch   # names are compared without regard to capitals

PROJECT_NAME="OffAir"
PROJECT_ID="io.github.remyuu.offair"
INSTALL_DIR="/Applications"
BIN_DIRS=(/opt/homebrew/bin /usr/local/bin)

VERSION="$(sed -n 's/^let offairVersion = "\(.*\)"$/\1/p' Sources/OffAirApp/CommandLine.swift)"
APP_NAME="${OFFAIR_APP_NAME:-$PROJECT_NAME}"
BUNDLE_ID="${OFFAIR_BUNDLE_ID:-$PROJECT_ID}"
ICON_SRC="${OFFAIR_ICON:-Resources/AppIcon.icns}"
COMMAND_NAME="${OFFAIR_COMMAND:-offair}"

INSTALL=""
OUTPUT=build
case "${1:-}" in
  "") ;;
  --install) INSTALL=1 ;;
  --release) OUTPUT=build/release ;;
  *) echo "usage: scripts/make-app.sh [--install | --release]" >&2; exit 2 ;;
esac

fail() { echo "make-app: $*" >&2; exit 1; }

# The values of an app's Info.plist that name it, one on a line.
names_of() {
  /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" -c "Print :CFBundleName" -c "Print :CFBundleDisplayName" \
    -c "Print :CFBundleExecutable" "$1/Contents/Info.plist" 2>/dev/null || true
}

# An app that this script built: it carries the OffAirVersion key, or it is the app as built before that key existed.
is_ours() {
  local plist="$1/Contents/Info.plist"
  [[ -f "$plist" ]] || return 1
  /usr/libexec/PlistBuddy -c "Print :OffAirVersion" "$plist" >/dev/null 2>&1 && return 0
  [[ "$(basename "$1")" == "$PROJECT_NAME.app" ]] || return 1
  [[ "$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$plist" 2>/dev/null)" == "$PROJECT_ID" ]]
}

# A command that an earlier run of this script linked.
link_is_ours() {
  [[ -L "$1" ]] || return 1
  local target
  target="$(readlink "$1")"
  [[ "$target" == */Contents/MacOS/* ]] && is_ours "${target%%/Contents/MacOS/*}"
}

# Stops if the name belongs to macOS or to other software, as far as that can be told.
must_be_free() {   # <variable> <name>
  if grep -v '^#' scripts/reserved-names.txt | grep -Fxiq -- "$2"; then
    fail "$1: '$2' is the name of a part of macOS or of another company's software. Choose a name of your own."
  fi
  local dir
  for dir in /sbin /usr/sbin /usr/libexec /bin /usr/bin /System/Library/CoreServices; do
    if [[ -e "$dir/$2" ]]; then fail "$1: '$2' is the name of a part of macOS ($dir/$2). Choose a name of your own."; fi
  done
}

# --- The four values

case "$APP_NAME" in
  ""|.*|-*|" "*|*" "|*/*|*:*|*.app)
    fail "OFFAIR_APP_NAME must be a plain name: no '/' or ':', no '.app' at its end, and no '.', '-' or space at its start." ;;
esac
if [[ "$APP_NAME" =~ [[:cntrl:]] ]]; then fail "OFFAIR_APP_NAME must not contain control characters."; fi

id_form='^[a-z0-9-]+(\.[a-z0-9-]+)+$'
[[ "$BUNDLE_ID" =~ $id_form ]] || fail "OFFAIR_BUNDLE_ID must look like com.example.scratchpad."
case "$BUNDLE_ID" in
  com.apple.*) fail "OFFAIR_BUNDLE_ID must not start with com.apple: that prefix is Apple's." ;;
esac

command_form='^[a-z0-9][a-z0-9._-]*$'
[[ "$COMMAND_NAME" =~ $command_form ]] || fail "OFFAIR_COMMAND must be a plain command name."

[[ -f "$ICON_SRC" && -r "$ICON_SRC" ]] || fail "OFFAIR_ICON: cannot read '$ICON_SRC'."
[[ "$(head -c 4 "$ICON_SRC")" == "icns" ]] || fail "OFFAIR_ICON: '$ICON_SRC' is not an .icns file."
if [[ -n "${OFFAIR_ICON:-}" ]]; then
  icon_path="$(realpath "$ICON_SRC")"
  case "$icon_path" in
    /System/*|/Library/*|/usr/*)
      fail "OFFAIR_ICON: '$icon_path' belongs to the system. Use an icon of your own." ;;
    *.app/*)
      is_ours "${icon_path%%.app/*}.app" || fail "OFFAIR_ICON: '$icon_path' belongs to another application. Use an icon of your own." ;;
  esac
fi

# --- A name of your own

must_be_free OFFAIR_APP_NAME "$APP_NAME"
must_be_free OFFAIR_COMMAND "$COMMAND_NAME"

for dir in "$INSTALL_DIR" /Applications/Utilities "$HOME/Applications" /System/Applications /System/Applications/Utilities \
           /System/Library/CoreServices /System/Library/CoreServices/Applications; do
  [[ -d "$dir" ]] || continue
  for other in "$dir"/*.app; do
    [[ -d "$other" ]] || continue
    while IFS= read -r value; do
      if [[ "$value" == "$APP_NAME" ]] && ! is_ours "$other"; then
        fail "OFFAIR_APP_NAME: '$APP_NAME' is the name of another application on this Mac ($other). Choose a name of your own."
      fi
      if [[ "$value" == "$BUNDLE_ID" ]] && ! is_ours "$other"; then
        fail "OFFAIR_BUNDLE_ID: '$BUNDLE_ID' is the identifier of another application on this Mac ($other). Choose one of your own."
      fi
    done <<NAMES
$(basename "$other" .app)
$(names_of "$other")
NAMES
  done
done

# --- What --install would touch

DEST="$INSTALL_DIR/$APP_NAME.app"
LINK=""
if [[ -n "$INSTALL" ]]; then
  if [[ -e "$DEST" ]] && ! is_ours "$DEST"; then fail "$DEST is there and this script did not build it. Nothing was changed."; fi

  case "$(type -t "$COMMAND_NAME" 2>/dev/null || true)" in
    builtin|keyword) fail "OFFAIR_COMMAND: '$COMMAND_NAME' is a command of the shell. Choose another name." ;;
  esac
  found="$(type -P "$COMMAND_NAME" 2>/dev/null || true)"
  if [[ -n "$found" ]] && ! link_is_ours "$found"; then
    fail "OFFAIR_COMMAND: '$COMMAND_NAME' is already a command on this Mac ($found). Choose another name."
  fi
  for dir in "${BIN_DIRS[@]}"; do
    if [[ -d "$dir" && -w "$dir" ]]; then LINK="$dir/$COMMAND_NAME"; break; fi
  done
  if [[ -n "$LINK" && -e "$LINK" ]] && ! link_is_ours "$LINK"; then
    fail "$LINK is there and this script did not make it. Nothing was changed."
  fi
fi

# --- Build

APP="$OUTPUT/$APP_NAME.app"
PLIST="$APP/Contents/Info.plist"

swift build -c release --product offair -Xlinker -rpath -Xlinker '@executable_path/../Frameworks'
BIN_DIR="$(swift build -c release --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/offair" "$APP/Contents/MacOS/$APP_NAME"
ditto "$BIN_DIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
cp .build/artifacts/sparkle/Sparkle/LICENSE "$APP/Contents/Resources/Sparkle-LICENSE.txt"
cp "$ICON_SRC" "$APP/Contents/Resources/AppIcon.icns"
# Empty language folders tell macOS which languages the app speaks, so system dialogs follow along.
for lang in en zh-Hans ja; do mkdir -p "$APP/Contents/Resources/$lang.lproj"; done

# OffAirVersion says what the app is built from, whatever it is called.
cat > "$PLIST" <<PLIST_END
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>OffAirVersion</key><string>$VERSION</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSCameraUsageDescription</key><string>OffAir takes pictures for AI Workbench when you choose Camera.</string>
  <key>NSMicrophoneUsageDescription</key><string>OffAir uses microphone audio for live translation and interview assistance when you start listening.</string>
  <key>NSSpeechRecognitionUsageDescription</key><string>OffAir converts speech into text on this Mac for translation and interview assistance.</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
</dict>
</plist>
PLIST_END
# plutil writes the values that you chose, so that a character such as & cannot break the file.
plutil -insert CFBundleIdentifier -string "$BUNDLE_ID" "$PLIST"
for key in CFBundleName CFBundleDisplayName CFBundleExecutable; do
  plutil -insert "$key" -string "$APP_NAME" "$PLIST"
done

# Never replace a custom build with a stock download. Published updates are for Apple silicon.
shopt -u nocasematch
if [[ "$APP_NAME" == "$PROJECT_NAME" && "$BUNDLE_ID" == "$PROJECT_ID" && -z "${OFFAIR_ICON:-}" && "$(uname -m)" == arm64 ]]; then
  plutil -insert SUFeedURL -string 'https://github.com/Remyuu/OffAir/releases/latest/download/appcast.xml' "$PLIST"
  plutil -insert SUPublicEDKey -string "$(cat Resources/UpdateKey.pub)" "$PLIST"
  plutil -insert SUScheduledCheckInterval -integer 86400 "$PLIST"
  for key in SUEnableAutomaticChecks SUAutomaticallyUpdate SUVerifyUpdateBeforeExtraction SURequireSignedFeed; do
    plutil -insert "$key" -bool YES "$PLIST"
  done
fi

codesign --force --sign - --identifier "$BUNDLE_ID" "$APP"
codesign --verify --deep --strict "$APP"
echo "built $APP ($VERSION)"

if [[ -n "$INSTALL" ]]; then
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  echo "installed $DEST"
  if [[ -n "$LINK" ]]; then
    ln -sfn "$DEST/Contents/MacOS/$APP_NAME" "$LINK"
    echo "linked $LINK"
  fi
fi

#!/bin/bash
# Builds Coulisse-<version>.dmg from an exported, Developer ID signed Coulisse.app.
# Usage: scripts/dmg/make-dmg.sh path/to/Coulisse.app output-dir [signing identity]
# The window shows the app, an arrow and the Applications folder on a light background.
set -euo pipefail

APP="$1"
OUT="$2"
IDENTITY="${3:-Developer ID Application}"
HERE="$(cd "$(dirname "$0")" && pwd)"
VERSION="$(defaults read "$(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")/Contents/Info" CFBundleShortVersionString)"
NAME="Coulisse"
DMG="$OUT/$NAME-$VERSION.dmg"

WORK="$(mktemp -d)"
trap 'hdiutil detach "/Volumes/$NAME" -quiet 2>/dev/null || true; rm -rf "$WORK"' EXIT

# Background, drawn at 1x and 2x.
swift "$HERE/background.swift" "$WORK/bg.png" 1
swift "$HERE/background.swift" "$WORK/bg@2x.png" 2
mkdir -p "$WORK/stage/.background"
tiffutil -cathidpicheck "$WORK/bg.png" "$WORK/bg@2x.png" -out "$WORK/stage/.background/background.tiff" >/dev/null

ditto "$APP" "$WORK/stage/$NAME.app"
ln -s /Applications "$WORK/stage/Applications"
cp "$APP/Contents/Resources/AppIcon.icns" "$WORK/stage/.VolumeIcon.icns"

hdiutil detach "/Volumes/$NAME" -quiet 2>/dev/null || true
hdiutil create -quiet -srcfolder "$WORK/stage" -volname "$NAME" -fs HFS+ -format UDRW -size 80m "$WORK/rw.dmg"
hdiutil attach -quiet -readwrite -noverify -noautoopen "$WORK/rw.dmg"
SetFile -a C "/Volumes/$NAME" 2>/dev/null || xattr -wx com.apple.FinderInfo \
  "0000000000000000040000000000000000000000000000000000000000000000" "/Volumes/$NAME"

# Window layout. Finder may ask once for permission to be controlled; without it the DMG still works.
osascript <<EOF || echo "note: window layout skipped (Finder automation not allowed)"
tell application "Finder"
  tell disk "$NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 800, 528}
    set opts to the icon view options of container window
    set arrangement of opts to not arranged
    set icon size of opts to 112
    set text size of opts to 13
    set background picture of opts to file ".background:background.tiff"
    set position of item "$NAME.app" of container window to {160, 175}
    set position of item "Applications" of container window to {440, 175}
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
sync
hdiutil detach -quiet "/Volumes/$NAME"

mkdir -p "$OUT"
rm -f "$DMG"
hdiutil convert -quiet "$WORK/rw.dmg" -format UDZO -imagekey zlib-level=9 -o "$DMG"
codesign --force --timestamp --sign "$IDENTITY" "$DMG"
echo "$DMG"

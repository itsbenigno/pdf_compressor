#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="PDF Image Compressor"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
DMG_NAME="PDF-Image-Compressor.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"

STAGE_DIR="/tmp/pdf_compressor_dmg_stage"
TEMP_DMG="/tmp/pdf_compressor_temp.dmg"

if [[ "${1:-}" == "--rebuild" || ! -d "$APP_BUNDLE" ]]; then
    "$ROOT_DIR/scripts/build_app.sh"
fi

echo "==> Preparing DMG staging directory..."
rm -rf "$STAGE_DIR" "$TEMP_DMG" "$DMG_PATH"
mkdir -p "$STAGE_DIR"

cp -R "$APP_BUNDLE" "$STAGE_DIR/$APP_NAME.app"
ln -s /Applications "$STAGE_DIR/Applications"

echo "==> Creating temporary read-write disk image..."
hdiutil create \
    -srcfolder "$STAGE_DIR" \
    -volname "$APP_NAME" \
    -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" \
    -format UDRW \
    -ov \
    "$TEMP_DMG" >/dev/null

# Best-effort Finder layout customization (gracefully skipped in headless/CI environments)
MOUNT_DIR="/Volumes/$APP_NAME"
if hdiutil attach -readwrite -noverify -noautoopen "$TEMP_DMG" -mountpoint "$MOUNT_DIR" >/dev/null 2>&1; then
    osascript >/dev/null 2>&1 <<EOF || true
tell application "Finder"
    tell disk "$APP_NAME"
        open
        set current view of container window to icon view
        set toolbar visible of container window to false
        set statusbar visible of container window to false
        set bounds of container window to {200, 200, 760, 540}
        set viewOptions to the icon view options of container window
        set arrangement of viewOptions to not arranged
        set icon size of viewOptions to 96
        set position of item "$APP_NAME.app" of container window to {155, 160}
        set position of item "Applications" of container window to {405, 160}
        close
        open
        update without registering applications
        delay 1
        close
    end tell
end tell
EOF
    sync
    hdiutil detach "$MOUNT_DIR" >/dev/null 2>&1 || hdiutil detach -force "$MOUNT_DIR" >/dev/null 2>&1 || true
fi

echo "==> Compressing final read-only DMG..."
hdiutil convert "$TEMP_DMG" \
    -format UDZO \
    -imagekey zlib-level=9 \
    -o "$DMG_PATH" >/dev/null

rm -rf "$STAGE_DIR" "$TEMP_DMG"

echo "==> Done! DMG ready at: $DMG_PATH"

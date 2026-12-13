#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h}"
APP_BUNDLE="$PROJECT_DIR/Build/Hover.app"
STAGE_DIR="$PROJECT_DIR/work/dmg-stage"
OUTPUT_DIR="$PROJECT_DIR/outputs"
DMG_PATH="$OUTPUT_DIR/Hover.dmg"
HYBRID_PATH="$PROJECT_DIR/work/Hover-hybrid.dmg"

"$PROJECT_DIR/build_app.sh"

rm -rf "$STAGE_DIR" "$OUTPUT_DIR/PromptFloat.dmg"
mkdir -p "$STAGE_DIR" "$OUTPUT_DIR"
touch "$PROJECT_DIR/work/.metadata_never_index"
cp -R "$APP_BUNDLE" "$STAGE_DIR/Hover.app"
ln -s /Applications "$STAGE_DIR/Applications"

if ! hdiutil create \
    -volname "Hover" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH"; then
    # Some sandboxed build environments cannot access the disk-image device
    # used for direct UDZO creation. Build a raw HFS image without that device,
    # then convert it to the same compressed, checksummed DMG format.
    rm -f "$HYBRID_PATH"
    hdiutil makehybrid \
        -hfs \
        -hfs-volume-name "Hover" \
        -ov \
        -o "$HYBRID_PATH" \
        "$STAGE_DIR"
    hdiutil convert \
        "$HYBRID_PATH" \
        -format UDZO \
        -ov \
        -o "$DMG_PATH"
    rm -f "$HYBRID_PATH"
fi

echo "$DMG_PATH"

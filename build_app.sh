#!/bin/zsh
set -euo pipefail

PROJECT_DIR="${0:A:h}"
BUILD_DIR="$PROJECT_DIR/Build"
APP_BUNDLE="$BUILD_DIR/Hover.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
ICONSET_DIR="$PROJECT_DIR/work/AppIcon.iconset"
MASTER_ICON="$PROJECT_DIR/work/AppIcon-1024.png"
ARM_BUILD_DIR="$PROJECT_DIR/.build/arm64"
INTEL_BUILD_DIR="$PROJECT_DIR/.build/x86_64"
ARM_BINARY="$ARM_BUILD_DIR/out/Products/Release/PromptFloat"
INTEL_BINARY="$INTEL_BUILD_DIR/out/Products/Release/PromptFloat"

export CLANG_MODULE_CACHE_PATH="$PROJECT_DIR/work/clang-module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$PROJECT_DIR/work/swiftpm-module-cache"

cd "$PROJECT_DIR"
# Release scratch directories can outlive source changes when SwiftPM's build
# database is restored or has a future timestamp. Recreate them so the app
# bundle can never ship stale executables under new version metadata.
rm -rf "$ARM_BUILD_DIR" "$INTEL_BUILD_DIR"

CLANG_MODULE_CACHE_PATH="$PROJECT_DIR/work/clang-module-cache-arm64" \
SWIFTPM_MODULECACHE_OVERRIDE="$PROJECT_DIR/work/swiftpm-module-cache-arm64" \
swift build --disable-sandbox -c release \
    --triple arm64-apple-macosx14.0 \
    --scratch-path "$ARM_BUILD_DIR"

CLANG_MODULE_CACHE_PATH="$PROJECT_DIR/work/clang-module-cache-x86_64" \
SWIFTPM_MODULECACHE_OVERRIDE="$PROJECT_DIR/work/swiftpm-module-cache-x86_64" \
swift build --disable-sandbox -c release \
    --triple x86_64-apple-macosx14.0 \
    --scratch-path "$INTEL_BUILD_DIR"

rm -rf "$APP_BUNDLE" "$BUILD_DIR/PromptFloat.app" "$ICONSET_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR" "$ICONSET_DIR" "$PROJECT_DIR/work"
touch "$BUILD_DIR/.metadata_never_index" "$PROJECT_DIR/work/.metadata_never_index"

lipo -create \
    "$ARM_BINARY" \
    "$INTEL_BINARY" \
    -output "$MACOS_DIR/Hover"
cp "Packaging/Info.plist" "$CONTENTS_DIR/Info.plist"

swift "Scripts/make_icon.swift" "$MASTER_ICON"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$MASTER_ICON" --out "$ICONSET_DIR/icon_${size}x${size}.png" >/dev/null
    double_size=$((size * 2))
    sips -z "$double_size" "$double_size" "$MASTER_ICON" --out "$ICONSET_DIR/icon_${size}x${size}@2x.png" >/dev/null
done
swift "Scripts/make_icns.swift" "$ICONSET_DIR" "$RESOURCES_DIR/AppIcon.icns"
if [[ -f "$PROJECT_DIR/Resources/dictionary.sqlite" ]]; then
    cp "$PROJECT_DIR/Resources/dictionary.sqlite" "$RESOURCES_DIR/dictionary.sqlite"
fi

SIGN_IDENTITY="${PROMPTFLOAT_SIGN_IDENTITY:--}"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
    codesign --force --deep --sign - "$APP_BUNDLE"
else
    codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
fi

echo "$APP_BUNDLE"

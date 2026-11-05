#!/bin/bash
# 一键构建 Photo Lens：通用二进制（arm64 + x86_64）、图标、签名、可选发布包
# 用法： ./build.sh            只构建 PhotoLens.app
#        ./build.sh --release  构建并打包成 dist/PhotoLens-<版本>-universal.zip
set -euo pipefail
cd "$(dirname "$0")"

APP="PhotoLens.app"
BUILD=".build"
VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" PhotoLens/Info.plist)

rm -rf "$BUILD" "$APP"
mkdir -p "$BUILD" "$APP/Contents/MacOS" "$APP/Contents/Resources"

SOURCES=(PhotoLens/Core.swift PhotoLens/main.swift)
FRAMEWORKS=(-framework Cocoa -framework ImageIO -framework CoreImage)

echo "编译 arm64…"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos13.0 \
    -o "$BUILD/PhotoLens_arm64" "${SOURCES[@]}" "${FRAMEWORKS[@]}"

echo "编译 x86_64…"
xcrun swiftc -O -swift-version 5 -target x86_64-apple-macos13.0 \
    -o "$BUILD/PhotoLens_x86_64" "${SOURCES[@]}" "${FRAMEWORKS[@]}"

lipo -create "$BUILD/PhotoLens_arm64" "$BUILD/PhotoLens_x86_64" \
    -output "$APP/Contents/MacOS/PhotoLens"
cp PhotoLens/Info.plist "$APP/Contents/Info.plist"

echo "生成图标…"
xcrun swiftc -O -swift-version 5 -o "$BUILD/make_icon" PhotoLens/make_icon.swift -framework Cocoa
"$BUILD/make_icon" "$BUILD/AppIcon.iconset" > /dev/null
iconutil -c icns "$BUILD/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --deep --sign - "$APP"
echo "已生成 ${APP}（$(file "$APP/Contents/MacOS/PhotoLens" | sed 's/.*: //')）"

if [ "${1:-}" = "--release" ]; then
    mkdir -p dist
    ditto -c -k --keepParent "$APP" "dist/PhotoLens-$VERSION-universal.zip"
    echo "发布包：dist/PhotoLens-$VERSION-universal.zip"
fi

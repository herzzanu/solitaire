#!/bin/bash
# Builds build/Solitaire.app (universal: Intel + Apple Silicon, macOS 10.15+) and build/Solitaire.dmg.
# Optional: VERSION=1.2.3 ./build.sh  sets the app version (used by the release workflow).
set -euo pipefail
cd "$(dirname "$0")"

NAME=Solitaire
MIN=10.15
APP="build/$NAME.app"
TMP=build/tmp
# Sparkle (auto-update). Pinned to 2.9.x: the last line supporting macOS < 12 (2.10+ needs 12).
SPARKLE_VERSION=2.9.6
SPARKLE_SHA256=52bf9e88cdd972fc0c81501377a880e90d47031bd8ca5462488f843e2609e192
SPARKLE=".sparkle/$SPARKLE_VERSION"

if [ ! -d "$SPARKLE/Sparkle.framework" ]; then
  echo "==> Sparkle $SPARKLE_VERSION"
  # Unpack into a temp dir and move into place only when complete, so an interrupted run can't leave a broken cache.
  rm -rf "$SPARKLE" "$SPARKLE.partial"
  mkdir -p "$SPARKLE.partial"
  curl -fsSL -o "$SPARKLE.tar.xz" "https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz"
  echo "$SPARKLE_SHA256  $SPARKLE.tar.xz" | shasum -a 256 -c - >/dev/null
  tar -xf "$SPARKLE.tar.xz" -C "$SPARKLE.partial"
  rm "$SPARKLE.tar.xz"
  mv "$SPARKLE.partial" "$SPARKLE"
fi

rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks" "$TMP"

echo "==> Tests"
swiftc -swift-version 5 Sources/Model.swift Tests/main.swift -o "$TMP/tests"
"$TMP/tests"

echo "==> Compile"
for arch in x86_64 arm64; do
  swiftc -O -swift-version 5 -target "$arch-apple-macos$MIN" \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    -F "$SPARKLE" -framework Sparkle \
    Sources/*.swift -o "$TMP/$NAME-$arch"
done
lipo -create "$TMP/$NAME-x86_64" "$TMP/$NAME-arm64" -output "$APP/Contents/MacOS/$NAME"

echo "==> Icon"
cp Tools/MakeIcon.swift "$TMP/main.swift"
swiftc -swift-version 5 Sources/Model.swift Sources/CardArt.swift Sources/BoardView.swift "$TMP/main.swift" -o "$TMP/makeicon"
"$TMP/makeicon" "$TMP/icon.png" "$TMP/cards.png" Resources/cards
ICONSET="$TMP/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

echo "==> Bundle"
cp Info.plist "$APP/Contents/Info.plist"
if [ -n "${VERSION:-}" ]; then
  plutil -replace CFBundleShortVersionString -string "$VERSION" "$APP/Contents/Info.plist"
  plutil -replace CFBundleVersion -string "$VERSION" "$APP/Contents/Info.plist"
fi
cp -R Resources/cards "$APP/Contents/Resources/cards"
cp Resources/CARDS-LICENSE.txt "$APP/Contents/Resources/"
# No bundled Swift runtime: macOS 10.14.4+ ships it in /usr/lib/swift.
ditto "$SPARKLE/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
# XPC services are only needed by sandboxed apps.
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices" \
       "$APP/Contents/Frameworks/Sparkle.framework/XPCServices"
# Ad-hoc sign inside-out: Sparkle helpers, framework, then the app.
SF="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
codesign --force --sign - "$SF/Autoupdate"
codesign --force --sign - "$SF/Updater.app"
codesign --force --sign - "$APP/Contents/Frameworks/Sparkle.framework"
codesign --force --deep --sign - "$APP"

echo "==> Disk image"
STAGE="$TMP/dmg"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
# HFS+ so older macOS versions mount it without trouble.
hdiutil create -quiet -volname "$NAME" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "build/$NAME.dmg"
echo "==> Done: build/$NAME.dmg ($(du -h "build/$NAME.dmg" | cut -f1))"

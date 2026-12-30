#!/bin/bash
# BAEKCo 빌드 → dist/ (macOS .app.zip + Windows .zip)
# © 2027 BAEKCODE (백코드) · Developed by Sunyul Baek
set -euo pipefail
cd "$(dirname "$0")"
VER=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" macos/Info.plist)
APP="dist/BAEKCo.app"
rm -rf dist build && mkdir -p build "$APP/Contents/MacOS" "$APP/Contents/Resources"
SRC=macos/Sources; SDK_FLAGS=(-parse-as-library -import-objc-header "$SRC/VirtualDisplayPrivate.h")

# ── 아이콘: 앱 안의 백호(Tiger.swift)를 그대로 그려서 만든다 ──
swiftc -parse-as-library scripts/make_art.swift "$SRC/Tiger.swift" -o build/art && build/art build
ICONSET=build/AppIcon.iconset; mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon.png --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon.png --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

# ── macOS (Apple Silicon + Intel) ──
for A in arm64 x86_64; do swiftc -O "${SDK_FLAGS[@]}" -target $A-apple-macos14.0 "$SRC"/*.swift -o build/BAEKCo-$A & done; wait
lipo -create build/BAEKCo-arm64 build/BAEKCo-x86_64 -output "$APP/Contents/MacOS/BAEKCo"
cp macos/Info.plist "$APP/Contents/Info.plist"
cp macos/Resources/* macos/photos.sh build/tiger.png "$APP/Contents/Resources/"; chmod +x "$APP/Contents/Resources/photos.sh"
codesign --force --deep -s - "$APP"
(cd dist && ditto -c -k --keepParent "BAEKCo.app" "BAEKCo-macOS.zip")

# 개발 중에는 ./build.sh mac 으로 맥 앱만
[ "${1:-}" = mac ] && { echo "✅ v$VER (mac)"; exit 0; }

# ── Windows ──
W="build/BAEKCO Galaxy Mirroring"; mkdir -p "$W"
for f in windows/*.ps1; do printf '\xEF\xBB\xBF' > "$W/$(basename "$f")"; cat "$f" >> "$W/$(basename "$f")"; done  # UTF-8 BOM (PowerShell 5.1)
cp windows/*.bat "$W/"; cp assets/icon.ico assets/window-icon.png "$W/"
cp windows/README.txt "$W/README.txt"
(cd build && zip -qrX "../dist/BAEKCO-Galaxy-Mirroring-Windows.zip" "BAEKCO Galaxy Mirroring")

echo "✅ v$VER"; ls -la dist

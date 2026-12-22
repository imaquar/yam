#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=build/YAM.app
mkdir -p "$app/Contents/"{MacOS,Resources} build/cache
export CLANG_MODULE_CACHE_PATH="$PWD/build/cache"
xcrun swiftc -swift-version 5 -target "$(uname -m)-apple-macos26.0" Sources/*.swift -o "$app/Contents/MacOS/YAM"
xcrun swift Tools/Icon.swift
iconutil -c icns build/YAM.iconset -o "$app/Contents/Resources/YAM.icns"
cp Sources/mail.py "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>YAM</string>
<key>CFBundleIconFile</key><string>YAM.icns</string>
<key>CFBundleName</key><string>YAM</string>
<key>CFBundleIdentifier</key><string>local.yam.mail</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

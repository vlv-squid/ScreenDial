#!/bin/zsh
set -eu
export MACOSX_DEPLOYMENT_TARGET=15.0
ROOT="${0:A:h:h}"
cd "$ROOT"
mkdir -p ScreenDial.app/Contents/MacOS ScreenDial.app/Contents/Resources .build/ScreenDial.iconset
v=$(cat VERSION)
cat > ScreenDial.app/Contents/Info.plist <<PLIST
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ScreenDial</string>
<key>CFBundleIdentifier</key><string>local.screendial.mac</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$v</string><key>CFBundleShortVersionString</key><string>$v</string>
<key>CFBundleIconFile</key><string>ScreenDial</string>
<key>NSLocalNetworkUsageDescription</key><string>通过局域网读取和调节已配对的小米显示器音量。</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
swift Scripts/Icon.swift .build/ScreenDial.iconset
iconutil -c icns .build/ScreenDial.iconset -o ScreenDial.app/Contents/Resources/ScreenDial.icns
swiftc -target "$(uname -m)-apple-macosx${MACOSX_DEPLOYMENT_TARGET}" -O Sources/App/*.swift Sources/Hardware/*.swift Sources/Features/*.swift -o ScreenDial.app/Contents/MacOS/ScreenDial
cp LICENSE ScreenDial.app/Contents/Resources/LICENSE
zsh Scripts/helper.sh
if [[ -n "${SCREENDIAL_SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SCREENDIAL_SIGN_IDENTITY" ScreenDial.app
  codesign --verify --strict --deep ScreenDial.app
  details=$(codesign -dv --verbose=4 ScreenDial.app 2>&1)
  grep -q '^Authority=Developer ID Application:' <<< "$details" || {
    echo "Expected a Developer ID Application certificate" >&2
    exit 1
  }
else
  codesign --force --sign - ScreenDial.app
fi

#!/bin/zsh
set -eu
cd "${0:A:h:h}"
helper=ScreenDial.app/Contents/Helpers/ScreenDialKeys.app
mkdir -p "$helper/Contents/MacOS"
cat > "$helper/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ScreenDialKeys</string>
<key>CFBundleIdentifier</key><string>local.screendial.keys</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
swiftc -target "$(uname -m)-apple-macosx15.0" -O Sources/Hardware/BrightnessHID.swift Sources/KeyHelper/main.swift -o "$helper/Contents/MacOS/ScreenDialKeys"
if [[ -n "${SCREENDIAL_SIGN_IDENTITY:-}" ]]; then
  codesign --force --options runtime --timestamp --sign "$SCREENDIAL_SIGN_IDENTITY" "$helper"
else
  codesign --force --sign - "$helper"
fi
codesign --verify --strict "$helper"

#!/bin/zsh
set -eu
export MACOSX_DEPLOYMENT_TARGET=15.0
cd "${0:A:h}"
mkdir -p ScreenDial.app/Contents/MacOS
cat > ScreenDial.app/Contents/Info.plist <<PLIST
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ScreenDial</string>
<key>CFBundleIdentifier</key><string>local.screendial.mac</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$(cat VERSION)</string><key>CFBundleShortVersionString</key><string>$(cat VERSION)</string>
<key>CFBundleIconFile</key><string>ScreenDial</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
mkdir -p ScreenDial.app/Contents/Resources .build/ScreenDial.iconset
swift Icon.swift .build/ScreenDial.iconset
iconutil -c icns .build/ScreenDial.iconset -o ScreenDial.app/Contents/Resources/ScreenDial.icns
cat Hardware.swift Controls.swift MediaKeys.swift Updater.swift Studio.swift ScreenDial.swift > .build/main.swift
swiftc -O .build/main.swift -o ScreenDial.app/Contents/MacOS/ScreenDial
cp LICENSE ScreenDial.app/Contents/Resources/LICENSE
codesign --force --sign - ScreenDial.app

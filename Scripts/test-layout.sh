#!/bin/zsh
set -eu
cd "${0:A:h:h}"
mkdir -p .build/v313
lab=.build/v313/LayoutLab.app/Contents
mkdir -p "$lab/MacOS" "$lab/Resources"
cat > "$lab/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>ScreenDialLayoutLab</string>
<key>CFBundleIdentifier</key><string>local.screendial.layoutlab</string>
<key>CFBundleIconFile</key><string>ScreenDial.icns</string>
<key>CFBundleShortVersionString</key><string>$(cat VERSION)</string>
</dict></plist>
PLIST
if [[ -e ScreenDial.app/Contents/Resources/ScreenDial.icns ]];then
  cp ScreenDial.app/Contents/Resources/ScreenDial.icns "$lab/Resources/"
fi
clang -fobjc-arc -c Tests/LayoutLab/Virtual.m -o .build/v313/virtual.o
swiftc Sources/Hardware/*.swift Sources/Features/*.swift Sources/App/I18n.swift Sources/App/Controls.swift Sources/App/ScreenDial.swift Tests/LayoutLab/main.swift .build/v313/virtual.o -o "$lab/MacOS/ScreenDialLayoutLab"
"$lab/MacOS/ScreenDialLayoutLab"
"$lab/MacOS/ScreenDialLayoutLab" --reload

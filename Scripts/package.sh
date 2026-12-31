#!/bin/zsh
set -euo pipefail
ROOT="${0:A:h:h}"
cd "$ROOT"
v=$(cat VERSION)
echo "$v" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'
zsh Scripts/build.sh
codesign --verify --strict --deep ScreenDial.app
# Keep user media in dist. Only replace the current package files.
mkdir -p dist
arch=$(uname -m)
zip_name="ScreenDial-$v-$arch.zip"
dmg_name="ScreenDial-$v-$arch.dmg"
ditto -c -k --keepParent --norsrc ScreenDial.app "dist/$zip_name"

stage=".build/dmg-stage"
rm -rf "$stage"
mkdir -p "$stage"
ditto ScreenDial.app "$stage/ScreenDial.app"
ln -s /Applications "$stage/Applications"
cp LICENSE "$stage/LICENSE"
hdiutil create -volname "ScreenDial $v" -srcfolder "$stage" -ov -format UDZO "dist/$dmg_name"
rm -rf "$stage"

cp CHANGELOG.md dist/
(cd dist; shasum -a 256 "$dmg_name" "$zip_name" > SHA256SUMS; shasum -a 256 -c SHA256SUMS)

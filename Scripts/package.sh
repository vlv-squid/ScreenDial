#!/bin/zsh
set -euo pipefail
ROOT="${0:A:h:h}"
cd "$ROOT"
v=$(cat VERSION)
echo "$v" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'
if [[ -n "${SCREENDIAL_SIGN_IDENTITY:-}" ]]; then
  : "${SCREENDIAL_NOTARY_PROFILE:?Specify a notarytool keychain profile}"
  notarize() {
    xcrun notarytool submit "$1" --keychain-profile "$SCREENDIAL_NOTARY_PROFILE" --wait
    xcrun stapler staple "$2"
    xcrun stapler validate "$2"
  }
elif [[ -n "${SCREENDIAL_NOTARY_PROFILE:-}" || "${SCREENDIAL_REQUIRE_SIGNING:-0}" == 1 ]]; then
  echo "Missing Developer ID Application identity" >&2
  exit 1
fi
zsh Scripts/build.sh
codesign --verify --strict --deep ScreenDial.app
# Keep user media in dist. Only replace the current package files.
mkdir -p dist
arch=$(uname -m)
zip_name="ScreenDial-$v-$arch.zip"
dmg_name="ScreenDial-$v-$arch.dmg"
if [[ -n "${SCREENDIAL_SIGN_IDENTITY:-}" ]]; then
  ditto -c -k --keepParent --norsrc ScreenDial.app .build/notary.zip
  notarize .build/notary.zip ScreenDial.app
  spctl --assess --type execute --verbose ScreenDial.app
fi
ditto -c -k --keepParent --norsrc ScreenDial.app "dist/$zip_name"

stage=".build/dmg-stage"
rm -rf "$stage"
mkdir -p "$stage"
ditto ScreenDial.app "$stage/ScreenDial.app"
ln -s /Applications "$stage/Applications"
cp LICENSE "$stage/LICENSE"
hdiutil create -volname "ScreenDial $v" -srcfolder "$stage" -ov -format UDZO "dist/$dmg_name"
rm -rf "$stage"

if [[ -n "${SCREENDIAL_SIGN_IDENTITY:-}" ]]; then
  codesign --force --timestamp --sign "$SCREENDIAL_SIGN_IDENTITY" "dist/$dmg_name"
  notarize "dist/$dmg_name" "dist/$dmg_name"
fi
cp CHANGELOG.md dist/
(cd dist; shasum -a 256 "$dmg_name" "$zip_name" > SHA256SUMS; shasum -a 256 -c SHA256SUMS)

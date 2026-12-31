#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
v=$(cat VERSION)
echo "$v" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$'
zsh build.sh
codesign --verify --strict --deep ScreenDial.app
mkdir -p dist
name="ScreenDial-$v-$(uname -m).zip"
ditto -c -k --keepParent --norsrc ScreenDial.app "dist/$name"
cp CHANGELOG.md dist/
(cd dist; shasum -a 256 "$name" > SHA256SUMS; shasum -a 256 -c SHA256SUMS)

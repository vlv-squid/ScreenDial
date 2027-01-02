#!/bin/zsh
set -eu
export MACOSX_DEPLOYMENT_TARGET=15.0
ROOT="${0:A:h:h}"
cd "$ROOT"
mkdir -p .build/test
cp Tests/Tests.swift .build/test/main.swift
swiftc -target "$(uname -m)-apple-macosx${MACOSX_DEPLOYMENT_TARGET}" Sources/Hardware/*.swift Sources/Features/*.swift Sources/App/I18n.swift Sources/App/Controls.swift Sources/App/ScreenDial.swift .build/test/main.swift -o .build/test/check
.build/test/check

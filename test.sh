#!/bin/zsh
set -eu
export MACOSX_DEPLOYMENT_TARGET=15.0
cd "${0:A:h}"
mkdir -p .build
cat Hardware.swift Controls.swift MediaKeys.swift Updater.swift Studio.swift > .build/check.swift
sed '/^if CommandLine.arguments.contains("--check")/,$d' ScreenDial.swift >>.build/check.swift
cat Tests.swift >>.build/check.swift
swiftc .build/check.swift -o .build/check
.build/check

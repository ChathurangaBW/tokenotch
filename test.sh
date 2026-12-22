#!/bin/zsh
set -e
cd "${0:A:h}"
mkdir -p build
swiftc -swift-version 5 Sources/Usage.swift Sources/Layout.swift Tests/main.swift -o build/tests
build/tests

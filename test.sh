#!/bin/zsh
set -e
cd "${0:A:h}"
mkdir -p build
swiftc -swift-version 5 Sources/{Usage,Layout,CLI,Accounts,Live}.swift Tests/*.swift -o build/tests
build/tests

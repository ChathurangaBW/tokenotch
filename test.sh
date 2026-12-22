#!/bin/zsh
set -e
cd "${0:A:h}"
mkdir -p build
swiftc -swift-version 5 Sources/{Usage,Layout,CLI,Accounts,Live,Activity,SingleInstance}.swift Tests/*.swift -o build/tests
cleanup() {
  for f in ~/Library/Preferences/tokenotch-{tests,live,bad}-*.plist(N); do # left behind by macOS after the tests
    defaults delete ${f:t:r} >/dev/null 2>&1 || true
    rm -f $f
  done
}
trap cleanup EXIT
build/tests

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
# Older SDKs mark fewer types as safe to share, so check against the oldest one installed here.
sdk=(/Library/Developer/CommandLineTools/SDKs/MacOSX15.*.sdk(N))
if [[ -n $sdk ]]; then
  swiftc -typecheck -sdk $sdk[1] -swift-version 6 -target arm64-apple-macosx14.0 Sources/*.swift
fi
build/tests

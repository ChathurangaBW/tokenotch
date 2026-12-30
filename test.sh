#!/bin/zsh
set -e
cd "${0:A:h}"
mkdir -p build
swiftc -swift-version 5 Sources/{Usage,Layout,CLI,Accounts,Live,Activity,SingleInstance,OpenMenus,Pace,Season,Updates,Sessions,HoverText}.swift Tests/*.swift -o build/tests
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

# The Xcode project must match build.sh: same version, and every source file in it.
project=Tokenotch.xcodeproj/project.pbxproj
plist() { sed -n "s|.*<key>$1</key><string>\(.*\)</string>.*|\1|p" build.sh }
for pair in "MARKETING_VERSION $(plist CFBundleShortVersionString)" "CURRENT_PROJECT_VERSION $(plist CFBundleVersion)"; do
  key=${pair% *} value=${pair#* }
  if [[ $(grep -c "$key = $value;" $project) != 2 || $(grep -c "$key: \"$value\"" project.yml) != 1 ]]; then
    echo "FAIL $key in the Xcode project is not $value"; exit 1
  fi
done
for f in Sources/*.swift Tests/*.swift; do
  grep -q "path = ${f:t};" $project || { echo "FAIL ${f:t} is missing from the Xcode project"; exit 1; }
done
echo "The Xcode project matches build.sh"

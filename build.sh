#!/bin/zsh
# Builds and installs to ~/Applications/Tokenotch.app. With --zip, packages build/Tokenotch.zip instead.
set -e
cd "${0:A:h}"
APP="$PWD/build/Tokenotch.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Resources/AppIcon.icns Resources/MenuBarIcon.png "$APP/Contents/Resources/"
for arch in arm64 x86_64; do
  swiftc -O -swift-version 5 -target $arch-apple-macosx14.0 Sources/*.swift -o build/Tokenotch-$arch &
  pids+=($!)
done
for p in $pids; do wait $p; done
lipo -create build/Tokenotch-arm64 build/Tokenotch-x86_64 -output "$APP/Contents/MacOS/Tokenotch"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Tokenotch</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIdentifier</key><string>io.github.chathurangabw.tokenotch</string>
<key>CFBundleName</key><string>Tokenotch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.6.0</string>
<key>CFBundleVersion</key><string>16</string>
<key>NSHumanReadableCopyright</key><string>© 2026 ChathurangaBW. MIT License.</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$APP"
if [[ "$1" == --zip ]]; then # package for a GitHub release without installing
  ditto -c -k --keepParent "$APP" build/Tokenotch.zip
  # Attach both to the release: the app reads latest.json to find updates.
  printf '{"version":"%s","sha256":"%s","size":%s}\n' "$(plutil -extract CFBundleShortVersionString raw "$APP/Contents/Info.plist")" \
    "$(shasum -a 256 build/Tokenotch.zip | cut -d' ' -f1)" "$(stat -f %z build/Tokenotch.zip)" > build/latest.json
  echo "Packaged build/Tokenotch.zip and build/latest.json"; exit 0
fi
# Quit a running copy first: replacing the app under a live process would leave the old version running.
running=
if pgrep -xq Tokenotch; then
  running=1
  osascript -e 'tell application id "io.github.chathurangabw.tokenotch" to quit' >/dev/null 2>&1 || true
  sleep 1
fi
mkdir -p ~/Applications
ditto "$APP" ~/Applications/"Tokenotch.app"
touch ~/Applications/"Tokenotch.app" # refresh the Finder icon
[[ -n $running ]] && open ~/Applications/"Tokenotch.app"
echo "Installed ~/Applications/Tokenotch.app"

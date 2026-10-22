#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"

swift build -c release --product Koppy --disable-automatic-resolution
app="$PWD/dist/Koppy.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp .build/release/Koppy "$app/Contents/MacOS/Koppy"
cp Resources/Info.plist "$app/Contents/Info.plist"
if [[ -f Resources/Koppy.icns ]]; then
  cp Resources/Koppy.icns "$app/Contents/Resources/Koppy.icns"
fi
chmod 755 "$app/Contents/MacOS/Koppy"
codesign --force --deep --sign - "$app"
plutil -lint "$app/Contents/Info.plist"
echo "$app"

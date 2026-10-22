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
# Ad-hoc signatures default to a cdhash requirement, which changes on every build and
# silently invalidates the Accessibility grant. Pin the requirement to the bundle ID.
codesign --force --deep --sign - -r='designated => identifier "com.leo.koppy"' "$app"
plutil -lint "$app/Contents/Info.plist"
echo "$app"

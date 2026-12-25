#!/bin/sh
# Build Liquor.app into ~/Applications (or OUT_APP=... ./build.sh)
# Optional Developer ID signing & notarization:
#   SIGN_IDENTITY="Developer ID Application: ..." NOTARY_PROFILE="liquor-notary" ./build.sh
set -e
cd "$(dirname "$0")"
APP="${OUT_APP:-$HOME/Applications/Liquor.app}"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14 Sources/*.swift -o "$APP/Contents/MacOS/Liquor"
cat > "$APP/Contents/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Liquor</string>
<key>CFBundleDisplayName</key><string>Liquor</string>
<key>CFBundleIdentifier</key><string>io.github.hgoing.liquor</string>
<key>CFBundleExecutable</key><string>Liquor</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.5.2</string>
<key>CFBundleVersion</key><string>12</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PL
if command -v zig >/dev/null 2>&1; then
  zig cc -target x86_64-windows-gnu -municode tools/iconx.c -o "$APP/Contents/Resources/iconx.exe" -lshell32 -luser32 -lgdi32 -lole32
  rm -f "$APP/Contents/Resources/iconx.pdb"
fi
[ -f Resources/liquor.msstyles ] && cp Resources/liquor.msstyles "$APP/Contents/Resources/liquor.msstyles"
[ -f AppIcon.icns ] && cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

if [ "${SIGN_IDENTITY:-}" = "-" ]; then
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1
elif [ -n "${SIGN_IDENTITY:-}" ]; then
  codesign --force --deep --timestamp --options runtime --sign "$SIGN_IDENTITY" "$APP"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    NOTARY_ZIP="/tmp/liquor-notarize-$$.zip"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$NOTARY_ZIP"
    xcrun notarytool submit "$NOTARY_ZIP" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$APP"
    rm -f "$NOTARY_ZIP"
  fi
elif security find-identity -p codesigning 2>/dev/null | grep -q '"Liquor Local Dev"'; then
  codesign --force --deep --sign "Liquor Local Dev" "$APP" >/dev/null 2>&1
else
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1
fi
echo "built $APP"

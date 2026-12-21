#!/bin/zsh
# Build a double-clickable debug bundle at ./Trans2.app.
set -euo pipefail
cd "$(dirname "$0")"

swift build --disable-sandbox
BIN_DIR="$(swift build --disable-sandbox --show-bin-path)"

APP="Trans2 Dev.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"

cp "$BIN_DIR/Trans2" "$APP/Contents/MacOS/Trans2"
if [ -d "$BIN_DIR/CTranscribe.framework" ]; then
  cp -R "$BIN_DIR/CTranscribe.framework" "$APP/Contents/Frameworks/"
fi
if ! otool -l "$APP/Contents/MacOS/Trans2" | grep -Fq '@executable_path/../Frameworks'; then
  install_name_tool -add_rpath '@executable_path/../Frameworks' "$APP/Contents/MacOS/Trans2"
fi
for bundle in "$BIN_DIR"/*.bundle; do
  cp -R "$bundle" "$APP/Contents/Resources/"
done
for lproj in Sources/Trans2/Resources/*.lproj; do
  cp -R "$lproj" "$APP/Contents/Resources/"
done
cp Sources/Trans2/Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleExecutable</key>
	<string>Trans2</string>
	<key>CFBundleIdentifier</key>
	<string>com.metahumanz.trans2.dev</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>Trans2 Dev</string>
	<key>CFBundleDisplayName</key>
	<string>Trans2 Dev</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleShortVersionString</key>
	<string>0.1.0-dev</string>
	<key>CFBundleLocalizations</key>
	<array>
		<string>en</string>
		<string>zh-Hans</string>
		<string>ja</string>
	</array>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSHighResolutionCapable</key>
	<true/>
	<key>NSPrincipalClass</key>
	<string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP/Contents/Frameworks/CTranscribe.framework" 2>/dev/null || true
codesign --force --sign - "$APP/Contents/MacOS/Trans2" 2>/dev/null || true
codesign --force --sign - "$APP" 2>/dev/null || true

echo "Built $PWD/$APP"

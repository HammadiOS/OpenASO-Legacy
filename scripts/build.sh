#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
OUT="$PWD/dist"
APP="$OUT/OpenASO Legacy.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
SDK="$(xcrun --sdk macosx --show-sdk-path)"
xcrun swiftc -swift-version 5 -sdk "$SDK" -target x86_64-apple-macos13.0 -parse-as-library -O Sources/*.swift -o "$APP/Contents/MacOS/OpenASOLegacy"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>OpenASOLegacy</string>
<key>CFBundleIdentifier</key><string>com.openasolegacy.app</string>
<key>CFBundleName</key><string>OpenASO Legacy</string>
<key>CFBundleDisplayName</key><string>OpenASO Legacy</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHumanReadableCopyright</key><string>Based on MIT-licensed OpenASO methodology.</string>
</dict></plist>
PLIST
cp LICENSE "$APP/Contents/Resources/LICENSE.txt"
# Create original vector-style icon via built-in AppKit (no external assets).
xcrun swift scripts/icon.swift "$APP/Contents/Resources/AppIcon.icns"
plutil -lint "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
file "$APP/Contents/MacOS/OpenASOLegacy"
xcrun vtool -show-build "$APP/Contents/MacOS/OpenASOLegacy"
xcrun swiftc -swift-version 5 -sdk "$SDK" -target x86_64-apple-macos13.0 -parse-as-library Sources/Core.swift Tests/CoreTests.swift -o "$OUT/core-tests"
"$OUT/core-tests"
printf '%s\n' '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}' '{"jsonrpc":"2.0","id":2,"method":"tools/list"}' '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"list_watches","arguments":{}}}' | "$APP/Contents/MacOS/OpenASOLegacy" --mcp-stdio > "$OUT/mcp-smoke.jsonl"
python3 - <<'PY'
import json
rows=[json.loads(line) for line in open('dist/mcp-smoke.jsonl')]
assert len(rows)==3
assert rows[0]['result']['serverInfo']['name']=='openaso-legacy'
assert len(rows[1]['result']['tools'])==7
assert rows[2]['result']['isError'] is False
print('MCP smoke test passed')
PY
# A standard drag-and-drop disk image. Ad hoc signed, not Apple-notarized.
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto "$APP" "$STAGE/OpenASO Legacy.app"
ln -s /Applications "$STAGE/Applications"
hdiutil create -volname "OpenASO Legacy" -srcfolder "$STAGE" -format UDZO -ov "$OUT/OpenASO-Legacy-0.1.0-Intel.dmg"
hdiutil verify "$OUT/OpenASO-Legacy-0.1.0-Intel.dmg"
(cd "$OUT" && shasum -a 256 OpenASO-Legacy-0.1.0-Intel.dmg > OpenASO-Legacy-0.1.0-Intel.dmg.sha256)
ls -lh "$OUT/"*.dmg

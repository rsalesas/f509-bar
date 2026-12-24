#!/bin/bash
# Builds a universal "build/F509 Bar.app".
# SIGN_ID picks the signing identity (default Apple Development; release.sh passes Developer ID).
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(tr -d '[:space:]' < VERSION)
[[ "$version" =~ ^[0-9]+(\.[0-9]+)+$ ]] || { echo "odd VERSION: $version" >&2; exit 1; }
id="${SIGN_ID:-Apple Development}"
flags=(-c release --arch arm64 --arch x86_64)
swift build "${flags[@]}" --product F509Bar
bin=$(swift build "${flags[@]}" --show-bin-path)
app="build/F509 Bar.app"; rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin/F509Bar" "$app/Contents/MacOS/F509Bar"
# Local symbols and debug entries name folders on the machine that built it.
strip -S -x "$app/Contents/MacOS/F509Bar"
cp -R "$bin"/UpdateKit_*.bundle "$app/Contents/Resources/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>CFBundleIdentifier</key><string>com.salesas.f509bar</string>
<key>CFBundleName</key><string>F509 Bar</string>
<key>CFBundleDisplayName</key><string>F509 Bar</string>
<key>CFBundleExecutable</key><string>F509Bar</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSHumanReadableCopyright</key><string>Copyright © 2026 Robert Salesas</string>
<key>NSLocalNetworkUsageDescription</key><string>F509 Bar reads signal, battery and data usage from your router.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
P
plutil -lint -s "$app/Contents/Info.plist"
stamp=--timestamp=none; [[ "$id" == "Developer ID"* ]] && stamp=--timestamp
codesign --force --options runtime "$stamp" -s "$id" "$app"
codesign --verify --strict "$app"
echo "Built $app $version"

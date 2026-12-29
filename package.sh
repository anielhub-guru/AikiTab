#!/bin/bash
set -eu
cd "$(dirname "$0")"
app=AikiTab.app
mkdir -p "$app/Contents/MacOS"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
universal() {
    local out="$1"
    shift
    for arch in x86_64 arm64; do
        swiftc -parse-as-library -O -target "$arch-apple-macos13.0" "$@" -o "$scratch/$arch"
    done
    lipo -create "$scratch/x86_64" "$scratch/arm64" -output "$out"
}
universal "$app/Contents/MacOS/AikiTab" Sources/*.swift
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.aikitab.desktop</string>
<key>CFBundleExecutable</key><string>AikiTab</string>
<key>CFBundleName</key><string>AikiTab</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>10</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
setup="Install AikiTab.app"
mkdir -p "$setup/Contents/MacOS" "$setup/Contents/Resources"
universal "$setup/Contents/MacOS/Setup" Installer/Setup.swift
cp "$app/Contents/Info.plist" "$setup/Contents/Info.plist"
plist="$setup/Contents/Info.plist"
plutil -replace CFBundleIdentifier -string local.aikitab.installer "$plist"
plutil -replace CFBundleName -string "Install AikiTab" "$plist"
plutil -replace CFBundleExecutable -string Setup "$plist"
plutil -remove LSUIElement "$plist"
cp Installer/setup.sh "$setup/Contents/Resources/"
ditto "$app" "$setup/Contents/Resources/AikiTab.app"
codesign --force --sign - "$setup"
codesign --verify --deep --strict "$setup"
ditto -c -k --keepParent "$setup" "Install AikiTab.zip"
zip -q -X "Install AikiTab.zip" LICENSE

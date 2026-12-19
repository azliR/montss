#!/usr/bin/env bash
# Builds a release binary and wraps it into an ad-hoc signed build/Montss.app.
# Env: VERSION (default 0.1.0), BUILD_NUMBER (default 1), UNIVERSAL=1 for an arm64 + x86_64 binary.
set -euo pipefail

cd "$(dirname "$0")/.."

version="${VERSION:-0.1.0}"
build_number="${BUILD_NUMBER:-1}"
build_flags=(-c release)
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
    build_flags+=(--arch arm64 --arch x86_64)
fi

swift build "${build_flags[@]}"
bin_dir="$(swift build "${build_flags[@]}" --show-bin-path)"

app="build/Montss.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin_dir/Montss" "$app/Contents/MacOS/Montss"
# Icon comes from scripts/make-icon.swift (committed output; rerun the script after changing the design).
mkdir -p "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key>
    <string>local.montss</string>
    <key>CFBundleName</key>
    <string>Montss</string>
    <key>CFBundleExecutable</key>
    <string>Montss</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${version}</string>
    <key>CFBundleVersion</key>
    <string>${build_number}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$app"
echo "Built $app"

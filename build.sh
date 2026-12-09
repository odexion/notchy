#!/bin/zsh
# Builds Notchy.app (Apple silicon) into ./build.
#   --install  replace the installed copy (in /Applications, like the installer) and launch it
#   --release  also zip it as build/Notchy-<version>-arm64.zip and sign the zip for the updater
# The version comes from the latest git tag, or from NOTCHY_VERSION (scripts/release.sh sets it).
set -euo pipefail
cd "$(dirname "$0")"

VERSION=${NOTCHY_VERSION:-$( (git describe --tags --abbrev=0 2>/dev/null || true) | sed 's/^v//')}
VERSION=${VERSION:-0.0.0}
# Grows with every commit, which is all CFBundleVersion needs.
BUILD=$(git rev-list --count HEAD)

swift build -c release --arch arm64 --product Notchy
swift build -c release --arch arm64 --product MediaBridge
BIN=$(swift build -c release --arch arm64 --show-bin-path)

APP=build/Notchy.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN/Notchy" "$APP/Contents/MacOS/Notchy"
cp "$BIN/libMediaBridge.dylib" "$APP/Contents/Frameworks/"
cp Resources/*.svg Resources/bongocat.woff Resources/BongoCat-LICENSE.txt Resources/AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.odexion.notchy</string>
    <key>CFBundleName</key><string>Notchy</string>
    <key>CFBundleDisplayName</key><string>Notchy</string>
    <key>CFBundleExecutable</key><string>Notchy</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHumanReadableCopyright</key><string>© 2026 Odexion</string>
</dict>
</plist>
EOF

codesign --force --sign - "$APP/Contents/Frameworks/libMediaBridge.dylib"
codesign --force --sign - "$APP"
echo "Built $APP"

for arg in "$@"; do
    case "$arg" in
    --release)
        ZIP="build/Notchy-$VERSION-arm64.zip"
        rm -f "$ZIP"
        ditto -c -k --keepParent "$APP" "$ZIP"
        swift scripts/sign-update.swift sign "$ZIP" > "$ZIP.sig"
        echo "Packaged and signed $ZIP"
        ;;
    --install)
        # /Applications if it's writable, else ~/Applications.
        DEST=/Applications
        [ -w "$DEST" ] || DEST=~/Applications
        pkill -x Notchy || true
        # Opening while the old copy is still quitting fails with error -600.
        while pgrep -x Notchy >/dev/null; do sleep 0.1; done
        mkdir -p "$DEST"
        rm -rf "$DEST/Notchy.app"
        cp -R "$APP" "$DEST/"
        open "$DEST/Notchy.app"
        echo "Installed to $DEST/Notchy.app"
        ;;
    esac
done

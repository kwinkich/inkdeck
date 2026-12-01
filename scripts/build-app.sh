#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
developer="$(xcode-select -p)"
if [[ -z "${SDKROOT:-}" && "$developer" == /Library/Developer/CommandLineTools && -d "$developer/SDKs/MacOSX26.sdk" ]]; then
    # Some newer Command Line Tools SDKs omit the SwiftUI State macro plugin.
    export SDKROOT="$developer/SDKs/MacOSX26.sdk"
fi
minimum_os="$(plutil -extract LSMinimumSystemVersion raw "$root/scripts/Info.plist")"
build_architecture() {
    local architecture="$1"
    # Dependencies ship in the app, so they can share the app's macOS floor.
    # This avoids linking legacy Swift compatibility libraries for Intel.
    swift build --build-system native -c release --arch "$architecture" \
        -Xswiftc -target -Xswiftc "${architecture}-apple-macosx${minimum_os}" >&2 || return
    swift build --build-system native -c release --arch "$architecture" --show-bin-path
}

arm64_bin="$(build_architecture arm64)"
x86_64_bin="$(build_architecture x86_64)"
mkdir -p "$root/dist"
work="$(mktemp -d "$root/dist/.inkdeck.XXXXXXXX")"
trap 'rm -rf -- "$work"' EXIT
app="$work/Inkdeck.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$work/Inkdeck.iconset"
executable="$app/Contents/MacOS/Inkdeck"
lipo -create "$arm64_bin/Inkdeck" "$x86_64_bin/Inkdeck" -output "$executable"
case "$(lipo -archs "$executable")" in
    "x86_64 arm64"|"arm64 x86_64") ;;
    *) printf 'Expected a Universal 2 executable (arm64 and x86_64).\n' >&2; exit 1 ;;
esac
chmod 755 "$executable"
/usr/bin/install -m 644 "$root/scripts/Info.plist" "$app/Contents/Info.plist"
cp "$root/.build/checkouts/ZIPFoundation/LICENSE" "$app/Contents/Resources/ZIPFoundation-LICENSE.txt"

swift "$root/scripts/make-icon.swift" "$work/icon.png"
for size in 16 32 128 256 512; do
    double=$((size * 2))
    sips -z "$size" "$size" "$work/icon.png" --out "$work/Inkdeck.iconset/icon_${size}x${size}.png" >/dev/null
    sips -z "$double" "$double" "$work/icon.png" --out "$work/Inkdeck.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$work/Inkdeck.iconset" -o "$app/Contents/Resources/Inkdeck.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"

version="$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")"
installer="Inkdeck-${version}-universal.pkg"
mkdir "$work/payload"
ditto "$app" "$work/payload/Inkdeck.app"
pkgbuild --analyze --root "$work/payload" "$work/components.plist"
/usr/libexec/PlistBuddy -c 'Set :0:BundleIsRelocatable false' "$work/components.plist" 2>/dev/null ||
    /usr/libexec/PlistBuddy -c 'Add :0:BundleIsRelocatable bool false' "$work/components.plist"
pkgbuild --root "$work/payload" --component-plist "$work/components.plist" \
    --identifier local.inkdeck.reader.pkg --version "$version" \
    --install-location /Applications "$work/Inkdeck.pkg"
productbuild --synthesize --product "$root/scripts/installer-requirements.plist" \
    --package "$work/Inkdeck.pkg" "$work/Distribution.xml"
productbuild --distribution "$work/Distribution.xml" --package-path "$work" "$work/$installer"

if [[ -e "$root/dist/Inkdeck.app" ]]; then
    mv "$root/dist/Inkdeck.app" "$work/previous.app"
fi
if ! mv "$app" "$root/dist/Inkdeck.app"; then
    if [[ -e "$work/previous.app" ]]; then
        mv "$work/previous.app" "$root/dist/Inkdeck.app"
    fi
    exit 1
fi
mv "$work/$installer" "$root/dist/$installer"
printf 'Built %s\n' "$root/dist/Inkdeck.app" "$root/dist/$installer"

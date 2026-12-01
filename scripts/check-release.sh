#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

bash scripts/test.sh
bash scripts/build-app.sh

version="$(plutil -extract CFBundleShortVersionString raw dist/Inkdeck.app/Contents/Info.plist)"
installer="dist/Inkdeck-${version}-universal.pkg"
executable="dist/Inkdeck.app/Contents/MacOS/Inkdeck"

architectures="$(lipo -archs "$executable")"
case "$architectures" in
    "x86_64 arm64"|"arm64 x86_64") ;;
    *) printf 'Not a Universal 2 executable: %s\n' "$architectures" >&2; exit 1 ;;
esac

minimum="$(otool -l "$executable" | awk '/LC_BUILD_VERSION/{found=1} found && /minos/{print $2; exit}')"
if [[ "$minimum" != "14.0" ]]; then
    printf 'Unexpected deployment target: %s\n' "${minimum:-unknown}" >&2
    exit 1
fi

codesign --verify --strict --all-architectures dist/Inkdeck.app

printf 'Architectures: %s\n' "$architectures"
printf 'Deployment target: %s\n' "$minimum"
printf 'Package: %s\n' "$installer"

if pkgutil --check-signature "$installer" | grep -q 'Status: signed'; then
    printf 'Installer signature: Developer ID present.\n'
else
    printf 'Installer signature: missing. Developer ID Installer signing and notarization are still required for public distribution.\n' >&2
    if [[ "${INKDECK_ALLOW_UNSIGNED:-0}" != "1" ]]; then
        exit 2
    fi
fi

if spctl --assess --type install "$installer" >/dev/null 2>&1; then
    printf 'Gatekeeper: accepted.\n'
else
    printf 'Gatekeeper: rejected until the package is signed and notarized.\n' >&2
    if [[ "${INKDECK_ALLOW_UNSIGNED:-0}" != "1" ]]; then
        exit 2
    fi
fi

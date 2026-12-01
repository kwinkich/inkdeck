#!/bin/bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
developer="$(xcode-select -p)"
if [[ -z "${SDKROOT:-}" && "$developer" == /Library/Developer/CommandLineTools && -d "$developer/SDKs/MacOSX26.sdk" ]]; then
    # Some newer Command Line Tools SDKs omit the SwiftUI State macro plugin.
    export SDKROOT="$developer/SDKs/MacOSX26.sdk"
fi

# SwiftPM occasionally fails to load the Testing macro plugin during an
# incremental rebuild. Re-running picks up the fully built plugin.
for attempt in 1 2 3; do
    if swift test "$@"; then
        exit 0
    fi
    if [[ "$attempt" -lt 3 ]]; then
        printf '\nTest run %d failed; retrying after the incremental build...\n' "$attempt" >&2
    fi
done
exit 1

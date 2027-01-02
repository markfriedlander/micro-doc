#!/bin/bash
# The line between phone and Watch (app/Shared/WatchMarks.swift, ReadingState.hear), tried on the Mac alone.
set -euo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cp "$R/tools/test_watchmarks.swift" "$T/main.swift"
xcrun swiftc -O -swift-version 5 "$T/main.swift" "$R/app/Shared/WatchMarks.swift" "$R/app/MicroDoc/Combining.swift" "$R/app/MicroDoc/ReadingState.swift" -o "$T/test"
"$T/test" "${1:-20000}"

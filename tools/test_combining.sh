#!/bin/bash
# The rule that combines two devices' reading (app/MicroDoc/Combining.swift), tried on the Mac alone.
set -euo pipefail
R="$(cd "$(dirname "$0")/.." && pwd)"; T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
cp "$R/tools/test_combining.swift" "$T/main.swift"
xcrun swiftc -O -swift-version 5 "$T/main.swift" "$R/app/MicroDoc/Combining.swift" "$R/app/MicroDoc/ReadingState.swift" -o "$T/test"
# --compare A B: two phones' real records, and what each would show once combined.
if [ "${1:-}" = --compare ]; then "$T/test" 1 compare "$2" "$3"; exit; fi
N="${1:-2000}"; BAD=0; PIDS=()
for p in order two three clocks lost; do "$T/test" "$N" $p & PIDS+=($!); done
if [ -n "${2:-}" ]; then "$T/test" "$N" file "$2" & PIDS+=($!); fi
for p in "${PIDS[@]}"; do wait "$p" || BAD=1; done
[ $BAD = 0 ] && echo "ALL RIGHT" || { echo "NOT RIGHT"; exit 1; }

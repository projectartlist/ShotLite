#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
DEVELOPER_DIR_ACTIVE="$(xcode-select -p 2>/dev/null || true)"
CLT_FRAMEWORKS="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
CLT_LIB="/Library/Developer/CommandLineTools/Library/Developer/usr/lib"

# Full Xcode provides Swift Testing natively; standalone Command Line Tools need explicit framework search paths.
if [[ "$DEVELOPER_DIR_ACTIVE" == *".app/Contents/Developer"* ]]; then
  swift test --package-path "$ROOT_DIR" \
    --disable-xctest \
    --enable-swift-testing
else
  swift test --package-path "$ROOT_DIR" \
    --disable-xctest \
    --enable-swift-testing \
    -Xswiftc -F -Xswiftc "$CLT_FRAMEWORKS" \
    -Xlinker -F -Xlinker "$CLT_FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$CLT_FRAMEWORKS" \
    -Xlinker -rpath -Xlinker "$CLT_LIB"
fi

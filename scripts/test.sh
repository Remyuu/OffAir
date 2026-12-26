#!/bin/bash
# Runs the tests. With full Xcode installed, plain `swift test` is enough. With only the
# Command Line Tools, SwiftPM does not find the Testing framework on its own, so this script
# points it there.
set -euo pipefail
cd "$(dirname "$0")/.."
CLT=/Library/Developer/CommandLineTools/Library/Developer
if [[ "$(xcode-select -p)" == /Library/Developer/CommandLineTools* && -d "$CLT/Frameworks/Testing.framework" ]]; then
  exec swift test \
    -Xswiftc -F"$CLT/Frameworks" \
    -Xlinker -F"$CLT/Frameworks" -Xlinker -rpath -Xlinker "$CLT/Frameworks" \
    -Xlinker -L"$CLT/usr/lib" -Xlinker -rpath -Xlinker "$CLT/usr/lib" "$@"
fi
exec swift test "$@"

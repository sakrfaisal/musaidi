#!/bin/bash
set -euo pipefail
musaidi_root="$(cd "$(dirname "$0")/.." && pwd)"
musaidi_cache="${TMPDIR:-/tmp}/musaidi-verification"
mkdir -p "$musaidi_cache"
export CLANG_MODULE_CACHE_PATH="$musaidi_cache/modules"
export SWIFTPM_MODULECACHE_OVERRIDE="$musaidi_cache/modules"
musaidi_developer="${DEVELOPER_DIR:-$(xcode-select -p)}"
musaidi_arguments=(test -j 1 --disable-sandbox --disable-xctest --enable-swift-testing --scratch-path "$musaidi_cache/build" --cache-path "$musaidi_cache/packages")
# Command Line Tools ship Swift Testing outside SwiftPM's default framework search path.
if [[ "$musaidi_developer" == */CommandLineTools ]]; then
    musaidi_frameworks="$musaidi_developer/Library/Developer/Frameworks"
    musaidi_arguments+=(-Xswiftc -F -Xswiftc "$musaidi_frameworks" -Xlinker -F -Xlinker "$musaidi_frameworks" -Xlinker -rpath -Xlinker "$musaidi_frameworks" -Xlinker -rpath -Xlinker "$musaidi_developer/Library/Developer/usr/lib")
fi
cd "$musaidi_root"
swift "${musaidi_arguments[@]}"

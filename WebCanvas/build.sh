#!/bin/sh
# Builds the web player as a page gets it: small, with no debug information. JavaScriptKit's packaging only warns when
# wasm-opt, which does that, isn't installed, and leaves a file several times as big; this stops instead.
set -eu
cd "$(dirname "$0")"
command -v wasm-opt > /dev/null || {
    echo "wasm-opt isn't installed. It's part of Binaryen: brew install binaryen, or" \
        "https://github.com/WebAssembly/binaryen/releases" >&2
    exit 1
}
swift package --swift-sdk swift-6.4.4-RELEASE_wasm-embedded js -c release --product "${1:-WebCanvasDemo}"

#!/usr/bin/env bash
# CLT macOS 27.3 SDK turns @State into SwiftUIMacros.StateMacro, whose plugin
# is only bundled in full Xcode. Fall back to MacOSX26.5.sdk when building with CLT.
if [ -z "${SDKROOT:-}" ]; then
    CLT_26_SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk"
    if [ -d "$CLT_26_SDK" ] && ! xcodebuild -version >/dev/null 2>&1; then
        export SDKROOT="$CLT_26_SDK"
    fi
fi

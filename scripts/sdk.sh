#!/bin/bash
# Prints the macOS SDK to compile with. Used by build.sh and by the app when it compiles tools.
# From macOS 27 on, SwiftUI's @State is a macro whose compiler plugin ships only with Xcode, not with the
# Command Line Tools. Without the plugin, use the macOS 26 SDK that the Command Line Tools may also contain.
set -euo pipefail

SDK=$(xcrun --sdk macosx --show-sdk-path)
TOOLS=${SDK%/SDKs/*}
if [[ "$TOOLS" == */CommandLineTools && "$(xcrun --sdk macosx --show-sdk-version | cut -d. -f1)" -ge 27 &&
      ! -e "$TOOLS/usr/lib/swift/host/plugins/libSwiftUIMacros.dylib" ]]; then
  SDK=$(ls -d "$TOOLS"/SDKs/MacOSX26*.sdk 2>/dev/null | sort -V | tail -1 || true)
  if [[ -z "$SDK" ]]; then
    cat >&2 <<'TEXT'
Apple's Command Line Tools for macOS 27 lack a part that ShapeShift needs (the SwiftUI macros). Xcode has it.
Install Xcode from the App Store (free), open it once, then run this in Terminal:
  sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
After that, install or open ShapeShift again.
TEXT
    exit 1
  fi
fi
echo "$SDK"

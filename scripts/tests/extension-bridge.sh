#!/bin/bash
# Build the bridge's real NookWeb dependencies without requiring an Xcode build.
set -euo pipefail
cd "$(dirname "$0")/../.."
d=$(mktemp -d)
trap 'rm -rf "$d"' EXIT
web=Packages/NookWeb/Sources/NookWeb
xcrun swiftc -emit-module -emit-library -static -module-name NookSettings \
  Packages/NookSettings/Sources/NookSettings/AlborKeychainGate.swift -o "$d/libNookSettings.a"
xcrun swiftc -emit-module -emit-library -static -module-name NookWeb -I "$d" \
  "$web/AlborWebCryptoKey.swift" "$web/AlborInspection.swift" -o "$d/libNookWeb.a"
xcrun swiftc -I "$d" -L "$d" -lNookWeb -lNookSettings \
  Nook/Managers/ExtensionManager/ExtensionCompat[A-Z]*.swift scripts/tests/ExtensionCompatBridgeCheck.swift \
  -o "$d/bridge"
"$d/bridge"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build
source scripts/toolchain.sh
xcrun swiftc "${CONVOY_SWIFT_FLAGS[@]}" -swift-version 5 -O Sources/ConvoyCore/*.swift Sources/ConvoyChecks/main.swift -o build/ConvoyChecks
./build/ConvoyChecks

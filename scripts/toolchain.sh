#!/bin/bash
# Local workaround for a mixed-version Command Line Tools installation.
# Normal Xcode installations do not need this. System files are never changed.
CONVOY_SWIFT_FLAGS=(-target "$(uname -m)-apple-macosx14.0")
if [ -f /Library/Developer/CommandLineTools/usr/include/swift/module.modulemap ] &&
   [ -f /Library/Developer/CommandLineTools/usr/include/swift/bridging.modulemap ] &&
   [ "$(xcode-select -p)" = /Library/Developer/CommandLineTools ]; then
  CONVOY_SWIFT_FLAGS+=(-vfsoverlay "$PWD/scripts/toolchain-overlay.json"
    -Xcc -ivfsoverlay -Xcc "$PWD/scripts/toolchain-overlay.json"
    -module-cache-path "$PWD/build/module-cache")
fi

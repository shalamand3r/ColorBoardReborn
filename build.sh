#!/bin/bash
set -euo pipefail
DIR="$(cd "$(dirname "$0")" && pwd)"
xcrun -sdk iphoneos clang -arch arm64 -arch arm64e -mios-version-min=15.0 -fobjc-arc -O2 -dynamiclib \
  -install_name /Library/MobileSubstrate/DynamicLibraries/ColorBoardReborn.dylib \
  -framework Foundation -framework UIKit -framework CoreGraphics \
  "$DIR/ColorBoardReborn.m" -o "$DIR/ColorBoardReborn.dylib"
ldid -S "$DIR/ColorBoardReborn.dylib"

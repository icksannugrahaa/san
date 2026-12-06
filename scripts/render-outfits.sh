#!/bin/bash
# render-outfits.sh — compile and run the Sandroid outfit planche renderer
# NOT in CI. Run manually: bash scripts/render-outfits.sh
# Output: /tmp/san-outfits.png

set -e
cd "$(dirname "$0")/.."

SDK=$(xcrun --sdk macosx --show-sdk-path)

echo "Compiling renderer..."
swiftc \
  -parse-as-library \
  -sdk "$SDK" \
  -target arm64-apple-macosx15.0 \
  SanApple/Sources/SanKit/IslandScreenGeometry.swift \
  SanApple/Sources/SanKit/IslandTypes.swift \
  SanApple/Sources/SanKit/SandroidWardrobe.swift \
  SanApple/Sources/SanKit/BotEngine.swift \
  SanApple/Sources/SanKit/SandroidOutfitDrawing.swift \
  scripts/RenderOutfits.swift \
  -framework AppKit \
  -framework SwiftUI \
  -o /tmp/san-render-outfits \
  2>&1

echo "Running renderer..."
/tmp/san-render-outfits
echo "Opening..."
open /tmp/san-outfits.png

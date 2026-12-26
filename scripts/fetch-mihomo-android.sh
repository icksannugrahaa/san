#!/usr/bin/env bash
# Fetches the official Mihomo Android arm64 binary on-demand into jniLibs so it stays
# outside git (MIT repo remains clean). Uses GitHub redirect to avoid api.github.com limits.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT_DIR="${REPO_ROOT}/android/app/src/main/jniLibs/arm64-v8a"
OUT_BIN="${OUT_DIR}/libmihomo.so"

mkdir -p "$OUT_DIR"

echo "→ Resolving latest MetaCubeX/mihomo tag via redirect…"
LOCATION=$(curl -fsSI "https://github.com/MetaCubeX/mihomo/releases/latest" | awk -F': ' 'tolower($1)=="location"{print $2}' | tr -d '\r')
TAG="${LOCATION##*/releases/tag/}"
TAG="${TAG%%\?*}"
TAG="${TAG%%#*}"

if [[ -z "$TAG" || "$TAG" != v* ]]; then
  echo "✗ Could not resolve Mihomo release tag from Location: ${LOCATION}" >&2
  exit 1
fi

echo "→ Latest tag: ${TAG}"
TMP_GZ=$(mktemp)
trap 'rm -f "$TMP_GZ"' EXIT

ASSET_PRIMARY="mihomo-android-arm64-v8-${TAG}.gz"
ASSET_FALLBACK="mihomo-android-arm64-${TAG}.gz"
URL_PRIMARY="https://github.com/MetaCubeX/mihomo/releases/download/${TAG}/${ASSET_PRIMARY}"
URL_FALLBACK="https://github.com/MetaCubeX/mihomo/releases/download/${TAG}/${ASSET_FALLBACK}"

if curl -fL --progress-bar "$URL_PRIMARY" -o "$TMP_GZ"; then
  echo "→ Downloaded ${ASSET_PRIMARY}"
elif curl -fL --progress-bar "$URL_FALLBACK" -o "$TMP_GZ"; then
  echo "→ Downloaded ${ASSET_FALLBACK}"
else
  echo "✗ Failed to download Android Mihomo asset for ${TAG}" >&2
  exit 1
fi

gzip -dc "$TMP_GZ" > "${OUT_BIN}.tmp"
chmod 0755 "${OUT_BIN}.tmp"
mv "${OUT_BIN}.tmp" "$OUT_BIN"
echo "✓ Installed ${OUT_BIN} ($(ls -lh "$OUT_BIN" | awk '{print $5}'))"

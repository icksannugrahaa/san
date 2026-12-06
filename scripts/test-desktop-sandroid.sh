#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/san-desktop.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc SanApple/Sources/App/DesktopSandroidLogic.swift \
    tests/DesktopSandroidTests.swift -o "$TEST_DIR/desktop-sandroid-tests"
"$TEST_DIR/desktop-sandroid-tests"

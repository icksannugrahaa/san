#!/usr/bin/env bash
# The Mac side of the SanDock link (docs/SANDOCK_LINK.md): what the screen shows for the island's picture,
# the line's fields, and the button's decisions against the request still pending. Pure file only:
# no Bluetooth, no AppState.
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/san-sandock-link.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete \
    SanApple/Sources/SanKit/SanDockLinkScreen.swift tests/SanDockLinkTests.swift -o "$TEST_DIR/sandock-link-tests"
"$TEST_DIR/sandock-link-tests"

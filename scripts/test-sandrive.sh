#!/usr/bin/env bash
# Swift 6 unit tests for SanDriveClient (SanApple/Sources/SanKit/SanDriveClient.swift).
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/san-sandrive.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete \
    SanApple/Sources/SanKit/SanDriveClient.swift \
    tests/SanDriveTests.swift \
    -o "$TEST_DIR/sandrive-tests"
"$TEST_DIR/sandrive-tests"

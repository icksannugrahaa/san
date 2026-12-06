#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/san-sandroid-room.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete \
    SanApple/Sources/App/SandroidRoom.swift SanApple/Sources/App/GitHubPulse.swift \
    tests/SandroidRoomTests.swift -o "$TEST_DIR/sandroid-room-tests"
"$TEST_DIR/sandroid-room-tests"

#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/san-launch.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc SanApple/Sources/App/LaunchScript.swift SanApple/Sources/App/TerminalTarget.swift \
    tests/SessionLaunchTests.swift -o "$TEST_DIR/launch-tests"
"$TEST_DIR/launch-tests"

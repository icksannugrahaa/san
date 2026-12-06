#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/san-github-activity.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc SanApple/Sources/App/GitHubActivity.swift \
    tests/GitHubActivityTests.swift -o "$TEST_DIR/github-activity-tests"
"$TEST_DIR/github-activity-tests"

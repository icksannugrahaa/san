#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete \
    SanApple/Sources/App/DevToolsLogic.swift \
    SanApple/Sources/App/PasswordGenerator.swift \
    tests/DevToolsAndPasswordTests.swift \
    -o "$WORK/devtools-tests"
"$WORK/devtools-tests"

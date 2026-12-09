#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete \
    SanApple/Sources/App/TempMailLogic.swift tests/TempMailTests.swift \
    -o "$WORK/tempmail-tests"
"$WORK/tempmail-tests"

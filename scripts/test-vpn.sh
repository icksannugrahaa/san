#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete \
    SanApple/Sources/App/SanVPN/SanVPNModels.swift \
    SanApple/Sources/App/SanVPN/SanVPNLogic.swift \
    tests/VPNTests.swift \
    -o "$WORK/vpn-tests"
"$WORK/vpn-tests"

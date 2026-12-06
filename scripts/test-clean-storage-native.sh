#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
{
    cat SanApple/Sources/App/CleanStorage.swift
    printf '\nimport Combine\nimport AppKit\n'
    awk '/^@MainActor/ { model = 1 } /^struct CleanStorageIslandView/ { exit } model { print }' \
        SanApple/Sources/App/CleanStorageIslandView.swift
    cat tests/CleanStorageNativeTests.swift
} | swiftc -swift-version 6 -strict-concurrency=complete -parse-as-library - -o "$WORK/native"
"$WORK/native"

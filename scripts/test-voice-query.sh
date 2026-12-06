#!/usr/bin/env bash
set -e
echo "Running VoiceQuery tests…"
swiftc -o /tmp/voice-query-tests \
  tests/VoiceTestStubs.swift \
  tests/PillFixture.swift \
  SanApple/Sources/App/Voice/VoiceIntent.swift \
  SanApple/Sources/App/Voice/EntityResolver.swift \
  SanApple/Sources/App/Voice/IntentParser.swift \
  SanApple/Sources/App/Voice/VoiceQuery.swift \
  tests/VoiceQueryTests.swift
/tmp/voice-query-tests

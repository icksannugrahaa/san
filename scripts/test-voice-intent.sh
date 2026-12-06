#!/usr/bin/env bash
set -e
echo "Running IntentParser tests…"
swiftc -o /tmp/voice-intent-tests \
  tests/VoiceTestStubs.swift \
  tests/PillFixture.swift \
  SanApple/Sources/App/Voice/VoiceIntent.swift \
  SanApple/Sources/App/Voice/EntityResolver.swift \
  SanApple/Sources/App/Voice/IntentParser.swift \
  SanApple/Sources/App/Voice/VoiceQuery.swift \
  tests/IntentParserTests.swift
/tmp/voice-intent-tests

#!/usr/bin/env bash
set -e
echo "Running VoiceActionRunner tests…"
swiftc -o /tmp/voice-runner-tests \
  tests/VoiceTestStubs.swift \
  tests/PillFixture.swift \
  SanApple/Sources/App/Voice/VoiceIntent.swift \
  SanApple/Sources/App/Voice/IntentParser.swift \
  SanApple/Sources/App/Voice/VoiceQuery.swift \
  SanApple/Sources/App/Voice/EntityResolver.swift \
  SanApple/Sources/App/Voice/VoiceActionRunner.swift \
  tests/VoiceActionRunnerTests.swift
/tmp/voice-runner-tests

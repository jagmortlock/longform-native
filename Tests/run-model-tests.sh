#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_TMP="$(mktemp -d)"
BIN="$TEST_TMP/longform-tests"
trap 'rm -rf "$TEST_TMP"' EXIT
swiftc Shared/Models.swift Tests/main.swift -o "$BIN"
"$BIN" Resources/programme.json

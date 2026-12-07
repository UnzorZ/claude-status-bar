#!/bin/bash
# Tests ClawdDirector (the Clawd animation state machine) without the app.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/director
cat tests/director.test.swift > build/director/main.swift
swiftc -O Sources/ClawdDirector.swift Sources/CrabRender.swift build/director/main.swift -o build/director-test -framework Cocoa
./build/director-test "$PWD/assets/clawd"

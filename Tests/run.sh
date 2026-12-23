#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
build=$(mktemp -d "${TMPDIR:-/tmp}/nami-tests.XXXXXXXX")
trap 'if [ -f "$build/tests" ]; then unlink "$build/tests"; fi; rmdir "$build"' EXIT
"${SWIFTC:-swiftc}" -swift-version 5 Sources/Models.swift Sources/Lyrics.swift Tests/main.swift -o "$build/tests"
"$build/tests"

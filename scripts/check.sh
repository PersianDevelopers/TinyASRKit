#!/bin/bash
# Every check, the same on a Mac and on GitHub. Run scripts/fetch-test-data.sh first.
set -euo pipefail
cd "$(dirname "$0")/.."

step() { printf '\n== %s\n' "$1"; }

step "Format"
swift format lint --strict --recursive Package.swift Sources Tests

step "Scripts"
for script in scripts/*.sh; do bash -n "$script"; done

step "One engine version everywhere"
commits=$(grep -hoE '\b[0-9a-f]{40}\b' scripts/build-engine.sh scripts/fetch-test-data.sh \
  Binaries/tinyasr-commit.txt Sources/TinyASRKit/SpeechModel.swift README.md THIRD_PARTY_NOTICES.md | sort -u)
[ "$(wc -l <<< "$commits")" -eq 1 ] || { echo "different tinyasr commits: $commits" >&2; exit 1; }

step "The engine is built from Engine/"
for headers in Binaries/CTinyASR.xcframework/*/Headers; do cmp Engine/guarded.h "$headers/guarded.h"; done

step "Nothing private in the repository"
# Rust's licences name their authors, as they must.
if git grep -nE '/Users/[a-z]|@gmai[l]|RecordMar[k]' -- . ':!Binaries/Rust-standard-library-licences.html'; then
  echo "remove the lines above" >&2
  exit 1
fi

step "Build without warnings"
swift build -Xswiftc -warnings-as-errors

step "Tests"
swift test

for platform in "iOS" "iOS Simulator"; do
  step "Build for $platform"
  xcodebuild build -quiet -scheme TinyASRKit -destination "generic/platform=$platform" \
    -derivedDataPath .build/xcode ARCHS=arm64
done

printf '\nAll checks passed\n'

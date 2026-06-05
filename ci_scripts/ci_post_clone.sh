#!/bin/bash
set -euo pipefail

# Xcode Cloud post-clone script for SightQuick.
# project.yml is the source of truth — install XcodeGen and regenerate the
# .xcodeproj before Xcode Cloud builds.

echo "=== SightQuick: Xcode Cloud Post-Clone ==="

echo "Installing XcodeGen..."
brew install xcodegen

cd "$CI_PRIMARY_REPOSITORY_PATH"

echo "Generating Xcode project..."
xcodegen generate

echo "=== Post-clone complete ==="

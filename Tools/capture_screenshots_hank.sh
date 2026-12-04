#!/usr/bin/env bash
#
# The same captures as capture_screenshots.sh, driven by Hank (see _shared/screenshots/hank-capture.sh):
# scenes, seeds and locales live in sightquick.shots.json.
set -euo pipefail
PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"
# shellcheck disable=SC1091
source "$PROJECT_ROOT/../_shared/screenshots/hank-capture.sh"

BUNDLE_ID="com.blainemiller.SightQuick"
SCHEME="SightQuick"
PROJECT="SightQuick.xcodeproj"
DEVICES=(
    "iPhone 17 Pro Max:iphone-6.9"
)
SCENES_FILE="Tools/sightquick.shots.json"
XCODEGEN=1
hank_capture

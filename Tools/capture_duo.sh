#!/usr/bin/env bash
#
# Captures SightQuick on the iPhone Duo: the COVER panel (1398x2034) and the INNER panel
# (2853x2007 landscape when unfolded) — App Store slot APP_IPHONE_DUO.
#
# Same scenes, seeding, demo data and launch arguments as Tools/capture_screenshots.sh (the
# iPhone leg; demo state is seeded via defaults, no live camera is needed), but each scene is
# shot ONLY on the panel DUO_PLAN (.local-screenshots.conf) assigns it.
#
# PRECONDITION: two booted iPhone Duo simulators, one folded (cover live) and one unfolded
# (inner live). This script never boots, reboots or shuts a Duo sim down (that would drop the
# posture), so locales use launch arguments only (no system-language reboot step).
#
# Output: screenshots/iphone-duo-cover/ and screenshots/iphone-duo-inner/ (+ <locale>/ with
# CAP_LOCALES).
# Usage: ./Tools/capture_duo.sh
#        CAP_LOCALES=big8 ./Tools/capture_duo.sh
#        CAP_SKIP_CLEAN=1 ./Tools/capture_duo.sh   # keep existing output dirs
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"
# shellcheck disable=SC1091
source "$PROJECT_ROOT/../_shared/screenshots/capture-lib.sh"

BUNDLE_ID="com.blainemiller.SightQuick"
export CAP_APP_NAME="SightQuick"
export CAP_STATUSBAR_STRIP=0.032
OUT_DIR="$PROJECT_ROOT/screenshots"
ROUTE_FLAG="SQRoute"

xcodegen generate > /dev/null 2>&1 || true
cap_duo_prepare "SightQuick.xcodeproj" "SightQuick" "$BUNDLE_ID" \
    "$HOME/Library/Developer/Xcode/DerivedData/sightquick-shots-duo"

# shellcheck disable=SC1091
source "$PROJECT_ROOT/.local-screenshots.conf"
plan_posture() { local e; for e in "${DUO_PLAN[@]}"; do [ "${e%%:*}" = "$1" ] && { echo "${e##*:}"; return; }; done; }

# Deterministic demo state (credits + sample sessions), seeded on both sims.
for POSTURE in cover inner; do
    U="$(cap_duo_udid "$POSTURE")"
    cap_seed_bool "$U" "$BUNDLE_ID" SQDemo true
    cap_seed      "$U" "$BUNDLE_ID" SQDemoCredits 12
done

if [ -z "${CAP_SKIP_CLEAN:-}" ]; then
    for POSTURE in cover inner; do rm -rf "$OUT_DIR/iphone-duo-$POSTURE"; done
fi
for POSTURE in cover inner; do mkdir -p "$OUT_DIR/iphone-duo-$POSTURE"; done

# "<file>|<route>" — same routes as the iPhone rig; no state carries between scenes.
SCENES=(
    "01-home|home"
    "02-results|session"
    "03-generate|generate"
    "04-store|store"
    "05-settings|settings"
)

capture_locale() {  # capture_locale <locale or "" for the English base>
    local locale="$1" entry file route nn posture udid dir
    local args=""; [ -n "$locale" ] && args="$(cap_locale_args "$locale")"
    echo "  — ${locale:-en-US}"
    for entry in "${SCENES[@]}"; do
        IFS='|' read -r file route <<<"$entry"
        nn="${file%%-*}"; posture="$(plan_posture "$nn")"
        [ -n "$posture" ] || { echo "  ✗ $file is not in DUO_PLAN" >&2; return 1; }
        udid="$(cap_duo_udid "$posture")"
        dir="$OUT_DIR/iphone-duo-$posture"; [ -n "$locale" ] && dir="$dir/$locale"; mkdir -p "$dir"
        cap_terminate_foreign "$udid" "$BUNDLE_ID"
        CAP_EXTRA_LAUNCH_ARGS="$args" cap_launch "$udid" "$BUNDLE_ID" "$route" "$ROUTE_FLAG"
        sleep 1.2   # matches the iPhone rig's pre-shot settle
        cap_duo_shot "$posture" "$dir/$file.png" 2.5
    done
}

capture_locale ""
for LOCALE in $(cap_locales); do capture_locale "$LOCALE"; done
for POSTURE in cover inner; do xcrun simctl terminate "$(cap_duo_udid "$POSTURE")" "$BUNDLE_ID" >/dev/null 2>&1 || true; done
echo "✓ Duo captures: $OUT_DIR/iphone-duo-{cover,inner}"

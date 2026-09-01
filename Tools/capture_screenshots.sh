#!/usr/bin/env bash
#
# Captures App Store-ready PNGs of SightQuick from the iPhone 17 Pro Max
# simulator (the app is iPhone-only). Demo state (credits + sample sessions) is seeded
# via launch defaults; deep-link routes drive each screen. No real user data is
# shown. Output goes to screenshots/<device>/ at native resolution.
#
# Boilerplate lives in ../_shared/screenshots/capture-lib.sh; this script only
# declares devices and scenes. Framing + ASC upload happen in the shared
# update-screenshots.sh pipeline.
#
# Usage: ./Tools/capture_screenshots.sh

set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$PROJECT_ROOT"

# shellcheck disable=SC1091
source "$PROJECT_ROOT/../_shared/screenshots/capture-lib.sh"

BUNDLE_ID="com.blainemiller.SightQuick"
SCHEME="SightQuick"
PROJECT="SightQuick.xcodeproj"
ROUTE_FLAG="SQRoute"

# SightQuick is iPhone-only by design — no iPad capture.
DEVICES=(
    "iPhone 17 Pro Max:iphone-6.9"
)

OUT_DIR="$PROJECT_ROOT/screenshots"

echo "==> Generating Xcode project"
xcodegen generate > /dev/null

for entry in "${DEVICES[@]}"; do
    DEVICE_NAME="${entry%%:*}"
    OUTPUT_KEY="${entry##*:}"
    DEVICE_OUT="$OUT_DIR/$OUTPUT_KEY"
    rm -rf "$DEVICE_OUT"

    echo ""
    echo "==> $DEVICE_NAME"
    UDID="$(cap_resolve_udid "$DEVICE_NAME")"
    echo "  UDID: $UDID"
    cap_boot "$UDID"
    cap_clean_statusbar "$UDID"

    echo "  Building…"
    cap_build_install "$UDID" "$PROJECT" "$SCHEME" "$BUNDLE_ID" \
        "$PROJECT_ROOT/.build-screenshots-$OUTPUT_KEY"

    seed()      { cap_seed      "$UDID" "$BUNDLE_ID" "$1" "$2"; }
    seed_bool() { cap_seed_bool "$UDID" "$BUNDLE_ID" "$1" "$2"; }
    launch()    { cap_launch    "$UDID" "$BUNDLE_ID" "$1" "$ROUTE_FLAG"; }
    shot()      { sleep 1.2; cap_screenshot "$UDID" "$DEVICE_OUT/$1.png"; }

    # Seed deterministic demo state (persisted in UserDefaults).
    seed_bool SQDemo true
    seed SQDemoCredits 12

    # 1. Home — brand + recent targets with computed adjustments
    launch "home";     shot "01-home"
    # 2. Results — the headline windage/elevation click dials
    launch "session";  shot "02-results"
    # 3. Generate — printable target preview + paper sizes
    launch "generate"; shot "03-generate"
    # 4. Store — fair, consumable credit packs
    launch "store";    shot "04-store"
    # 5. Settings — rifle profiles
    launch "settings"; shot "05-settings"


    # Localized hero captures for the OS 27 creative-asset variants
    # (CAP_LOCALES=big8): the banner scenes per listing locale into
    # <rawKey>/<locale>/ — cap_launch appends CAP_EXTRA_LAUNCH_ARGS.
    if [[ "$OUTPUT_KEY" == iphone* ]] && [ -n "$(cap_locales)" ]; then
        for LOCALE in $(cap_locales); do
            echo "  — locale $LOCALE"
            mkdir -p "$DEVICE_OUT/$LOCALE"
            export CAP_EXTRA_LAUNCH_ARGS="$(cap_locale_args "$LOCALE")"
            launch "home";    sleep 1.2; cap_screenshot "$UDID" "$DEVICE_OUT/$LOCALE/01-home.png"
            launch "session"; sleep 1.2; cap_screenshot "$UDID" "$DEVICE_OUT/$LOCALE/02-results.png"
            unset CAP_EXTRA_LAUNCH_ARGS
        done
    fi

    cap_teardown "$UDID" "$BUNDLE_ID"
done

echo ""
echo "==> Done. Raw screenshots in: $OUT_DIR"
ls -la "$OUT_DIR"/*/* 2>/dev/null || true

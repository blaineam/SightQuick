#!/usr/bin/env bash
#
# SightQuick app-logic coverage gate (ratchet).
#
# Runs the hermetic unit suite (SightQuickTests — no UI tests) with code
# coverage enabled, computes APP-LOGIC line coverage, and FAILS (exit 1) if it
# drops below MIN_COVERAGE. Raise MIN_COVERAGE as coverage grows; never lower it.
#
# APP-LOGIC coverage = covered/executable lines over the SightQuick app target,
# MINUS the explicit exclusions below (never silent):
#   - test bundles (SightQuickTests, SightQuickUITests)
#   - SightQuick/Sources/Features/ and App/: SwiftUI view bodies and the app
#     shell, whose coverage comes incidentally from the test host launching —
#     nondeterministic, unusable under a ratchet
#   - generated sources and SwiftPM checkouts
# The SightKit package has its own `swift test` suite and is not measured here.
#
# Skips cleanly (exit 0) when no iOS simulator runtime is available.
#
# Env:
#   MIN_COVERAGE   gate threshold, integer percent (default: ratchet below)

set -euo pipefail

# On the owner's Mac the simulator gate runs in the silent Tart guest, never on the host:
# gate-in-guest (~/.local/bin) syncs this repo to the guest and re-runs this very script there.
# GATE_LOCAL=1 forces a local run; CI / machines without the helper run locally as before.
if [[ -z "${GATE_IN_GUEST:-}" && -z "${GATE_LOCAL:-}" && -x "$HOME/.local/bin/gate-in-guest" ]]; then
  exec "$HOME/.local/bin/gate-in-guest" "$0" "$@"
fi

# ── The ratchet. Only raise, never lower. ──
# Measured 78.4% app-logic on 2026-12-10 (707/902 lines, 16 files); MIN sits ~2% under to absorb host-app-launch noise.
MIN_COVERAGE="${MIN_COVERAGE:-76}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SCHEME="SightQuick"
TEST_TARGET="SightQuickTests"
# Persistent build folder (not /tmp, which a reboot wipes → cold rebuild).
# One folder per checkout, so a git worktree never shares the build database.
DD="${SIGHTQUICK_COVERAGE_DD:-$HOME/Library/Developer/Xcode/DerivedData/Soren/sightquick-coverage-$(printf '%s' "$ROOT" | shasum | cut -c1-8)}"
XCRESULT="/tmp/sightquick-coverage-$$.xcresult"

echo "=== SightQuick app-logic coverage gate (min ${MIN_COVERAGE}%) ==="

# Pick an iPhone simulator by UDID (names are not unique on this machine); prefer a booted one, never a Duo.
if true; then
    # Select by UDID: simulator names are not unique on this machine (several "iPhone 17 Pro" and "iPhone 18 Pro Max"),
    # and a name match can resolve to a device xcodebuild rejects. Prefer an already-booted iPhone, never a Duo.
    pick_udid() { grep -E '^\s+iPhone' | grep -v 'Duo' | head -1 | grep -oE '\([0-9A-F-]{36}\)' | tr -d '()' || true; }
    SIM_UDID="$(xcrun simctl list devices booted available 2>/dev/null | pick_udid)"
    SIM_UDID="${SIM_UDID:-$(xcrun simctl list devices available 2>/dev/null | pick_udid)}"
    SIM_NAME="${SIM_UDID:+iPhone $SIM_UDID}"
    DEST="platform=iOS Simulator,id=$SIM_UDID"
fi
if [ -z "$SIM_NAME" ]; then
    echo "  no iOS simulator available → skipping coverage gate (exit 0)."
    exit 0
fi
echo "  simulator: $SIM_NAME"

rm -rf "$XCRESULT"
cd "$ROOT"
LOG="/tmp/sightquick-coverage-$$.log"
if ! xcodebuild test \
        -project "SightQuick.xcodeproj" \
        -scheme "$SCHEME" \
        -only-testing:"$TEST_TARGET" \
        -destination "$DEST" \
        -enableCodeCoverage YES \
        -parallel-testing-enabled NO \
        -derivedDataPath "$DD" \
        -resultBundlePath "$XCRESULT" \
        CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO \
        > "$LOG" 2>&1; then
    echo "  UNIT TESTS FAILED — log: $LOG"
    tail -30 "$LOG"
    exit 1
fi
echo "  unit suite passed."

xcrun xccov view --report --json "$XCRESULT" > "/tmp/sightquick-coverage-$$.json"

python3 - "$MIN_COVERAGE" "/tmp/sightquick-coverage-$$.json" << 'PYEOF'
import json, fnmatch, sys
min_cov = float(sys.argv[1])
d = json.load(open(sys.argv[2]))
EXCLUDE = [
    "*/SightQuickTests/*", "*/SightQuickUITests/*",
    "*/SightQuick/Sources/Features/*", "*/SightQuick/Sources/App/*",
    "*/DerivedSources/*", "*GeneratedAssetSymbols*",
    "*/SourcePackages/*",
]
files = {}
for t in d["targets"]:
    if t["name"].endswith("Tests.xctest"):
        continue
    for f in t["files"]:
        p = f["path"]
        if any(fnmatch.fnmatch(p, pat) for pat in EXCLUDE):
            continue
        prev = files.get(p)
        if prev is None or f["coveredLines"] > prev["coveredLines"]:
            files[p] = f
cov = sum(f["coveredLines"] for f in files.values())
ex = sum(f["executableLines"] for f in files.values())
pct = 100.0 * cov / ex if ex else 0.0
print(f"  app-logic coverage: {pct:.2f}% ({cov}/{ex} lines, {len(files)} files)")
print(f"  raw total (no exclusions): {d['lineCoverage']*100:.2f}%")
if pct < min_cov:
    print(f"  FAIL: below MIN_COVERAGE={min_cov:.0f}%")
    worst = sorted(files.values(), key=lambda f: f["lineCoverage"])[:8]
    for f in worst:
        print(f"    {f['lineCoverage']*100:5.1f}%  {f['path'].rsplit('/',1)[-1]}")
    sys.exit(1)
print(f"  OK: >= MIN_COVERAGE={min_cov:.0f}%")
PYEOF

rm -rf "$XCRESULT" "/tmp/sightquick-coverage-$$.json" "$LOG"
echo "=== coverage gate passed ==="

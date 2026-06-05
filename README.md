# SightQuick

**The faster, smarter way to zero your scope.** Print a target, fire a 3-shot
group, snap a photo — SightQuick reads your shots with on-device computer vision
and tells you exactly how many clicks to dial.

No physical targets to buy: SightQuick *generates* a uniquely-coded target you
print on your own paper. Your first target is free; after that each one is a
small consumable in-app purchase, good for one complete zeroing session.

## How it works

1. **Generate & print** a target (US Letter, A4, or Tabloid). Each carries a
   ¼″ grid, an orange aim point, corner registration marks, and a signed QR code
   that encodes its exact geometry.
2. **Shoot 3+ shots** at the orange dot from a steady rest.
3. **Scan it** — photograph the page (angled is fine). SightQuick straightens
   the image off the border, finds the bullet holes, and measures them against
   the aim point.
4. **Dial the clicks.** Fire another group and scan again; SightQuick calibrates
   to your scope's real-world click value for a precise zero.

The scope math (group averaging, outlier rejection, and the two-group
equivalent-clicks calibration) is a direct implementation of `Legacy/algo.pdf`.

## Architecture

XcodeGen is the source of truth (`project.yml`); the `.xcodeproj` is generated
and git-ignored.

- **`SightKit/`** — a pure Swift package (no UIKit/SwiftUI, no third-party deps):
  - `ScopeSolver` / `ScopeMath` — group centroid, outlier discard, click math.
  - `TargetSpec` / `TargetGenerator` — printable PDF + QR rendering (CoreGraphics).
  - `TargetSerial` — HMAC-signed serial codec (CryptoKit).
  - `ShotDetector` — Vision (QR + rectangle rectification) + a pure-Swift
    connected-components blob finder. Fully offline; no Core ML model.
- **`SightQuick/`** — the SwiftUI app (iOS 26, Swift 6, strict concurrency):
  Home → Generate → Scan → Review (confirm/nudge) → Results, plus a StoreKit 2
  credit store and rifle-profile settings.
- **`Legacy/`** — the 2019 UIKit prototype and the original algorithm PDF, kept
  for reference.

## Build

```sh
brew install xcodegen          # one-time
xcodegen generate
open SightQuick.xcodeproj
```

Run the `SightQuick` scheme. The scheme is wired to `Products.storekit` so the
credit packs work in the simulator without App Store Connect.

### Tests

```sh
cd SightKit && swift test      # engine: scope math, serial, generation, detection
```

The scope-math tests reproduce the worked example in `Legacy/algo.pdf` exactly.

## Tooling

- **Xcode Cloud** — `ci_scripts/ci_post_clone.sh` installs XcodeGen and
  regenerates the project on every build.
- **Local archive** — `../_shared/local-ci-archive.sh` (config in `.local-ci.conf`).
- **Screenshots** — `Tools/capture_screenshots.sh` + `../_shared/update-screenshots.sh`
  (config in `.local-screenshots.conf`). iPhone-only (6.9″). Demo state is
  seeded via launch arguments (`-SQDemo 1 -SQRoute <screen>`); no real user data
  is shown.
- **App Store Connect bootstrap** — `Scripts/asc_bootstrap.sh` registers the
  bundle ID, app record, and consumable IAP products via the ASC API.

## Monetization

Consumable credits via StoreKit 2:

| Product ID | Credits |
| --- | --- |
| `com.blainemiller.SightQuick.credits5` | 5 |
| `com.blainemiller.SightQuick.credits20` | 20 |
| `com.blainemiller.SightQuick.credits50` | 50 |

One free credit is granted on first launch. Each credit mints one serialized
target; re-scanning the same target continues its session, while a fresh sheet
requires a new credit.

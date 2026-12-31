# How SightQuick works

This is the workbench, for people who read the code. If you only want to zero a scope, the [readme](../README.md) is the friendlier place to start.

## From paper to clicks

1. **Generate & print** a target (US Letter, A4, … up to ARCH D / A2). It's
   **gridless** — an orange aim point, corner registration marks, and a signed QR
   code — so one printout works at any distance.
2. **Shoot 3+ shots** at the orange dot from a steady rest.
3. **Scan it** — photograph the page (angled or sideways is fine). SightQuick
   flattens the image, line-scans for the printed border so the crop spans an
   exact known size, and **overlays a virtual MOA/MIL grid sized to your
   profile**. Scale comes from a **consensus of redundant printed anchors**
   (border spans, corner markers, QR size, aim-dot diameter — the median wins),
   so shooting through any one of them can't skew the grid. Then it finds the
   bullet holes and measures them against the aim point.
4. **Dial the clicks.** Fire another group and scan again; SightQuick calibrates
   to your scope's real-world click value for a precise zero.

The scope math (group averaging, outlier rejection, and the two-group
equivalent-clicks calibration) follows the original 2019 algorithm notes, which
are not part of this repository.

Every scanned group also reports its **size** — extreme spread and mean radius,
in both linear (in/cm) and angular (MOA/MIL) units.

## Load-development ladders

Reloaders can generate a numbered multi-dot **ladder** sheet (6 or 10 dots),
shoot one group per dot at increasing charge weights, and scan the whole sheet
in a single photo. SightQuick detects every dot, clusters the holes to the
nearest dot (with a tap-to-fix review editor), and ranks the groups
smallest-first to highlight the **accuracy node**. Dots auto-label as a charge
ladder (start + step) and labels are editable per dot. Detection
canonicalizes page orientation from the QR corner, so dots always come out in
printed reading order.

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
- **`Legacy/`** — the 2019 UIKit prototype, kept for reference.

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

The scope-math tests reproduce the worked example in those notes exactly.

## Tooling

Paths that start with `../_shared/` belong to the author's own tools, which aren't in this repository.

- **Xcode Cloud** — `ci_scripts/ci_post_clone.sh` installs XcodeGen and
  regenerates the project on every build.
- **Local archive** — `../_shared/local-ci-archive.sh` (config in `.local-ci.conf`).
- **Screenshots** — `Tools/capture_screenshots.sh` + `../_shared/update-screenshots.sh`
  (config in `.local-screenshots.conf`). iPhone-only (6.9″). Demo state is
  seeded via launch arguments (`-SQDemo 1 -SQRoute <screen>`); no real user data
  is shown.
- **App Store Connect bootstrap** — `Scripts/asc_bootstrap.mjs` registers the
  bundle ID, app record, and consumable IAP products via the ASC API.

## Monetization

Consumable credits via StoreKit 2:

| Product ID | Credits |
| --- | --- |
| `com.blainemiller.SightQuick.credits1` | 1 |
| `com.blainemiller.SightQuick.credits5` | 5 |
| `com.blainemiller.SightQuick.credits20` | 20 |

One free credit is granted on first launch. Each credit mints one serialized
target (a ladder takes two); re-scanning the same target continues its session, while a fresh sheet
requires a new credit.

## Vendor targets (ranges & retailers)

Ranges can print and sell SightQuick targets that any customer activates for
**free**, **offline**, locked to one device.

- **Signing.** Vendor targets are **Ed25519-signed**; the app embeds only the
  public key (`SightKit/Sources/SightKit/VendorKeys.swift`) so it verifies them
  offline but can never forge one. The private key is used only by the
  `sqvendor` tool and is never committed.
- **Minting.** `swift run sqvendor genkey` once (paste the printed public key
  into `VendorKeys`), then `swift run sqvendor pack --vendor <id> --count <n>
  --paper <size> [--system metric] --out pack.pdf`. Or run the **Mint vendor
  targets** GitHub Action (key supplied via the `SIGHTQUICK_VENDOR_KEY` secret).
- **Anti-abuse.** A forged (bad-signature), voided, or duplicate target triggers
  an escalating per-device lockout (warn → 1h → 6h → 24h → ×4 → 30d). Valid-sig
  abuse is attributed to the vendor; repeat offenders are blocked from minting.
- **Online layer (required, store-and-forward).** Remote void + cross-device
  duplicate detection run through the CloudKit public DB — not user-toggleable. A
  scan is always allowed **offline** and queued (`CloudKitTrust` outbox); when the
  device next gets online (`NWPathMonitor` / app foreground) the queue reconciles,
  and a queued target that turns out **voided/duplicate** triggers a *retroactive*
  forgery + lockout. The container (`iCloud.com.blainemiller.SightQuick`) is
  provisioned via the entitlement; CloudKit writes need the user signed into iCloud.
- **CloudKit schema.** Record types are created by themselves in the **Development** environment. Deploy the
  schema to **Production** in the CloudKit dashboard before an App Store release.

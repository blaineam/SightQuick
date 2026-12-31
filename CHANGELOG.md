# Changelog

All notable changes to SightQuick are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/), and the project adheres to
[Semantic Versioning](https://semver.org/).

## [Unreleased]

## [1.1.6] - Unreleased

### Added

- A gem on the home screen that leads to the plans, a gray outline once
  something has been bought.
- The plans screen no longer waits forever when the App Store does not answer.
- A new plans screen: the target packs, Miller Suite and Ultimate (monthly,
  yearly and Ultimate Lifetime) as pictures, at App Store prices, with Restore
  Purchases, offer codes, Terms of Use and the privacy policy always in reach.
  It opens from the credit count on Home, from New Target when you are out of
  credits, and from Settings.
- Members (bought here or in another of the apps) generate targets without
  spending print credits. Credits already bought are kept.
- The plans show themselves, rarely: someone who has solved an adjustment, has
  no credits left and has never bought any sees them once, back on Home. Three
  times in all, weeks apart, never next to a review request.

### Changed

- The optional-support note now ends "the app keeps working either way", in all
  nine languages.

## [1.1.5] - 2026-12-24

### Fixed

- A target purchase that was interrupted before the credit was granted is now
  picked up again the next time the app launches.

## [1.1.4] - 2026-12-10

### Security
- Range-target verification now only trusts a server record of the right type
  (a record planted under another type with a matching name can no longer void
  or pre-claim a target).
- The built-in demo range target never claims a serial, so scanning it can no
  longer be counted as a duplicate.

## [1.1.3] - 2026-12-09

### Security
- Scanned QR targets are now bounds-checked: a forged consumer token (the
  consumer HMAC key ships in the app) can no longer carry a huge or negative
  ladder grid or oversized serial/vendor strings that would hang or crash the
  app. Exported-PDF filenames derived from a scanned serial are sanitised.
- `mint-targets` workflow: inputs no longer interpolated into the shell
  (injection hardening, validated), actions pinned to commit SHAs, read-only
  token permissions. `sqvendor genkey` creates the key file 0600 in a 0700
  directory from the start.
- Refunded/revoked credit packs no longer grant credits a second time: the
  StoreKit transaction listener now claws back a revoked pack (never below zero)
  and applies each transaction id at most once.
- Legacy (v1) QR tokens also bound their margin, grid, aim point and string
  fields, and a token authenticated only by the shipped consumer HMAC key can no
  longer assert vendor origin (range activation additionally requires an
  Ed25519 `SQV` token). Photo analysis caps the working-buffer height.
- CloudKit claim check: a transient fetch error no longer reads as "no claim"
  (which could surface as a false duplicate and a wrongful lockout), and losing
  a claim race to this same device is `ok`, not `duplicate`.
- `sqvendor`: `genkey` refuses to overwrite an existing signing key, key files
  readable by other users are refused, `--vendor` is length-checked.

## [1.1.2] - 2026-10-14

Optimized for iPhone Duo.

### Added
- **Optimized for iPhone Duo.** App Store screenshots for the iPhone Duo in
  all nine listing languages.

### Changed
- **Two-column layouts on wide canvases** (the opened iPhone Duo inner panel),
  decided from the size the view is given via `WideLayout.isWide`
  rather than size class. Target result: clicks, group stats and group history
  on the left; target image, Print/Share and Scan Next Group on the right. New
  Target: paper preview on the left; options form on the right with the cost
  and Generate button pinned beneath. Home: recent targets on the left; hero,
  New Target and Activate on the right. Settings and Credits cap to a centered
  600pt column. Phone and folded-cover layouts are unchanged.

## [1.0.0] - 2026-06-10

First App Store release.

### Security
- **Forgery lockout can no longer be bypassed**: the in-app "Reset anti-abuse
  lock" button is DEBUG-only (a production tap-to-clear made the escalating
  lockout decorative); the one-time unlock migration's flag moved from
  UserDefaults to the Keychain (it re-ran on every reinstall, so
  delete-and-reinstall cleared the lockout); and the demo seam (`-SQDemo`,
  seeded credits/sessions) is compiled out of Release builds (launch arguments
  can be injected into a production app from any Mac with Developer Mode).

### Fixed
- **Printed brand mark matches the app icon**: the target-header logo is now
  drawn from pixel-measured icon geometry (two concentric rings, center disc,
  bottom tail bar) instead of an eyeballed approximation. Bundled samples
  regenerated.
- **Auto-flatten actually works now**: the border rectification filter was never
  given its input image, so every "auto" scan silently returned the raw photo and
  fell back to fragile marker detection. This was the root cause behind most
  grid-misalignment reports.
- **Elevation sign and orientation**: the working pixel buffer was vertically
  flipped relative to its documented layout, which inverted the up/down offset of
  every detected shot (and made the bundled sample render upside-down or
  mirrored depending on whether the QR was readable). The buffer round-trip is
  now an identity, locked in by tests.
- **Sideways photos**: a landscape flatten (page rotated in the frame) is now
  canonicalized with a true 90° rotation — direction chosen by the QR's corner —
  and the QR orientation step only ever applies 180° turns, since a flattened
  photo of a page can never be legitimately mirrored. Validated against real
  oblique iPhone DNGs at multiple rotations.
- **Grid scale no longer depends on the crop**: the rectangle detector often
  locks onto the paper sheet (not the printed border), which used to leave
  margin inside the crop and skew the virtual grid ~13%. After flattening, the
  scanner now finds the printed border by direct line-scan (blur-tolerant
  pooling; contiguity + thinness tests reject text rows, dark backgrounds, and
  the footer/QR row) and crops to just inside the ink — the same known physical
  size on every scan. Verified on four real countertop photos: grid within
  0.7% of truth on all of them.
- **Range-target activation from a live camera**: "Not a Range Target" no longer
  appears just because a single still couldn't resolve the small QR. Activation
  now uses a live scanner that locks onto the code across video frames (and
  ignores non-SightQuick QR codes).

### Added
- **Consensus scale from redundant anchors**: pixels-per-inch is now the median
  of every printed feature with known geometry — border width *and* height, the
  four corner-marker spans, the QR's printed size, and the aim dot's diameter —
  so a bullet through any single anchor (including the aim dot itself, which is
  exactly where people shoot) cannot skew the MOA/MIL grid. Covered by a
  shot-out-dot regression test.
- **Live QR activation scanner**: a full-screen live scanner (VisionKit data
  scanner) for activating range targets — far more reliable than photographing
  the sheet, especially for codes shown on a screen or at a distance.
- **SightQuick mark on printed targets**: the app icon's orange Q-bullseye now
  prints to the left of the wordmark on every generated target (drawn
  vectorially, scales with paper size). Bundled samples regenerated to match.

### Fixed
- **"Try a Sample" works again**: the sample PNGs weren't actually being bundled
  (they were under a `resources:` key XcodeGen ignores) so the button did nothing.
  They're now bundled, and the zeroing sample was regenerated with the new markers.

### Added
- **Manual perspective correction**: scanning a target now takes one photo and
  shows a corner-alignment stage — drag the four handles onto the target's border
  (auto-seeded from edge detection) to flatten it precisely before detection.
  Replaces the multi-page document scanner with a single-frame capture.

### Changed
- **Much smaller QR code**: the signed payload is now a compact binary format
  (raw UUID bytes + bit-packed flags; packID/timestamp dropped from the code)
  instead of base64-of-JSON — roughly half the bytes — with error-correction at
  level L. The printed QR shrank from 1.8″ to 1.2″ and still scans easily. Older
  targets keep working (the decoder still reads the v1 format).
- **Cleaner bottom-left layout**: the serial sits above the QR and the footer to
  its right, so neither collides with the QR or the corner fiducial.

### Added
- **AR-style marker perspective correction**: the four corner squares are now
  isolated fiducial markers spanning the page; the scanner detects all four and
  warps the photo flat from them (a wide-baseline homography), far more accurate
  than border detection at steep angles. The QR is the orientation cue (which
  corner is "down"). Falls back to border detection if all four markers aren't
  found.

### Fixed
- **Grid now centers on the aim dot**: the aim point was found as the centroid
  of *all* orange — which the orange subtitle text pulled upward, offsetting the
  grid origin and skewing the elevation clicks. The aim is now the largest orange
  blob (the dot itself), and the virtual grid draws bold center axes through it so
  the measurement origin sits exactly on the target center.
- **Scan orientation**: the perspective-corrected image was vertically mirrored
  (upside down), which threw off the virtual-grid overlay and inverted elevation.
  Detection now canonicalizes orientation from the QR corner so the flattened
  image is always upright — for both zeroing and ladder scans.
- **QR no longer counted as bullet holes**: QR detection/exclusion runs on a
  clean re-render (Vision was unreliable on raw Core Image output), and the
  bottom-left exclusion now lands correctly on the upright image.
- **Printed targets are truly gridless**: a saved zeroing session was
  reconstructing its target with a ¼″ grid; the printed/shared PDF is now
  gridless (the grid is virtual-only, sized to your profile at scan time).
- **Range targets are single-use**: an activated vendor/range target can no
  longer be reprinted or have its PDF shared from the app.
- **Sighting profiles no longer vanish on reinstall**: profiles persist in the
  Keychain (like credits) and decode tolerantly, so neither an app reinstall nor
  a model change wipes them.
- **Vendor/range targets now scan reliably**: the signed QR payload is encoded
  compactly (defaults omitted, floats rounded) and printed a touch larger, so a
  phone photo of the code reads on the first try.

### Added
- **Group size at a glance**: every scanned group reports extreme spread and
  mean radius in both linear (in/cm) and angular (MOA/MIL) units.
- **Load-development ladders**: generate a numbered multi-dot sheet (6 or 10
  dots), shoot one group per dot, and scan the whole sheet in one photo.
  SightQuick finds every dot, clusters shots to the nearest dot, and ranks the
  groups smallest-first — highlighting the accuracy node. Dots auto-label as a
  charge ladder (start + step) with a **manual override** — edit every label
  (charge, ammo name, lot, …) both when generating and afterward. Multi-dot
  detection canonicalizes page orientation from the QR corner, so the dots come
  out in printed reading order regardless of how the sheet was photographed.
  A ladder packs many groups onto one sheet, so it costs **2 credits**.
- **Gridless targets + virtual grid**: printed targets carry no grid (so one
  sheet works at any distance); at scan time SightQuick overlays a MOA/MIL/length
  grid sized to your profile on the rectified (flattened) photo. `TargetSpec`
  decoding is forward-compatible so already-printed targets survive app updates.
- **Disciplines**: rifle, pistol/red-dot, and archery. Unified angle math
  (`radiansPerClick · distanceInches`) supporting MOA + MIL and yards + meters,
  down to close range; archery reports sight movement ("chase the arrow").
- **Metric units** (cm/mm + 1 cm grid), defaulting to the device locale.
- **Larger paper**: ANSI C, ARCH D, A3, A2 for print shops.
- **Keychain-backed credits** — reinstalling no longer resets the balance or
  re-grants the free target. Repriced packs: 1/$1.99, 5/$8.99, 20/$29.99.
- **Vendor targets**: Ed25519-signed, sold-by-ranges targets that activate for
  free, work fully offline, and lock to one device. Minted by the `sqvendor`
  CLI / the `mint-targets` GitHub Action (private key via secret).
- **Anti-abuse**: forgery detection (counterfeit / voided / duplicate) with an
  escalating per-device lockout and vendor abuse attribution. The CloudKit trust
  layer (remote void + cross-device duplicate detection) is **required and
  store-and-forward**: offline scans are queued and reconciled when the device
  next gets online, with retroactive forgery penalties. iCloud container
  entitlement provisioned.

## [1.0.0] — 2026-06-05

Initial modern rebuild — a SwiftUI + SightKit reimagining of the 2019 prototype.

### Added
- **SightKit engine** (pure Swift package, no third-party deps):
  - `ScopeSolver` / `ScopeMath` — group centroid with outlier rejection and the
    two-group equivalent-clicks calibration from `Legacy/algo.pdf`.
  - `TargetGenerator` / `TargetSpec` — print-ready PDF targets (US Letter, A4,
    Tabloid) with a ¼″ grid, orange aim point, corner fiducials, and a signed QR.
  - `TargetSerial` — HMAC-SHA256 signed serial codec (CryptoKit).
  - `ShotDetector` — fully on-device Vision (QR + border rectification) plus a
    pure-Swift connected-components bullet-hole finder.
- **SwiftUI app**: Home, Generate, Scan (VisionKit document camera + photo
  picker + sample), Review (auto-detect then tap/drag to confirm), Results with
  windage/elevation click dials, StoreKit 2 credit store, and rifle profiles.
- **Monetization**: consumable print-credit packs (5 / 20 / 50); first target free.
- **Tooling**: XcodeGen project, Xcode Cloud `ci_post_clone.sh`, local-CI and
  screenshot configs, and an App Store Connect bootstrap script.

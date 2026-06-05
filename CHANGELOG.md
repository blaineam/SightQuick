# Changelog

All notable changes to SightQuick are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/), and the project adheres to
[Semantic Versioning](https://semver.org/).

## [Unreleased]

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

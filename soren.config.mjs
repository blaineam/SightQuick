// soren.config.mjs — QA suites for SightQuick.
//
// Run locally:   node ../_shared/soren/soren.mjs run SightQuick
//                node ../_shared/soren/soren.mjs run SightQuick core
//                node ../_shared/soren/soren.mjs doctor SightQuick
//
// Soren (🦉, the QA counterpart to Rocket) lives in _shared/soren and is pluggable
// per project via this file. See _shared/soren/docs/config.md for every field.
//
// SHAPE OF THIS REPO (verified, not assumed):
//   • SightQuick.xcodeproj has exactly ONE native target — SightQuick (iOS app).
//     There is NO XCTest target in the app project. Schemes: SightQuick plus the
//     package-derived SightKit and sqvendor.
//   • SightKit/ is the local SPM package holding everything testable: scope math
//     (ScopeSolver), Vision shot detection (ShotDetector), target generation +
//     QR round-trip (TargetGenerator/TargetSpec), serial signing (TargetSerial,
//     Ed25519 vendor + HMAC consumer tokens), ladder workups, and the escalating
//     forgery-lockout policy (Abuse). SightKitTests — 38 tests, all green as of
//     wiring (detection tests run real Vision requests and take ~20 s).
export default {
  name: 'SightQuick',
  suites: {
    // ── The engine. This is the only suite that asserts anything, and it covers
    //    the parts where being wrong actually costs the user: the MOA/MIL/click
    //    conversions, shot-hole detection and clustering, target QR round-trips,
    //    and vendor-token verification.
    //
    //    Raw `cmd` because Soren has no SPM runner type (`cargo` and
    //    `xcodebuild-test` are the only build-system runners).
    core: {
      type: 'cmd',
      cmd: 'swift',
      args: ['test'],
      cwd: 'SightKit',
      description: 'SightKit package tests (scope math, Vision detection, target gen, vendor signing, lockout)',
      tags: ['regression'],
    },

    // ── The offline vendor-signing tool. `sqvendor` is an executableTarget that
    //    nothing in the test graph depends on, so `swift test` never compiles it
    //    — it can rot silently. It holds the Ed25519 PRIVATE half of the vendor
    //    key pair, so a broken vendor tool is a shipping problem, not a nicety.
    //    Cheap: a build-only gate on the product.
    vendor: {
      type: 'cmd',
      cmd: 'swift',
      args: ['build', '--product', 'sqvendor'],
      cwd: 'SightKit',
      description: 'sqvendor offline signing tool builds (not covered by `core`)',
    },

    // ── iOS app. There is no XCTest target in SightQuick.xcodeproj, so a `test`
    //    action would fail as "scheme not configured for the test action". The
    //    honest gate is that the app compiles for the simulator with Swift 6
    //    strict concurrency on — which is where the @MainActor stores
    //    (CreditLedger, SessionStore, CloudKitTrust, ForgeryGuard) actually break.
    ios: {
      type: 'xcodebuild-test',
      action: 'build',
      project: 'SightQuick.xcodeproj',
      scheme: 'SightQuick',
      destination: 'platform=iOS Simulator,name=iPhone 17 Pro Max',
      description: 'iOS build (SightQuick scheme) — no XCTest target exists',
    },
  },

  // No dedicated migration harness; `core` carries the regressions that matter
  // (detection sample fixtures, serial/token decoding of already-printed targets).
  migration: ['core'],

  release: { requireGreen: ['core', 'vendor', 'ios'] },
};

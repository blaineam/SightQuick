// Knox 🦊 audit config for SightQuick — rifle-scope zeroing. The user prints a
// serialized paper target, shoots it, photographs it, and the app uses Vision to
// find the holes and compute a turret adjustment.
//
// Resolved by `knox audit SightQuick`. This file lives WITH the repo so the
// audit surface travels with the code.
//
// Two distinct risk stories live in this app and BOTH matter:
//   1. PRIVACY + CORRECTNESS. It ingests camera images of the user's shooting,
//      keeps a local shooting record, and tells the user which way to turn their
//      turrets. Wrong persisted data or a bad export is a real user harm.
//   2. AN ACTUAL ANTI-COUNTERFEITING / ENTITLEMENT SYSTEM. Targets are Ed25519-
//      signed by an offline vendor tool; the app embeds only the public half.
//      Print credits are a StoreKit consumable held in the Keychain, and a
//      CloudKit public-database trust layer does remote-void and first-claim-wins
//      duplicate detection, backed by an escalating per-device forgery lockout.
//      That is a paid-entitlement + signature-verification surface with a real
//      incentive to attack, and it is the sharper half of the audit.

export default {
  project: 'SightQuick',
  root: '.',

  scope: [
    'SightKit/Sources/SightKit/VendorKeys.swift',     // the embedded Ed25519 PUBLIC key (private half must never be here)
    'SightKit/Sources/SightKit/TargetSerial.swift',   // serial minting + Ed25519 / HMAC token verification
    'SightKit/Sources/SightKit/Abuse.swift',          // forgery reasons + escalating lockout policy
    'SightKit/Sources/SightKit/TargetGenerator.swift',// what gets encoded into the printed QR
    'SightKit/Sources/SightKit/TargetSpec.swift',
    'SightKit/Sources/SightKit/ShotDetector.swift',   // Vision pipeline over untrusted camera images
    'SightKit/Sources/SightKit/ScopeSolver.swift',    // the adjustment math the user acts on
    'SightKit/Sources/SightKit/Ladder.swift',
    'SightKit/Sources/sqvendor',                      // the OFFLINE signing tool that holds the private key
    'SightQuick/Sources/Services',                    // CloudKitTrust, CreditLedger, CreditStore, ForgeryGuard, *Store
    'SightQuick/Sources/Support',                     // Keychain wrapper + TargetExport
    'SightQuick/Sources/Features/Scan',               // camera + QR ingestion, activation
    'SightQuick/Sources/Features/Store',              // purchase UI
    'SightQuick/Resources/Info.plist',
    'SightQuick/Resources/SightQuick.entitlements',
  ],

  focusAreas: [
    'crypto',             // Ed25519 verification, HMAC consumer tokens, serial construction
    'authz',              // credit spend, activation, first-claim-wins, lockout bypass
    'key-management',     // the public key in the app vs the private key in sqvendor; Keychain items
    'input-validation',   // QR payloads and camera images are fully attacker-controlled
    'privacy',            // camera frames, shooting records, location/EXIF, CloudKit abuse logs
    'business-logic',     // credit ledger accounting, offline store-and-forward reconciliation
    'platform',           // Keychain accessibility/sync attributes, CloudKit public DB, StoreKit
  ],

  threatModel: `
    Deployment reality: SightQuick is a single-user iPhone app with no login. Its
    only server-ish component is a CloudKit PUBLIC database used for remote-void
    and duplicate-serial detection. Money enters through StoreKit consumables
    ("print credits"), and value is gated by an offline signature check.

    Attacker capabilities:
      - THE USER THEMSELVES, motivated: they want free print credits, want to
        reuse a serial, or want to defeat the forgery lockout. They can jailbreak,
        delete/reinstall the app, edit or wipe UserDefaults and Keychain items,
        replay StoreKit transactions, run the app offline indefinitely, and
        MITM/deny CloudKit. Every credit and activation check must survive a
        hostile local device — a purely client-side "did you pay" check is a
        finding, and so is a lockout that a reinstall or clock change clears.
      - A COUNTERFEITER printing targets: they see the full printed artifact and
        the public verification path, and try to forge a serial or a vendor
        signature, or replay a genuine serial across devices. They may also craft
        QR payloads that are malformed rather than merely invalid, aiming at the
        decoder rather than the signature check.
      - Anyone who can write to the CloudKit PUBLIC database. It is public: assume
        arbitrary records, forged void/claim entries, and abuse-log poisoning.
        A record fetched from it must not be trusted to lock a legitimate user out
        or to unlock a counterfeit target.
      - A crafted IMAGE fed to the Vision pipeline (photo library, Files, a
        share).
      - Someone with brief access to the unlocked phone (the local shooting
        record, export/share paths).

    Trust boundaries:
      - The signature boundary: printed target → QR → TargetSerial verification.
        Everything before verification is untrusted input.
      - The private/public key split: the Ed25519 private key lives ONLY in the
        offline sqvendor tool. Any path by which it, or a signing oracle, reaches
        the shipped app is a critical finding.
      - The device/CloudKit boundary, including the offline store-and-forward
        queue that admits a scan first and reconciles later.
      - StoreKit: the transaction verification path into CreditLedger.

    Crown jewels:
      - Integrity of vendor-target verification: a forged or replayed target must
        not verify, and a genuine one must not be rejected (false lockouts are a
        user-harm bug of the same severity).
      - Integrity of the credit ledger: credits must not be mintable by editing
        local state, replaying a consumable, or reinstalling; the one free target
        must not be re-grantable.
      - Non-bypassability of the forgery lockout across reinstall, clock
        manipulation, and offline use.
      - PRIVACY OF THE SHOOTING RECORD. Photographs of a person's targets, their
        rifle/load profiles, and any location or EXIF attached to them are
        sensitive. Nothing beyond the minimum abuse signal should leave the
        device, and the CloudKit abuse log must not become a de-facto identified
        record of who shoots what and where.
      - Correctness of the persisted session data and of the exported artifact —
        the user physically adjusts a rifle based on this output.
  `,

  acceptedRisks: [
    { id: 'accepted.public-key-embedded', note: 'VendorKeys.publicKeyBase64 is the PUBLIC half of the vendor Ed25519 key pair; embedding it is the design (offline verification, no forging). Do NOT flag it as a hardcoded secret. DO flag anything that would place the PRIVATE key, a signing oracle, or a way to disable verification in the shipped app.' },
    { id: 'accepted.cloudkit-public-db', note: 'The trust layer deliberately uses the CloudKit PUBLIC database so unauthenticated devices can check voids and claim serials. "Public database is world-readable/writable" is the premise, not a finding. DO flag: trusting a public record without validation, letting a forged record lock out a legitimate user, PII written into public records, or a claim scheme an attacker can grief.' },
    { id: 'accepted.offline-first-scanning', note: 'A scan at a dead-zone range is admitted immediately and queued, with retroactive lockout on reconciliation. This deliberate availability-over-strictness trade is documented in CloudKitTrust. Flag only concrete gaps in the reconciliation (a queue entry that can be dropped, replayed, or never re-checked), not the trade itself.' },
    { id: 'accepted.camera-permission', note: 'Camera access is the core function (photographing a target). The permission itself is not a finding; retaining, copying, or transmitting frames beyond what the scan needs is.' },
    { id: 'accepted.no-account-no-backend-auth', note: 'There is no login, no session, and no bearer token. Findings premised on account auth, password handling, or server-side session management do not apply. Client-side-only trust decisions ARE in scope — see the threat model.' },
  ],

  contextDocs: [
    'README.md',
    'docs/privacy.html',
  ],
};

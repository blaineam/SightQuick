import Foundation
import CryptoKit
import SightKit

/// The decision logic behind activating a vendor/range target from its QR
/// token: verify the signature offline, then claim / queue / penalize. Pulled
/// out of `ActivateView` so it can be unit-tested; the view only maps the
/// outcome to UI.
@MainActor
struct VendorActivation {
    enum Outcome: Equatable {
        /// Open (or create) the session for this target.
        case open(TargetSpec)
        /// The bundled demo target failed to verify on this build.
        case sampleUnavailable
        /// A forgery was recorded; `count` is the device's forgery total.
        case forgery(ForgeryReason, count: Int)
    }

    let forgeryGuard: ForgeryGuard
    let vendorLedger: VendorLedger
    let cloudTrust: CloudKitTrust
    /// Overrides the embedded vendor public key (tests sign with their own key).
    var vendorPublicKey: Curve25519.Signing.PublicKey? = nil

    /// `isSample` is the bundled demo target — it must never claim, hit CloudKit,
    /// or record a forgery; it just shows the activation flow working.
    func activate(token: String, isSample: Bool = false) async -> Outcome {
        // Verify the signature offline.
        let spec: TargetSpec
        do {
            // Only an Ed25519-signed (SQV*) token can activate a range target. A
            // consumer token's HMAC key ships in the app, so it must never get
            // here no matter what origin its payload claims.
            guard token.hasPrefix("SQV1.") || token.hasPrefix("SQV2.") else { throw SerialError.badSignature }
            spec = try TargetSerial.decode(token, vendorPublicKey: vendorPublicKey)
            guard spec.origin == .vendor else { throw SerialError.badSignature }
        } catch {
            // A SightQuick vendor token that fails verification. The bundled demo
            // should never be a forgery — only real scans are penalized.
            if isSample { return .sampleUnavailable }
            return .forgery(.counterfeit, count: forgeryGuard.recordForgery())
        }

        // The demo sample: show it works, but don't claim or hit CloudKit. The demo
        // token is public (it ships inside every copy of the app), so a scan of it
        // from a printout or another screen takes the same path: otherwise the
        // first scanner would own its serial and every later one would be recorded
        // as a duplicate (a forgery lockout for scanning the demo).
        if isSample || spec.vendorID == VendorKeys.demoVendorID { return .open(spec) }

        // Already activated on this device → just open its session.
        if vendorLedger.isClaimed(spec.serial) { return .open(spec) }

        // Online void/duplicate check.
        switch await cloudTrust.verifyAndClaim(serial: spec.serial, vendorID: spec.vendorID) {
        case .voided:
            let n = forgeryGuard.recordForgery()
            await cloudTrust.recordAbuse(serial: spec.serial, vendorID: spec.vendorID, reason: ForgeryReason.voided.rawValue)
            return .forgery(.voided, count: n)
        case .duplicate:
            let n = forgeryGuard.recordForgery()
            await cloudTrust.recordAbuse(serial: spec.serial, vendorID: spec.vendorID, reason: ForgeryReason.duplicate.rawValue)
            return .forgery(.duplicate, count: n)
        case .ok:
            vendorLedger.claim(spec.serial)
            return .open(spec)
        case .unknown:
            // Offline (or CloudKit not yet deployed): activate now, verify later.
            vendorLedger.claim(spec.serial)
            cloudTrust.enqueue(serial: spec.serial, vendorID: spec.vendorID)
            return .open(spec)
        }
    }

    /// Returns the existing session for this target's serial, or creates and
    /// stores a new range-target session for it.
    static func openOrCreateSession(for spec: TargetSpec, in sessions: SessionStore, profile: Profile) -> ZeroingSession {
        if let existing = sessions.sessions.first(where: { $0.serial == spec.serial }) {
            return existing
        }
        let vendorName = spec.vendorID.map { "Range target · \($0)" } ?? "Range target"
        let session = ZeroingSession(
            serial: spec.serial, paperSize: spec.paperSize, system: spec.system,
            createdAt: Date(), profile: profile, title: vendorName,
            origin: .vendor, vendorID: spec.vendorID)
        sessions.upsert(session)
        return session
    }
}

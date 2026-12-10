import Foundation
import Testing
import CryptoKit
import SightKit
@testable import SightQuick

extension AppTests {
    @Suite("Vendor target activation")
    @MainActor
    struct VendorActivationTests {
        let sb = Sandbox()
        let key = Curve25519.Signing.PrivateKey()
        let fake = FakeVerifier()

        struct Env {
            let guardRef: ForgeryGuard
            let ledger: VendorLedger
            let trust: CloudKitTrust
            let activation: VendorActivation
        }

        private func env() -> Env {
            let g = ForgeryGuard()
            let l = VendorLedger()
            let t = CloudKitTrust(defaults: sb.defaults, verifier: fake, startMonitor: false)
            var a = VendorActivation(forgeryGuard: g, vendorLedger: l, cloudTrust: t)
            a.vendorPublicKey = key.publicKey
            return Env(guardRef: g, ledger: l, trust: t, activation: a)
        }

        private func token(_ serial: String = UUID().uuidString, vendor: String = "RidgeRange") throws -> (String, TargetSpec) {
            let spec = TargetSpec(serial: serial, paperSize: .letter, origin: .vendor, vendorID: vendor)
            return (try TargetSerial.vendorEncode(spec, privateKey: key), spec)
        }

        @Test("Counterfeit token records a forgery and claims nothing")
        func counterfeit() async throws {
            let e = env()
            let forged = try TargetSerial.vendorEncode(
                TargetSpec(serial: "F1", paperSize: .letter, origin: .vendor, vendorID: "X"),
                privateKey: Curve25519.Signing.PrivateKey())
            let out = await e.activation.activate(token: forged)
            #expect(out == .forgery(.counterfeit, count: 1))
            #expect(e.guardRef.forgeryCount == 1)
            #expect(!e.ledger.isClaimed("F1"))
            #expect(fake.verifyCalls.isEmpty) // never reaches the server
        }

        @Test("A consumer (HMAC) token, even one claiming vendor origin, is a counterfeit")
        func consumerTokenIsNotVendor() async throws {
            let e = env()
            let spec = TargetSpec(serial: "C1", paperSize: .letter, origin: .vendor, vendorID: "X")
            let consumer = try TargetSerial.encode(spec)
            #expect(consumer.hasPrefix("SQC2."))
            let out = await e.activation.activate(token: consumer)
            #expect(out == .forgery(.counterfeit, count: 1))
            #expect(!e.ledger.isClaimed("C1"))
            #expect(fake.verifyCalls.isEmpty)
        }

        @Test("A second counterfeit locks the device")
        func repeatCounterfeitLocks() async throws {
            let e = env()
            _ = await e.activation.activate(token: "SQV2.AAAA.BBBB")
            let out = await e.activation.activate(token: "SQV2.AAAA.BBBB")
            #expect(out == .forgery(.counterfeit, count: 2))
            #expect(e.guardRef.isLocked)
        }

        @Test("Sample: a bad sample shows 'unavailable' without a forgery")
        func badSample() async {
            let e = env()
            let out = await e.activation.activate(token: "SQV2.AAAA.BBBB", isSample: true)
            #expect(out == .sampleUnavailable)
            #expect(e.guardRef.forgeryCount == 0)
        }

        @Test("Sample: opens without claiming or calling CloudKit")
        func goodSample() async throws {
            let e = env()
            let (tok, spec) = try token()
            let out = await e.activation.activate(token: tok, isSample: true)
            #expect(out.openedSerial == spec.serial)
            #expect(!e.ledger.isClaimed(spec.serial))
            #expect(fake.verifyCalls.isEmpty)
            #expect(e.trust.pending.isEmpty)
        }

        @Test("The public demo vendor never claims, reaches CloudKit, or counts as a duplicate, even scanned for real")
        func demoVendorScannedForReal() async throws {
            let e = env()
            let (tok, spec) = try token(vendor: VendorKeys.demoVendorID)
            fake.defaultVerdict = .duplicate   // a later scanner would be told "duplicate"
            let out = await e.activation.activate(token: tok)   // isSample defaults to false
            #expect(out.openedSerial == spec.serial)
            #expect(!e.ledger.isClaimed(spec.serial))
            #expect(fake.verifyCalls.isEmpty)
            #expect(e.guardRef.forgeryCount == 0)
            #expect(e.trust.pending.isEmpty)
        }

        @Test("Server OK: claims the serial and opens it")
        func ok() async throws {
            let e = env()
            let (tok, spec) = try token()
            #expect(await e.activation.activate(token: tok).openedSerial == spec.serial)
            #expect(e.ledger.isClaimed(spec.serial))
            #expect(e.trust.pending.isEmpty)
            #expect(fake.verifyCalls == [spec.serial])
        }

        @Test("Offline (unknown): claims now and queues for later verification")
        func offline() async throws {
            let e = env()
            fake.defaultVerdict = .unknown
            let (tok, spec) = try token()
            #expect(await e.activation.activate(token: tok).openedSerial == spec.serial)
            #expect(e.ledger.isClaimed(spec.serial))
            #expect(e.trust.pending.map(\.serial) == [spec.serial])
            #expect(e.trust.pending.first?.vendorID == "RidgeRange")
        }

        @Test("Voided: forgery + abuse log, no claim")
        func voided() async throws {
            let e = env()
            fake.defaultVerdict = .voided
            let (tok, spec) = try token()
            #expect(await e.activation.activate(token: tok) == .forgery(.voided, count: 1))
            #expect(!e.ledger.isClaimed(spec.serial))
            #expect(fake.abuse.map(\.reason) == ["voided"])
            #expect(fake.abuse.first?.vendorID == "RidgeRange")
        }

        @Test("Duplicate at scan time: forgery + abuse log, no claim")
        func duplicate() async throws {
            let e = env()
            fake.defaultVerdict = .duplicate
            let (tok, spec) = try token()
            #expect(await e.activation.activate(token: tok) == .forgery(.duplicate, count: 1))
            #expect(!e.ledger.isClaimed(spec.serial))
            #expect(fake.abuse.map(\.reason) == ["duplicate"])
        }

        @Test("Already claimed on this device: reopens without asking the server again")
        func alreadyClaimed() async throws {
            let e = env()
            let (tok, spec) = try token()
            _ = await e.activation.activate(token: tok)
            fake.defaultVerdict = .duplicate // would be a forgery if re-checked
            #expect(await e.activation.activate(token: tok).openedSerial == spec.serial)
            #expect(fake.verifyCalls == [spec.serial])
            #expect(e.guardRef.forgeryCount == 0)
        }

        @Test("Session: created once as a range target, then reopened (no duplicate session)")
        func openOrCreate() throws {
            let store = SessionStore(url: sb.dir.appendingPathComponent("s.json"))
            let profile = Profile(name: "Range Rifle")
            let (_, spec) = try token(vendor: "Ridge")
            let first = VendorActivation.openOrCreateSession(for: spec, in: store, profile: profile)
            #expect(first.isRangeTarget)
            #expect(first.vendorID == "Ridge")
            #expect(first.title == "Range target · Ridge")
            #expect(first.profile.name == "Range Rifle")
            let again = VendorActivation.openOrCreateSession(for: spec, in: store, profile: profile)
            #expect(again.id == first.id)
            #expect(store.sessions.count == 1)
        }
    }
}

extension VendorActivation.Outcome {
    /// The serial of the spec to open, or nil for any other outcome.
    var openedSerial: String? {
        if case .open(let spec) = self { return spec.serial }
        return nil
    }
}

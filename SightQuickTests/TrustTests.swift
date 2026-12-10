import Foundation
import Testing
import SightKit
@testable import SightQuick

import CloudKit

extension AppTests {
    @Suite("CloudKit trust: record-type validation")
    @MainActor
    struct CloudKitRecordTypeTests {
        @Test("Only a record of the verdict's own type counts; a planted name under another type does not")
        func typeMustMatch() {
            let void = CKRecord(recordType: CloudKitTrust.voidType, recordID: .init(recordName: CloudKitTrust.voidName("S")))
            let plantedVoid = CKRecord(recordType: CloudKitTrust.claimType, recordID: .init(recordName: CloudKitTrust.voidName("S")))
            let claim = CKRecord(recordType: CloudKitTrust.claimType, recordID: .init(recordName: CloudKitTrust.claimName("S")))
            let plantedClaim = CKRecord(recordType: CloudKitTrust.abuseType, recordID: .init(recordName: CloudKitTrust.claimName("S")))
            #expect(CloudKitTrust.isGenuine(void, type: CloudKitTrust.voidType))
            #expect(!CloudKitTrust.isGenuine(plantedVoid, type: CloudKitTrust.voidType))
            #expect(CloudKitTrust.isGenuine(claim, type: CloudKitTrust.claimType))
            #expect(!CloudKitTrust.isGenuine(plantedClaim, type: CloudKitTrust.claimType))
        }
    }

    @Suite("CloudKit trust: store-and-forward")
    @MainActor
    struct CloudKitTrustTests {
        let sb = Sandbox()

        private func make(_ fake: FakeVerifier) -> CloudKitTrust {
            CloudKitTrust(defaults: sb.defaults, verifier: fake, startMonitor: false)
        }

        @Test("The outbox survives a relaunch and enqueue dedupes by serial")
        func outboxPersists() {
            let fake = FakeVerifier()
            let trust = make(fake)
            trust.enqueue(serial: "A", vendorID: "V1")
            trust.enqueue(serial: "A", vendorID: "V1")
            trust.enqueue(serial: "B", vendorID: nil)
            #expect(trust.pending.map(\.serial) == ["A", "B"])
            let relaunched = make(fake)
            #expect(relaunched.pending.map(\.serial) == ["A", "B"])
            #expect(relaunched.pending[0].vendorID == "V1")
            #expect(relaunched.pending[1].vendorID == nil)
        }

        @Test("reconcile: ok is dropped, unknown stays queued, nothing is penalized")
        func reconcileOkUnknown() async {
            let fake = FakeVerifier()
            fake.verdicts = ["ok": .ok, "offline": .unknown]
            let trust = make(fake)
            var forgeries: [ForgeryReason] = []
            trust.onRetroactiveForgery = { forgeries.append($0) }
            trust.enqueue(serial: "ok", vendorID: "V")
            trust.enqueue(serial: "offline", vendorID: "V")
            await trust.reconcile()
            #expect(trust.pending.map(\.serial) == ["offline"])
            #expect(forgeries.isEmpty)
            #expect(trust.pendingWarning == nil)
            #expect(fake.verifyCalls == ["ok", "offline"])
            // Persisted: a relaunch sees only the still-queued claim.
            #expect(make(fake).pending.map(\.serial) == ["offline"])
        }

        @Test("reconcile: a voided serial triggers a retroactive forgery, warning, and abuse log")
        func reconcileVoided() async {
            let fake = FakeVerifier()
            fake.verdicts = ["bad": .voided]
            let trust = make(fake)
            var forgeries: [ForgeryReason] = []
            trust.onRetroactiveForgery = { forgeries.append($0) }
            trust.enqueue(serial: "bad", vendorID: "RangeX")
            await trust.reconcile()
            #expect(forgeries == [.voided])
            #expect(trust.pendingWarning == ForgeryReason.voided.message)
            #expect(trust.pending.isEmpty)
            #expect(fake.abuse.count == 1)
            #expect(fake.abuse.first?.serial == "bad")
            #expect(fake.abuse.first?.vendorID == "RangeX")
            #expect(fake.abuse.first?.reason == "voided")
        }

        @Test("reconcile: a duplicate only WARNS — never a retroactive lockout")
        func reconcileDuplicate() async {
            let fake = FakeVerifier()
            fake.verdicts = ["dup": .duplicate]
            let trust = make(fake)
            var forgeries: [ForgeryReason] = []
            trust.onRetroactiveForgery = { forgeries.append($0) }
            trust.enqueue(serial: "dup", vendorID: "V")
            await trust.reconcile()
            #expect(forgeries.isEmpty)
            #expect(trust.pendingWarning == ForgeryReason.duplicate.message)
            #expect(trust.pending.isEmpty)
            #expect(fake.abuse.isEmpty)
        }

        @Test("App wiring: a retroactive VOID escalates the device lockout, a duplicate doesn't")
        func appWiring() async {
            let fake = FakeVerifier()
            fake.verdicts = ["v1": .voided, "v2": .voided, "d": .duplicate]
            let trust = make(fake)
            let guardRef = ForgeryGuard()
            // The real wiring AppEnvironment.init installs.
            AppEnvironment.wireRetroactiveForgery(cloudTrust: trust, forgeryGuard: guardRef)
            for s in ["v1", "d", "v2"] { trust.enqueue(serial: s, vendorID: "V") }
            await trust.reconcile()
            #expect(guardRef.forgeryCount == 2)
            #expect(guardRef.isLocked)
        }

        @Test("reconcile with an empty queue never calls the server")
        func reconcileEmpty() async {
            let fake = FakeVerifier()
            await make(fake).reconcile()
            #expect(fake.verifyCalls.isEmpty)
        }

        @Test("clearPending empties the queue persistently")
        func clearPending() {
            let fake = FakeVerifier()
            let trust = make(fake)
            trust.enqueue(serial: "x", vendorID: nil)
            trust.clearPending()
            #expect(trust.pending.isEmpty)
            #expect(make(fake).pending.isEmpty)
        }

        @Test("A corrupt outbox decodes to empty instead of crashing")
        func corruptOutbox() {
            sb.defaults.set(Data("garbage".utf8), forKey: "sq.vendor.outbox")
            #expect(make(FakeVerifier()).pending.isEmpty)
        }
    }

    @Suite("Vendor ledger")
    @MainActor
    struct VendorLedgerTests {
        let sb = Sandbox()

        @Test("Claims are single-use per device and survive reinstall")
        func claims() {
            let ledger = VendorLedger()
            #expect(!ledger.isClaimed("S1"))
            ledger.claim("S1")
            ledger.claim("S2")
            ledger.claim("S1")
            #expect(ledger.isClaimed("S1"))
            let reloaded = VendorLedger()
            #expect(reloaded.claimed == ["S1", "S2"])
            #expect(!reloaded.isClaimed("S3"))
        }
    }
}

import Foundation
import CloudKit
import UIKit
import Observation

/// Optional online trust layer over the CloudKit **public** database:
/// remote-void checks, first-claim-wins duplicate detection, and abuse logging
/// attributed to a (trusted, valid-signature) vendor.
///
/// Best-effort by design: offline, iCloud-signed-out, or before the CloudKit
/// container is enabled, every call returns `.unknown` and the caller falls back
/// to the offline single-use-per-device behavior. Nothing here is required for a
/// target to work at a dead-zone range.
@MainActor
@Observable
final class CloudKitTrust {
    enum Verdict { case ok, voided, duplicate, unknown }

    /// Driven by the Settings toggle.
    var enabled: Bool

    /// Flip to `true` only after the iCloud/CloudKit container entitlement is
    /// added (the one-time Xcode/portal step). Until then we must never touch
    /// `CKContainer` — instantiating it without the entitlement hard-crashes.
    static let containerEnabled = false

    @ObservationIgnored private lazy var container = CKContainer(identifier: "iCloud.com.blainemiller.SightQuick")
    private static let deviceID = UIDevice.current.identifierForVendor?.uuidString ?? "unknown"

    init(enabled: Bool) { self.enabled = enabled }

    private var active: Bool { enabled && Self.containerEnabled }

    /// Checks void status and claims the serial (first device wins). Returns a
    /// verdict the caller maps to allow / forgery.
    func verifyAndClaim(serial: String, vendorID: String?) async -> Verdict {
        guard active else { return .unknown }
        let db = container.publicCloudDatabase
        do {
            // Remotely voided?
            if (try? await db.record(for: CKRecord.ID(recordName: "void_\(serial)"))) != nil {
                return .voided
            }
            // Already claimed?
            let claimID = CKRecord.ID(recordName: "claim_\(serial)")
            if let existing = try? await db.record(for: claimID) {
                return (existing["deviceID"] as? String) == Self.deviceID ? .ok : .duplicate
            }
            // Claim it.
            let record = CKRecord(recordType: "Claim", recordID: claimID)
            record["deviceID"] = Self.deviceID as CKRecordValue
            if let vendorID { record["vendorID"] = vendorID as CKRecordValue }
            do {
                _ = try await db.save(record)
                return .ok
            } catch let error as CKError where error.code == .serverRecordChanged {
                return .duplicate // lost the race → claimed elsewhere
            }
        } catch {
            return .unknown // offline / not entitled
        }
    }

    /// Logs an abuse event so a trusted vendor can be flagged (and, later,
    /// notified). Counterfeits have no trustworthy vendor, so they're skipped.
    func recordAbuse(serial: String, vendorID: String?, reason: String) async {
        guard active, let vendorID else { return }
        let db = container.publicCloudDatabase
        let record = CKRecord(recordType: "Abuse")
        record["serial"] = serial as CKRecordValue
        record["vendorID"] = vendorID as CKRecordValue
        record["reason"] = reason as CKRecordValue
        record["deviceID"] = Self.deviceID as CKRecordValue
        _ = try? await db.save(record)
    }
}
